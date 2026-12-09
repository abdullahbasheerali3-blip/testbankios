import Foundation

/// On-device implementation of the `ApiClient` endpoints, used only while a locally created account
/// is signed in. It never performs network calls; all data comes from `LocalAccountStore`.
/// (KYC is already local via `KycStore`, so those endpoints are intentionally unsupported here.)
final class LocalApi {
    private let store: LocalAccountStore

    init(store: LocalAccountStore) { self.store = store }

    private func unsupported<T>() throws -> T { throw LocalException(tr("err_404")) }
    private func now() -> String { TimeKit.nowInstant() }
    private func newId(_ prefix: String) -> String {
        "\(prefix)_\(TimeKit.millisHex())\(TimeKit.nanoTime() % 100000)"
    }

    // MARK: auth

    func login(_ body: LoginRequest) throws -> LoginResponse { try unsupported() }
    func devOtp(token: String) throws -> DevOtpResponse { try unsupported() }
    func verifyOtp(_ body: OtpRequest) throws -> OtpResponse { try unsupported() }

    func sessionInfo() -> SessionResponse {
        var r = SessionResponse()
        r.user = store.activeUser()?.toUser()
        return r
    }

    func me() throws -> User {
        guard let u = store.activeUser() else { throw LocalException(tr("err_401")) }
        return u.toUser()
    }

    func logout() { store.signOut() }

    // MARK: accounts

    func accounts(limit: Int?, page: Int?, pageSize: Int?) throws -> AccountPage {
        let items = try store.data().accounts
        var result = AccountPage()
        result.items = Array(items.prefix(max(0, limit ?? pageSize ?? items.count)))
        return result
    }

    func transactions(accountId: String, page: Int?, pageSize: Int?) throws -> TransactionPage {
        let size = max(1, pageSize ?? 50)
        let current = max(1, page ?? 1)
        let all = try store.data().transactions
            .filter { $0.accountId == accountId }
            .sorted { $0.bookedAt > $1.bookedAt }
        let start = min((current - 1) * size, all.count)
        let end = min(start + size, all.count)
        return TransactionPage(items: Array(all[start..<end]), page: current, pageSize: size, totalCount: all.count)
    }

    func accountSummary() throws -> AccountSummary {
        let accounts = try store.data().accounts
        // groupBy keeps first-seen currency order.
        var order: [String] = []
        var groups: [String: [Account]] = [:]
        for a in accounts {
            if groups[a.currency] == nil { order.append(a.currency); groups[a.currency] = [] }
            groups[a.currency]?.append(a)
        }
        var summary = AccountSummary()
        summary.balances = order.map { currency -> Balance in
            let list = groups[currency] ?? []
            var b = Balance()
            b.currency = currency
            b.accounts = list.count
            b.totalMinor = list.reduce(Int64(0)) { $0 + $1.balanceMinor }
            return b
        }
        summary.totalMinor = accounts.reduce(Int64(0)) { $0 + $1.balanceMinor }
        summary.currency = accounts.first?.currency ?? "EUR"
        return summary
    }

    // MARK: beneficiaries

    func beneficiaries(search: String?, status: String?, pageSize: Int?) throws -> BeneficiaryPage {
        var items = try store.data().beneficiaries
        if let q = search, !q.isBlank {
            items = items.filter {
                $0.name.localizedCaseInsensitiveContains(q) || $0.iban.localizedCaseInsensitiveContains(q) ||
                    ($0.nickname?.localizedCaseInsensitiveContains(q) ?? false)
            }
        }
        if let s = status, !s.isBlank {
            items = items.filter { $0.status.caseInsensitiveCompare(s) == .orderedSame }
        }
        var page = BeneficiaryPage()
        page.items = Array(items.prefix(max(0, pageSize ?? items.count)))
        return page
    }

    private func validate(_ body: BeneficiaryRequest) throws -> String {
        if body.name.isBlank || body.country.isBlank { throw LocalException(tr("err_400")) }
        let iban = (body.iban ?? "").replacingOccurrences(of: " ", with: "").uppercased()
        if !fullMatch(iban, "[A-Z]{2}[0-9A-Z]{13,32}") { throw LocalException(tr("local_iban_invalid")) }
        return iban
    }

    private func nonBlank(_ s: String?) -> String? {
        guard let s = s, !s.isBlank else { return nil }
        return s
    }

    func addBeneficiary(_ body: BeneficiaryRequest) throws -> Beneficiary {
        let iban = try validate(body)
        let created = Beneficiary(
            id: newId("ben"), name: body.name.trimmed, nickname: nonBlank(body.nickname), iban: iban,
            bankName: body.bankName ?? "", country: body.country, status: "active", createdAt: now()
        )
        return try store.update { (data: LocalUserData) -> (LocalUserData, Beneficiary) in
            if data.beneficiaries.contains(where: { $0.iban.caseInsensitiveCompare(iban) == .orderedSame }) {
                throw LocalException(tr("err_409"))
            }
            var next = data
            next.beneficiaries = [created] + data.beneficiaries
            return (next, created)
        }
    }

    func updateBeneficiary(id: String, _ body: BeneficiaryRequest) throws -> Beneficiary {
        let iban = try validate(body)
        return try store.update { (data: LocalUserData) -> (LocalUserData, Beneficiary) in
            guard var existing = data.beneficiaries.first(where: { $0.id == id }) else { throw LocalException(tr("err_404")) }
            if data.beneficiaries.contains(where: { $0.id != id && $0.iban.caseInsensitiveCompare(iban) == .orderedSame }) {
                throw LocalException(tr("err_409"))
            }
            existing.name = body.name.trimmed
            existing.nickname = self.nonBlank(body.nickname)
            existing.iban = iban
            existing.bankName = body.bankName ?? ""
            existing.country = body.country
            let updated = existing
            var next = data
            next.beneficiaries = data.beneficiaries.map { $0.id == id ? updated : $0 }
            return (next, updated)
        }
    }

    func deleteBeneficiary(id: String) throws {
        try store.update { (data: LocalUserData) -> (LocalUserData, Bool) in
            if !data.beneficiaries.contains(where: { $0.id == id }) { throw LocalException(tr("err_404")) }
            var next = data
            next.beneficiaries = data.beneficiaries.filter { $0.id != id }
            return (next, true)
        }
    }

    // MARK: payments

    func createPayment(_ body: PaymentRequest) throws -> Payment {
        let key = body.idempotencyKey
        let suffix = key.hasPrefix("idem-") ? String(key.dropFirst(5)) : key
        let paymentId = "pay_" + suffix
        return try store.update { (data: LocalUserData) -> (LocalUserData, Payment) in
            if let existing = data.payments.first(where: { $0.id == paymentId }) { return (data, existing) } // idempotent replay

            if body.amountMinor <= 0 { throw LocalException(tr("err_400")) }
            guard let account = data.accounts.first(where: { $0.id == body.fromAccountId }) else { throw LocalException(tr("err_404")) }
            guard let beneficiary = data.beneficiaries.first(where: { $0.id == body.beneficiaryId }) else { throw LocalException(tr("err_404")) }
            if account.status.caseInsensitiveCompare("active") != .orderedSame || beneficiary.status.caseInsensitiveCompare("active") != .orderedSame {
                throw LocalException(tr("err_400"))
            }
            if account.balanceMinor < body.amountMinor { throw LocalException(tr("local_insufficient_funds")) }

            let newBalance = account.balanceMinor - body.amountMinor
            var payment = Payment()
            payment.id = paymentId
            payment.fromAccountId = account.id
            payment.beneficiaryId = beneficiary.id
            payment.amountMinor = body.amountMinor
            payment.currency = account.currency
            payment.reference = body.reference
            payment.executeOn = body.executeOn
            payment.status = "processing"
            payment.createdAt = self.now()
            let txn = Transaction(
                id: self.newId("txn"), accountId: account.id, bookedAt: self.now(), valueDate: TimeKit.today(),
                amountMinor: -body.amountMinor, currency: account.currency, counterparty: beneficiary.name,
                reference: body.reference, category: "transfer", balanceAfterMinor: newBalance
            )
            var next = data
            next.accounts = data.accounts.map { acc -> Account in
                var a = acc
                if a.id == account.id { a.balanceMinor = newBalance }
                return a
            }
            next.transactions = data.transactions + [txn]
            next.payments = [payment] + data.payments
            return (next, payment)
        }
    }

    /// Local payments settle on the first status poll.
    func paymentStatus(id: String) throws -> PaymentStatus {
        try store.update { (data: LocalUserData) -> (LocalUserData, PaymentStatus) in
            guard let payment = data.payments.first(where: { $0.id == id }) else { throw LocalException(tr("err_404")) }
            var settled = payment
            if payment.status.caseInsensitiveCompare("processing") == .orderedSame { settled.status = "completed" }
            let result = settled
            var next = data
            next.payments = data.payments.map { $0.id == id ? result : $0 }
            var status = PaymentStatus()
            status.id = result.id
            status.status = result.status
            status.updatedAt = self.now()
            return (next, status)
        }
    }

    // MARK: cards (server cards only; local cards live in CardStore)

    func cards() -> CardPage { CardPage() }
    func freezeCard(id: String) throws -> BankCard { throw LocalException(tr("err_404")) }
    func unfreezeCard(id: String) throws -> BankCard { throw LocalException(tr("err_404")) }

    // MARK: statements (derived from transactions)

    private func statementsFor(_ data: LocalUserData) -> [StatementDetail] {
        let cal = TimeKit.calendar
        let todayString = TimeKit.today()
        let nowDate = Date()
        guard let todayDate = TimeKit.parseDay(todayString) else { return [] }
        let todayParts = cal.dateComponents([.year, .month], from: todayDate)
        let currentYear = todayParts.year ?? 1970
        let currentMonth = todayParts.month ?? 1

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current

        var result: [StatementDetail] = []
        for account in data.accounts {
            let txns = data.transactions.filter { $0.accountId == account.id }.sorted { $0.bookedAt < $1.bookedAt }
            guard let firstTxn = txns.first else { continue }
            let firstDay = TimeKit.localDay(ofInstant: firstTxn.bookedAt)
            guard let firstDate = TimeKit.parseDay(firstDay) else { continue }
            let firstParts = cal.dateComponents([.year, .month], from: firstDate)
            var year = firstParts.year ?? currentYear
            var month = firstParts.month ?? currentMonth

            while year < currentYear || (year == currentYear && month <= currentMonth) {
                let start = String(format: "%04d-%02d-01", year, month)
                let isCurrent = (year == currentYear && month == currentMonth)
                var end = todayString
                if !isCurrent {
                    var comps = DateComponents()
                    comps.year = year
                    comps.month = month
                    comps.day = 1
                    let firstOfMonth = cal.date(from: comps) ?? todayDate
                    let days = cal.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 28
                    end = String(format: "%04d-%02d-%02d", year, month, days)
                }
                let inMonth = txns.filter { t -> Bool in
                    let d = TimeKit.localDay(ofInstant: t.bookedAt)
                    return d >= start && d <= end
                }
                let before = txns.filter { TimeKit.localDay(ofInstant: $0.bookedAt) < start }
                let opening: Int64 = before.last?.balanceAfterMinor ?? 0
                let credits: Int64 = inMonth.filter { $0.amountMinor > 0 }.reduce(Int64(0)) { $0 + $1.amountMinor }
                let debits: Int64 = inMonth.filter { $0.amountMinor < 0 }.reduce(Int64(0)) { $0 - $1.amountMinor }

                // generatedAt = (end + 1 day) at 00:00 UTC, capped at now.
                var generated = nowDate
                let endParts = end.split(separator: "-").compactMap { Int($0) }
                if endParts.count == 3 {
                    var c = DateComponents()
                    c.year = endParts[0]; c.month = endParts[1]; c.day = endParts[2] + 1
                    c.hour = 0; c.minute = 0; c.second = 0
                    if let d = utc.date(from: c), d < nowDate { generated = d }
                }

                var totals = StatementTotals()
                totals.openingMinor = opening
                totals.closingMinor = opening + credits - debits
                totals.creditsMinor = credits
                totals.debitsMinor = debits
                totals.txCount = inMonth.count
                totals.currency = account.currency
                var detail = StatementDetail()
                detail.id = "lst_\(account.id)_\(year)\(String(format: "%02d", month))"
                detail.accountId = account.id
                detail.periodStart = start
                detail.periodEnd = end
                detail.generatedAt = TimeKit.instantString(generated)
                detail.totals = totals
                result.append(detail)

                month += 1
                if month > 12 { month = 1; year += 1 }
            }
        }
        return result.sorted { $0.periodStart > $1.periodStart }
    }

    func statements() throws -> [Statement] {
        try statementsFor(store.data()).map { d -> Statement in
            var s = Statement()
            s.id = d.id
            s.accountId = d.accountId
            s.periodStart = d.periodStart
            s.periodEnd = d.periodEnd
            s.generatedAt = d.generatedAt
            return s
        }
    }

    func statement(id: String) throws -> StatementDetail {
        guard let found = try statementsFor(store.data()).first(where: { $0.id == id }) else { throw LocalException(tr("err_404")) }
        return found
    }

    func statementDownload(id: String, format: String, mode: String) throws -> Data {
        let data = try store.data()
        guard let detail = statementsFor(data).first(where: { $0.id == id }) else { throw LocalException(tr("err_404")) }
        return Data(statementCsv(data: data, detail: detail).utf8)
    }

    /// Public so the UI can export a local statement without any URL.
    func statementCsv(data: LocalUserData, detail: StatementDetail) -> String {
        let rows = data.transactions
            .filter { $0.accountId == detail.accountId }
            .filter { t -> Bool in
                let d = TimeKit.localDay(ofInstant: t.bookedAt)
                return d >= detail.periodStart && d <= detail.periodEnd
            }
            .sorted { $0.bookedAt < $1.bookedAt }
        func esc(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        func money(_ minor: Int64) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), Double(minor) / 100.0) }
        var out = "date,counterparty,reference,category,amount,currency,balance_after\n"
        for t in rows {
            let cols: [String] = [t.valueDate, esc(t.counterparty), esc(t.reference), t.category, money(t.amountMinor), t.currency, money(t.balanceAfterMinor)]
            out += cols.joined(separator: ",") + "\n"
        }
        return out
    }

    /// (file name, CSV text) for a statement, or nil if it doesn't exist.
    func csvForStatement(id: String) -> (name: String, csv: String)? {
        guard let data = try? store.data(), let detail = statementsFor(data).first(where: { $0.id == id }) else { return nil }
        return (name: "statement_\(id).csv", csv: statementCsv(data: data, detail: detail))
    }

    // MARK: standing orders

    func standingOrders() throws -> StandingOrderPage {
        var page = StandingOrderPage()
        page.items = try store.data().standingOrders
        return page
    }

    func createStandingOrder(_ body: StandingOrderRequest) throws -> StandingOrder {
        let userId = store.activeUser()?.id ?? ""
        return try store.update { (data: LocalUserData) -> (LocalUserData, StandingOrder) in
            if body.amountMinor <= 0 { throw LocalException(tr("standing_validation")) }
            guard let account = data.accounts.first(where: { $0.id == body.fromAccountId }) else { throw LocalException(tr("err_404")) }
            guard let beneficiary = data.beneficiaries.first(where: { $0.id == body.beneficiaryId }) else { throw LocalException(tr("err_404")) }
            if account.currency.caseInsensitiveCompare(body.currency) != .orderedSame { throw LocalException(tr("so_err_currency")) }
            guard TimeKit.parseDay(body.firstRunOn) != nil else { throw LocalException(tr("so_err_first_run")) }
            if body.firstRunOn < TimeKit.today() { throw LocalException(tr("so_err_first_run")) }
            if let endOn = body.endOn, !endOn.isBlank {
                guard TimeKit.parseDay(endOn) != nil else { throw LocalException(tr("so_err_end")) }
                if !(endOn > body.firstRunOn) { throw LocalException(tr("so_err_end")) }
            }
            var order = StandingOrder()
            order.id = self.newId("so")
            order.userId = userId
            order.fromAccountId = body.fromAccountId
            order.beneficiaryId = body.beneficiaryId
            order.amountMinor = body.amountMinor
            order.currency = body.currency
            order.frequency = body.frequency
            order.nextRunOn = body.firstRunOn
            order.endOn = body.endOn
            order.reference = body.reference
            order.status = "active"
            order.beneficiaryName = beneficiary.name
            var next = data
            next.standingOrders = [order] + data.standingOrders
            return (next, order)
        }
    }

    func cancelStandingOrder(id: String) throws {
        try store.update { (data: LocalUserData) -> (LocalUserData, Bool) in
            if !data.standingOrders.contains(where: { $0.id == id }) { throw LocalException(tr("err_404")) }
            var next = data
            next.standingOrders = data.standingOrders.filter { $0.id != id }
            return (next, true)
        }
    }

    // MARK: KYC (handled directly by KycStore)

    func kyc() throws -> KycApplication { try unsupported() }
    func kycDocuments() throws -> KycDocumentPage { try unsupported() }
    func saveKycPersonal(_ body: KycPersonalRequest) throws -> KycApplication { try unsupported() }
    func saveKycAddress(_ body: KycAddressRequest) throws -> KycApplication { try unsupported() }
    func saveKycEmployment(_ body: KycEmploymentRequest) throws -> KycApplication { try unsupported() }
    func uploadKycDocument(kind: String, filename: String, mime: String, data: Data) throws -> KycDocument { try unsupported() }
    func deleteKycDocument(id: String) throws { throw LocalException(tr("err_404")) }
    func submitKyc() throws -> KycApplication { try unsupported() }

    // MARK: loans

    private static let products: [LoanProduct] = [
        LoanProduct(id: "personal", name: "Personal Loan", rateBps: 699, minMinor: 100_000, maxMinor: 5_000_000, minTerm: 6, maxTerm: 84),
        LoanProduct(id: "auto", name: "Auto Loan", rateBps: 549, minMinor: 500_000, maxMinor: 6_000_000, minTerm: 12, maxTerm: 96),
        LoanProduct(id: "home-improvement", name: "Home Improvement", rateBps: 459, minMinor: 200_000, maxMinor: 7_500_000, minTerm: 12, maxTerm: 120),
    ]

    func loanProducts() -> [LoanProduct] { LocalApi.products }

    func loans() throws -> LoanPage {
        var page = LoanPage()
        page.items = try store.data().loans
        return page
    }

    func loanApplications() throws -> LoanApplicationPage {
        var page = LoanApplicationPage()
        page.items = try store.data().loanApplications
        return page
    }

    func applyForLoan(_ body: LoanApplicationRequest) throws -> LoanApplication {
        let userId = store.activeUser()?.id ?? ""
        return try store.update { (data: LocalUserData) -> (LocalUserData, LoanApplication) in
            guard let product = LocalApi.products.first(where: { $0.id == body.product || $0.name.caseInsensitiveCompare(body.product) == .orderedSame }) else {
                throw LocalException(tr("err_400"))
            }
            if body.amountMinor < product.minMinor || body.amountMinor > product.maxMinor { throw LocalException(tr("err_400")) }
            if body.termMonths < product.minTerm || body.termMonths > product.maxTerm { throw LocalException(tr("err_400")) }
            var entry = LoanTimelineEntry()
            entry.status = "received"
            entry.at = self.now()
            entry.note = body.purpose
            var application = LoanApplication()
            application.id = self.newId("lapp")
            application.userId = userId
            application.product = product.id
            application.amountMinor = body.amountMinor
            application.currency = body.currency
            application.termMonths = body.termMonths
            application.status = "received"
            application.timeline = [entry]
            application.createdAt = self.now()
            var next = data
            next.loanApplications = [application] + data.loanApplications
            return (next, application)
        }
    }

    func loanApplication(id: String) throws -> LoanApplication {
        guard let found = try store.data().loanApplications.first(where: { $0.id == id }) else { throw LocalException(tr("err_404")) }
        return found
    }
}
