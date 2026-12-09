import Foundation
import Combine

// Port of Android data/InsuranceStore.kt: the local-only insurance "backend" (quotes, applications,
// policies, claims, motor, partners/commission). Everything lives in UserDefaults as one JSON blob.
//
// Engine types (QuoteInput, QuoteFormData, PriceResult, MotorVehicle, MotorSelection, MotorPricing,
// MotorFormData, MotorPurchaseForm, MotorPreview, Partner, CommissionState, LedgerEntry, Payout, CommSale,
// CommCalc, PartnerFormData, InsuranceEngine, MotorEngine, CommissionEngine, InsuranceException) come from
// the engine files and are used here by their Kotlin names.

// MARK: - Models

struct InsApplication: Codable {
    var tradingName: String
    var addressLine1: String
    var city: String
    var postcode: String
    var phone: String
    var tradingSince: Int
    var startDate: String
    var claimsCount: Int
    var claimsValue: Double
    var adverseHistory: Bool
    var decision: String
    var reason: String
}

struct InsQuote: Codable, Identifiable {
    var reference: String
    var name: String
    var email: String
    var input: QuoteInput
    var loadingPct: Int = 0
    var ncdVoid: Bool = false
    /// quoted | accepted | referred | declined | purchased (| expired, derived on read)
    var status: String = "quoted"
    var validUntil: String
    var application: InsApplication? = nil
    var referralReference: String? = nil
    var policyNumber: String? = nil
    var partnerCode: String? = nil

    var id: String { reference }
}

struct Refund: Codable {
    var amount: Double
    var fee: Double
    var freeLook: Bool
    var unusedRatio: Double
    var currency: String
}

struct InsPolicy: Codable, Identifiable {
    var policyNumber: String
    var quoteReference: String
    var name: String
    var email: String
    var tradingName: String
    var address: String
    var input: QuoteInput
    var loadingPct: Int = 0
    var ncdVoid: Bool = false
    var startDate: String
    var endDate: String
    var paymentFrequency: String
    var amountPaid: Double
    var annual: Double
    var cardLast4: String
    var issuedAt: String
    var cancelled: Bool = false
    var partnerCode: String? = nil
    var refund: Refund? = nil

    var id: String { policyNumber }
}

struct MotorQuote: Codable, Identifiable {
    var reference: String
    var name: String
    var email: String
    var phone: String
    var vehicle: MotorVehicle
    var sel: MotorSelection
    var pricing: MotorPricing
    var status: String = "quoted"
    var validUntil: String
    var policyNumber: String? = nil
    var partnerCode: String? = nil

    var id: String { reference }
}

struct MotorPolicy: Codable, Identifiable {
    var policyNumber: String
    var quoteReference: String
    var name: String
    var email: String
    var phone: String
    var vehicle: MotorVehicle
    var sel: MotorSelection
    var pricing: MotorPricing
    var startDate: String
    var endDate: String
    var address: String
    var engineNo: String
    var chassisNo: String
    var nomineeName: String? = nil
    var nomineeRelation: String? = nil
    var prevInsurer: String? = nil
    var tpPolicyNo: String? = nil
    var tpExpiry: String? = nil
    var amountPaid: Int
    var cardLast4: String
    var issuedAt: String
    var partnerCode: String? = nil
    var cancelledAt: String? = nil
    var refund: Refund? = nil

    var id: String { policyNumber }
}

struct ClaimEvent: Codable {
    var status: String
    var at: String
    var note: String
}

struct InsClaim: Codable, Identifiable {
    var reference: String
    var policyNumber: String
    var type: String
    var incidentDate: String
    var description: String
    var estimate: Double
    var phone: String? = nil
    var excess: Int
    var limit: Int
    var status: String = "received"
    var history: [ClaimEvent] = []

    var id: String { reference }
}

// MARK: - Form data (not persisted)

struct ApplyFormData {
    var tradingName: String = ""
    var addressLine1: String = ""
    var city: String = ""
    var postcode: String = ""
    var phone: String = ""
    var tradingSince: String = ""
    var startDate: String = TimeKit.today()
    var claimsCount: String = "0"
    var claimsValue: String = "0"
    var adverseHistory: Bool = false
    var declaration: Bool = false
}

struct PayFormData {
    var frequency: String = "annual"
    var cardName: String = ""
    var cardNumber: String = ""
    var expiry: String = ""
    var cvc: String = ""
}

struct ClaimFormData {
    var type: String = ""
    var incidentDate: String = TimeKit.today()
    var description: String = ""
    var estimate: String = ""
    var phone: String = ""
}

/// Claim progress steps (Kotlin `List<Pair<String, String>>`): status code to the note added to the history.
let CLAIM_FLOW: [(first: String, second: String)] = [
    (first: "received", second: "We\u{2019}ve received your claim."),
    (first: "assessing", second: "A claims handler is reviewing your claim."),
    (first: "approved", second: "Your claim has been approved."),
    (first: "settled", second: "Payment has been made. Claim closed."),
]

// MARK: - Persisted state

fileprivate struct InsState: Codable {
    var schema: Int = 1
    var quotes: [InsQuote] = []
    var policies: [InsPolicy] = []
    var claims: [InsClaim] = []
    var motorQuotes: [MotorQuote] = []
    var motorPolicies: [MotorPolicy] = []
    var commission: CommissionState = CommissionState()

    init() {}

    init(schema: Int, quotes: [InsQuote], policies: [InsPolicy], claims: [InsClaim],
         motorQuotes: [MotorQuote], motorPolicies: [MotorPolicy], commission: CommissionState) {
        self.schema = schema
        self.quotes = quotes
        self.policies = policies
        self.claims = claims
        self.motorQuotes = motorQuotes
        self.motorPolicies = motorPolicies
        self.commission = commission
    }

    enum CodingKeys: String, CodingKey {
        case schema, quotes, policies, claims, motorQuotes, motorPolicies, commission
    }

    // Tolerant decoding (Kotlin: ignoreUnknownKeys + coerceInputValues): missing fields take their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = c.v(.schema, 1)
        quotes = c.v(.quotes, [InsQuote]())
        policies = c.v(.policies, [InsPolicy]())
        claims = c.v(.claims, [InsClaim]())
        motorQuotes = c.v(.motorQuotes, [MotorQuote]())
        motorPolicies = c.v(.motorPolicies, [MotorPolicy]())
        commission = c.v(.commission, CommissionState())
    }
}

// MARK: - Date / number helpers (Java time + kotlin.math equivalents)

private enum InsDate {
    static func todayString() -> String { TimeKit.today() }

    static func todayDate() -> Date { TimeKit.parseDay(TimeKit.today()) ?? Date() }

    static func plusDays(_ day: String, _ n: Int) -> String {
        guard let d = TimeKit.parseDay(day), let r = TimeKit.calendar.date(byAdding: .day, value: n, to: d) else { return day }
        return TimeKit.day(r)
    }

    static func plusYears(_ day: String, _ n: Int) -> String {
        guard let d = TimeKit.parseDay(day), let r = TimeKit.calendar.date(byAdding: .year, value: n, to: d) else { return day }
        return TimeKit.day(r)
    }

    /// `ChronoUnit.DAYS.between(a, b)` for yyyy-MM-dd strings.
    static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let da = TimeKit.parseDay(a), let db = TimeKit.parseDay(b) else { return 0 }
        return TimeKit.calendar.dateComponents([.day], from: da, to: db).day ?? 0
    }

    static func currentYear() -> Int { TimeKit.calendar.component(.year, from: Date()) }

    /// Last day (yyyy-MM-dd) of the given month; `YearMonth.of(year, month).atEndOfMonth()`.
    static func endOfMonth(year: Int, month: Int) -> String {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        let cal = TimeKit.calendar
        guard let first = cal.date(from: comps), let days = cal.range(of: .day, in: .month, for: first)?.count else {
            return String(format: "%04d-%02d-28", year, month)
        }
        return String(format: "%04d-%02d-%02d", year, month, days)
    }

    static func instantMinusSeconds(_ seconds: Double) -> String {
        TimeKit.instantString(Date().addingTimeInterval(-seconds))
    }
}

/// Kotlin `Math.round` (round half up) as a Double.
private func jround(_ x: Double) -> Double { (x + 0.5).rounded(.down) }

private func lengthIn(_ s: String, _ range: ClosedRange<Int>) -> Bool { range.contains(s.count) }

private func merged(_ maps: [String: String]...) -> [String: String] {
    var out: [String: String] = [:]
    for m in maps { for (k, v) in m { out[k] = v } }
    return out
}

private func blankToNil(_ s: String) -> String? { s.isBlank ? nil : s }

// MARK: - Store

/// Local-only insurance "backend": quotes, applications, policies and claims live in this device's
/// UserDefaults. No accounts, no network. Observe `version` (or the object) from SwiftUI.
///
/// Every mutating method that can reject input is `throws`: it throws `InsuranceException`
/// (message + per-field `errors`), mirroring the Kotlin `fail(...)` calls.
final class InsuranceStore: ObservableObject {
    private static let key = "insurance_local.insurance_state"
    private static let schemaVersion = 2
    private static let freeLookDays = 15

    private var state: InsState

    /// Bumped on every change so SwiftUI screens refresh.
    @Published private(set) var version: Int = 0

    init() {
        state = InsuranceStore.loadState()
    }

    // MARK: persistence

    private static func loadState() -> InsState {
        if let loaded = LocalJSON.load(InsState.self, key: key) {
            if loaded.schema >= schemaVersion { return loaded }
            // Data saved by an older version: keep it, and add the new motor + partner demo data.
            let seed = seedState()
            var migrated = loaded
            migrated.schema = schemaVersion
            migrated.motorQuotes = seed.motorQuotes
            migrated.motorPolicies = seed.motorPolicies
            migrated.commission = seed.commission
            persist(migrated)
            return migrated
        }
        let seeded = seedState()
        persist(seeded)
        return seeded
    }

    private static func persist(_ s: InsState) {
        LocalJSON.save(s, key: key)
    }

    private func commit(_ s: InsState) {
        state = s
        InsuranceStore.persist(s)
        if Thread.isMainThread {
            version += 1
        } else {
            DispatchQueue.main.async { self.version += 1 }
        }
    }

    // MARK: helpers

    private func today() -> String { InsDate.todayString() }

    /// Kotlin `fail(msg, errors): Nothing`; use as `throw fail(...)`.
    private func fail(_ msg: String, _ errors: [String: String] = [:]) -> Error {
        InsuranceException(msg, errors)
    }

    private func failIf(_ errors: [String: String]) throws {
        if !errors.isEmpty { throw fail("Please fix the highlighted fields.", errors) }
    }

    private func partnerError(_ code: String) -> [String: String] {
        if let msg = CommissionEngine.checkSellable(state.commission, code) { return ["partnerCode": msg] }
        return [:]
    }

    private func newId(_ prefix: String, _ taken: Set<String>) -> String {
        let hex: [Character] = Array("0123456789ABCDEF")
        var id: String
        repeat {
            var suffix = ""
            for _ in 0..<6 { suffix.append(hex[Int.random(in: 0..<16)]) }
            id = prefix + "-" + suffix
        } while taken.contains(id)
        return id
    }

    private func policyEnd(_ start: String) -> String {
        InsDate.plusDays(InsDate.plusYears(start, 1), -1)
    }

    private func parseDate(_ s: String) -> String? {
        let t = s.trimmed
        return TimeKit.parseDay(t) != nil ? t : nil
    }

    private func isPhone(_ s: String) -> Bool { fullMatch(s, "\\+?[\\d\\s()-]{8,18}") }
    private func isPostcode(_ s: String) -> Bool { fullMatch(s, "[A-Z]{1,2}\\d[A-Z\\d]? ?\\d[A-Z]{2}") }
    private func isMobile(_ s: String) -> Bool { fullMatch(s, "(\\+91[\\s-]?)?[6-9]\\d{9}") }

    // MARK: reads

    func quotes() -> [InsQuote] { state.quotes.map { withExpiry($0) } }
    func quote(_ ref: String) -> InsQuote? {
        state.quotes.first(where: { $0.reference == ref }).map { withExpiry($0) }
    }
    func policies() -> [InsPolicy] { state.policies }
    func policy(_ num: String) -> InsPolicy? { state.policies.first(where: { $0.policyNumber == num }) }
    func claims() -> [InsClaim] { state.claims }
    func claim(_ ref: String) -> InsClaim? { state.claims.first(where: { $0.reference == ref }) }
    func claimsFor(_ policyNumber: String) -> [InsClaim] { state.claims.filter { $0.policyNumber == policyNumber } }

    private func withExpiry(_ q: InsQuote) -> InsQuote {
        if q.status != "purchased" && q.status != "expired" && q.validUntil < today() {
            var c = q
            c.status = "expired"
            return c
        }
        return q
    }

    func priceOf(_ q: InsQuote) -> PriceResult { InsuranceEngine.calculate(q.input, loadingPct: q.loadingPct, ncdVoid: q.ncdVoid) }
    func priceOf(_ p: InsPolicy) -> PriceResult { InsuranceEngine.calculate(p.input, loadingPct: p.loadingPct, ncdVoid: p.ncdVoid) }

    /// upcoming | active | expired | cancelled
    func policyState(_ p: InsPolicy) -> String {
        if p.cancelled { return "cancelled" }
        let t = today()
        if t < p.startDate { return "upcoming" }
        return t > p.endDate ? "expired" : "active"
    }

    // MARK: quotes: create / update / delete

    func createQuote(_ form: QuoteFormData) throws -> InsQuote {
        let parsed = InsuranceEngine.parse(form)
        try failIf(merged(parsed.errors, InsuranceEngine.validateContact(form.name, form.email), partnerError(form.partnerCode)))
        let q = InsQuote(
            reference: newId("ETI", Set(state.quotes.map { $0.reference })),
            name: form.name.trimmed,
            email: form.email.trimmed,
            input: parsed.input,
            validUntil: InsDate.plusDays(today(), 30),
            partnerCode: blankToNil(form.partnerCode.trimmed.uppercased())
        )
        var s = state
        s.quotes = [q] + s.quotes
        commit(s)
        return q
    }

    /// Edit a quote's details. Only quotes that haven't been through underwriting can change.
    func updateQuote(_ ref: String, _ form: QuoteFormData) throws -> InsQuote {
        guard let existing = quote(ref) else { throw fail("Quote not found.") }
        if existing.status == "expired" { throw fail("This quote has expired. Please start a new quote.") }
        if existing.status != "quoted" { throw fail("This quote can no longer be changed.") }
        let parsed = InsuranceEngine.parse(form)
        try failIf(merged(parsed.errors, InsuranceEngine.validateContact(form.name, form.email), partnerError(form.partnerCode)))
        var updated = existing
        updated.name = form.name.trimmed
        updated.email = form.email.trimmed
        updated.input = parsed.input
        updated.partnerCode = blankToNil(form.partnerCode.trimmed.uppercased())
        replaceQuote(ref, updated)
        return updated
    }

    /// Change just the cover limit / excess (the quick "amend" from the quote screen).
    func amendQuote(_ ref: String, _ limit: Int, _ excess: Int) throws -> InsQuote {
        guard let existing = quote(ref) else { throw fail("Quote not found.") }
        if existing.status == "expired" { throw fail("This quote has expired. Please start a new quote.") }
        if existing.status != "quoted" { throw fail("This quote can no longer be changed.") }
        if InsuranceEngine.LIMIT_FACTOR[limit] == nil || InsuranceEngine.EXCESS_FACTOR[excess] == nil {
            throw fail("Invalid cover limit or excess.")
        }
        var updated = existing
        updated.input.limit = limit
        updated.input.excess = excess
        replaceQuote(ref, updated)
        return updated
    }

    func deleteQuote(_ ref: String) throws {
        guard let q = state.quotes.first(where: { $0.reference == ref }) else { return }
        if q.status == "purchased" {
            throw fail("A purchased quote can\u{2019}t be deleted \u{2013} it backs policy \(q.policyNumber ?? "null").")
        }
        var s = state
        s.quotes = s.quotes.filter { $0.reference != ref }
        commit(s)
    }

    private func replaceQuote(_ ref: String, _ updated: InsQuote) {
        var s = state
        s.quotes = s.quotes.map { $0.reference == ref ? updated : $0 }
        commit(s)
    }

    // MARK: application & underwriting

    private struct Uw {
        var decision: String
        var reason: String
        var loadingPct: Int
    }

    private func underwrite(_ q: InsQuote, _ claimsCount: Int, _ claimsValue: Double, _ adverse: Bool) -> Uw {
        if claimsCount >= 4 {
            return Uw(decision: "decline", reason: "Number of claims in the last 5 years is outside our appetite.", loadingPct: 0)
        }
        if adverse {
            return Uw(decision: "refer", reason: "Adverse history declared \u{2013} needs underwriter review.", loadingPct: 0)
        }
        if claimsCount >= 2 || claimsValue > 50000 {
            return Uw(decision: "refer", reason: "Claims history needs underwriter review.", loadingPct: 0)
        }
        if q.input.industry == "construction" && q.input.turnover > 2_000_000 {
            return Uw(decision: "refer", reason: "Large construction risk \u{2013} needs underwriter review.", loadingPct: 0)
        }
        return Uw(
            decision: "accept",
            reason: claimsCount == 1 ? "Accepted with a 10% loading for your recent claim." : "Accepted.",
            loadingPct: claimsCount == 1 ? 10 : 0
        )
    }

    func applyForCover(_ ref: String, _ f: ApplyFormData) throws -> InsQuote {
        guard let q = quote(ref) else { throw fail("Quote not found.") }
        if q.status == "expired" { throw fail("This quote has expired. Please start a new quote.") }
        if !["quoted", "accepted", "declined", "referred"].contains(q.status) {
            throw fail("An application can\u{2019}t be submitted for this quote.")
        }
        // Re-applying is allowed (that's the "update" path) until the quote is purchased; a referral in progress is locked.
        if q.status == "referred" { throw fail("Your application is with an underwriter. Please wait for their decision.") }

        var e: [String: String] = [:]
        let tradingName = f.tradingName.trimmed
        let address = f.addressLine1.trimmed
        let city = f.city.trimmed
        let postcode = f.postcode.trimmed.uppercased()
        let phone = f.phone.trimmed
        let since: Int? = Int(f.tradingSince.trimmed)
        let start: String? = parseDate(f.startDate)
        let count: Int? = Int(f.claimsCount.trimmed)
        let value: Double? = Double(f.claimsValue.trimmed)
        let t = today()

        if !lengthIn(tradingName, 2...100) { e["tradingName"] = "Enter your trading name." }
        if !lengthIn(address, 3...100) { e["addressLine1"] = "Enter the first line of your address." }
        if !lengthIn(city, 2...60) { e["city"] = "Enter your town or city." }
        if !isPostcode(postcode) { e["postcode"] = "Enter a valid UK postcode." }
        if !isPhone(phone) { e["phone"] = "Enter a valid phone number." }
        if since == nil || since! < 1900 || since! > InsDate.currentYear() { e["tradingSince"] = "Enter the year you started trading." }
        if start == nil || start! < t || start! > InsDate.plusDays(t, 60) { e["startDate"] = "Use YYYY-MM-DD within the next 60 days." }
        if count == nil || count! < 0 || count! > 20 { e["claimsCount"] = "Enter 0\u{2013}20 claims." }
        if value == nil || value! < 0 || value! > 1e8 {
            e["claimsValue"] = "Enter a valid claims value."
        } else if (count ?? 0) > 0 && value! <= 0 {
            e["claimsValue"] = "Enter the total value of those claims."
        }
        if !f.declaration { e["declaration"] = "You must confirm the declaration to continue." }
        try failIf(e)

        let claimsCount: Int = count ?? 0
        let claimsValue: Double = claimsCount > 0 ? (value ?? 0) : 0
        let uw = underwrite(q, claimsCount, claimsValue, f.adverseHistory)
        let app = InsApplication(
            tradingName: tradingName, addressLine1: address, city: city, postcode: postcode, phone: phone,
            tradingSince: since ?? 0, startDate: start ?? t, claimsCount: claimsCount,
            claimsValue: claimsValue, adverseHistory: f.adverseHistory, decision: uw.decision, reason: uw.reason
        )
        var updated = q
        updated.application = app
        updated.loadingPct = uw.loadingPct
        updated.ncdVoid = claimsCount > 0
        switch uw.decision {
        case "accept": updated.status = "accepted"
        case "refer": updated.status = "referred"
        default: updated.status = "declined"
        }
        if uw.decision == "refer" {
            updated.referralReference = q.referralReference ?? newId("REF", [])
        }
        replaceQuote(ref, updated)
        return updated
    }

    /// Demo helper: pretend an underwriter approved a referred quote (15% loading).
    func approveReferral(_ ref: String) throws -> InsQuote {
        guard let q = quote(ref) else { throw fail("Quote not found.") }
        if q.status != "referred" { throw fail("Quote is not awaiting referral.") }
        var updated = q
        updated.status = "accepted"
        updated.loadingPct = 15
        if var app = q.application {
            app.decision = "accept"
            app.reason = "Approved by underwriter with a 15% loading."
            updated.application = app
        }
        replaceQuote(ref, updated)
        return updated
    }

    // MARK: payment & policy

    private func luhn(_ num: String) -> Bool {
        var sum = 0
        var dbl = false
        for ch in num.reversed() {
            var d = Int(String(ch)) ?? 0
            if dbl {
                d *= 2
                if d > 9 { d -= 9 }
            }
            sum += d
            dbl.toggle()
        }
        return sum % 10 == 0
    }

    /// Validates MM/YY and returns an error message, or nil when fine. `expiry` must already be trimmed.
    private func expiryError(_ expiry: String) -> String? {
        if !fullMatch(expiry, "(0[1-9]|1[0-2])/\\d{2}") { return "Use MM/YY." }
        let parts = expiry.split(separator: "/")
        guard parts.count == 2, let month = Int(parts[0]), let yy = Int(parts[1]) else { return "Use MM/YY." }
        if InsDate.endOfMonth(year: 2000 + yy, month: month) < today() { return "This card has expired." }
        return nil
    }

    private func cleanCardNumber(_ s: String) -> String {
        s.replacingOccurrences(of: "[\\s-]", with: "", options: .regularExpression)
    }

    /// Simulated payment (no gateway). 4000 0000 0000 0002 declines, 4000 0000 0000 9995 is insufficient funds.
    func pay(_ ref: String, _ f: PayFormData) throws -> InsPolicy {
        guard let q = quote(ref) else { throw fail("Quote not found.") }
        if q.status == "expired" { throw fail("This quote has expired. Please start a new quote.") }
        if q.status == "purchased" { throw fail("This quote has already been purchased.") }
        guard q.status == "accepted", let a = q.application else { throw fail("Please complete your application before paying.") }

        var e: [String: String] = [:]
        let cardName = f.cardName.trimmed
        let cardNumber = cleanCardNumber(f.cardNumber)
        let expiry = f.expiry.trimmed
        let cvc = f.cvc.trimmed
        if !["monthly", "annual"].contains(f.frequency) { e["frequency"] = "Choose how you want to pay." }
        if !lengthIn(cardName, 2...100) { e["cardName"] = "Enter the name on the card." }
        if !fullMatch(cardNumber, "\\d{13,19}") || !luhn(cardNumber) { e["cardNumber"] = "Enter a valid card number." }
        if let msg = expiryError(expiry) { e["expiry"] = msg }
        if !fullMatch(cvc, "\\d{3,4}") { e["cvc"] = "Enter the 3 or 4 digit security code." }
        try failIf(e)

        if cardNumber == "4000000000000002" { throw fail("Your card was declined. Please try another card.") }
        if cardNumber == "4000000000009995" { throw fail("Your card has insufficient funds. Please try another card.") }

        let pricing = priceOf(q)
        let start = TimeKit.parseDay(a.startDate) != nil ? a.startDate : today()
        let policy = InsPolicy(
            policyNumber: newId("POL", Set(state.policies.map { $0.policyNumber })),
            quoteReference: q.reference,
            name: q.name,
            email: q.email,
            tradingName: a.tradingName,
            address: "\(a.addressLine1), \(a.city), \(a.postcode)",
            input: q.input,
            loadingPct: q.loadingPct,
            ncdVoid: q.ncdVoid,
            startDate: start,
            endDate: policyEnd(start),
            paymentFrequency: f.frequency,
            amountPaid: f.frequency == "annual" ? pricing.annual : pricing.monthly,
            annual: pricing.annual,
            cardLast4: String(cardNumber.suffix(4)),
            issuedAt: TimeKit.nowInstant(),
            partnerCode: q.partnerCode
        )
        var s = state
        s.commission = CommissionEngine.accrue(
            state.commission, policy.policyNumber, "business", q.partnerCode, "GBP",
            [CommSale(line: "business", basis: pricing.net)]
        )
        s.policies = [policy] + s.policies
        s.quotes = s.quotes.map { (item: InsQuote) -> InsQuote in
            if item.reference == ref {
                var c = item
                c.status = "purchased"
                c.policyNumber = policy.policyNumber
                return c
            }
            return item
        }
        commit(s)
        return policy
    }

    /// Edit the trading name / address shown on a policy.
    func updatePolicyDetails(_ num: String, _ tradingName: String, _ address: String) throws -> InsPolicy {
        guard let p = policy(num) else { throw fail("Policy not found.") }
        var e: [String: String] = [:]
        if !lengthIn(tradingName.trimmed, 2...100) { e["tradingName"] = "Enter your trading name." }
        if !lengthIn(address.trimmed, 5...200) { e["address"] = "Enter the business address." }
        try failIf(e)
        var updated = p
        updated.tradingName = tradingName.trimmed
        updated.address = address.trimmed
        var s = state
        s.policies = s.policies.map { $0.policyNumber == num ? updated : $0 }
        commit(s)
        return updated
    }

    /// Free-look (15 days from issue) or before start: full refund. Otherwise pro-rata of the unused period, less a 25 fee.
    func cancelPolicy(_ num: String) throws -> InsPolicy {
        guard let p = policy(num) else { throw fail("Policy not found.") }
        if p.cancelled { throw fail("This policy is already cancelled.") }
        if policyState(p) == "expired" { throw fail("This policy has already expired.") }
        let t = today()
        let issuedDay = String(p.issuedAt.prefix(10))
        let freeLook = InsDate.daysBetween(issuedDay, t) <= InsuranceStore.freeLookDays
        let total = InsDate.daysBetween(p.startDate, p.endDate) + 1
        let beforeStart = t < p.startDate
        let unused = beforeStart ? total : max(0, InsDate.daysBetween(t, p.endDate))
        let full = freeLook || beforeStart
        let ratio: Double = full ? 1.0 : Double(unused) / Double(total)
        let fee: Double = full ? 0.0 : 25.0
        let refund = Refund(
            amount: max(0.0, jround((p.amountPaid * ratio - fee) * 100) / 100.0),
            fee: fee, freeLook: freeLook, unusedRatio: jround(ratio * 1000) / 1000.0, currency: "GBP"
        )
        var updated = p
        updated.cancelled = true
        updated.refund = refund
        var s = state
        s.policies = s.policies.map { $0.policyNumber == num ? updated : $0 }
        s.commission = CommissionEngine.clawback(state.commission, num, ratio)
        commit(s)
        return updated
    }

    /// Deletes the policy and its claims; the originating quote goes back to "accepted" so it can be re-bought.
    func deletePolicy(_ num: String) {
        guard let p = policy(num) else { return }
        var s = state
        s.policies = s.policies.filter { $0.policyNumber != num }
        s.claims = s.claims.filter { $0.policyNumber != num }
        s.quotes = s.quotes.map { (item: InsQuote) -> InsQuote in
            if item.reference == p.quoteReference && item.status == "purchased" {
                var c = item
                c.status = "accepted"
                c.policyNumber = nil
                return c
            }
            return item
        }
        commit(s)
    }

    // MARK: claims

    private func validateClaim(_ p: InsPolicy, _ f: ClaimFormData) -> [String: String] {
        var e: [String: String] = [:]
        let date: String? = parseDate(f.incidentDate)
        let estimate: Double? = Double(f.estimate.trimmed)
        if InsuranceEngine.COVER[f.type] == nil {
            e["type"] = "Choose what happened."
        } else if !p.input.covers.contains(f.type) {
            e["type"] = "Your policy doesn\u{2019}t include \(InsuranceEngine.coverLabel(f.type)) cover."
        }
        if date == nil {
            e["incidentDate"] = "Use YYYY-MM-DD."
        } else if date! > today() {
            e["incidentDate"] = "The incident date can\u{2019}t be in the future."
        } else if date! < p.startDate || date! > p.endDate {
            e["incidentDate"] = "The incident must be within your policy period (\(p.startDate) to \(p.endDate))."
        }
        if !lengthIn(f.description.trimmed, 20...1000) { e["description"] = "Describe what happened (20\u{2013}1000 characters)." }
        if estimate == nil || estimate! <= 0 || estimate! > 1e7 { e["estimate"] = "Enter an estimated cost greater than \u{00A3}0." }
        if !f.phone.isBlank && !isPhone(f.phone.trimmed) { e["phone"] = "Enter a valid phone number." }
        return e
    }

    func createClaim(_ policyNumber: String, _ f: ClaimFormData) throws -> InsClaim {
        guard let p = policy(policyNumber) else {
            throw fail("Choose a policy to claim on.", ["policy": "Choose a policy to claim on."])
        }
        if p.cancelled { throw fail("This policy has been cancelled, so new claims can\u{2019}t be made on it.") }
        try failIf(validateClaim(p, f))
        let c = InsClaim(
            reference: newId("CLM", Set(state.claims.map { $0.reference })),
            policyNumber: p.policyNumber,
            type: f.type,
            incidentDate: f.incidentDate.trimmed,
            description: f.description.trimmed,
            estimate: Double(f.estimate.trimmed) ?? 0,
            phone: blankToNil(f.phone.trimmed),
            excess: p.input.excess,
            limit: p.input.limit,
            history: [ClaimEvent(status: "received", at: TimeKit.nowInstant(), note: CLAIM_FLOW[0].second)]
        )
        var s = state
        s.claims = [c] + s.claims
        commit(s)
        return c
    }

    /// A claim can be edited only while it's still "received" (before a handler picks it up).
    func updateClaim(_ ref: String, _ f: ClaimFormData) throws -> InsClaim {
        guard let c = claim(ref) else { throw fail("Claim not found.") }
        if c.status != "received" { throw fail("This claim is already being handled and can no longer be edited.") }
        guard let p = policy(c.policyNumber) else { throw fail("Policy not found.") }
        try failIf(validateClaim(p, f))
        var updated = c
        updated.type = f.type
        updated.incidentDate = f.incidentDate.trimmed
        updated.description = f.description.trimmed
        updated.estimate = Double(f.estimate.trimmed) ?? 0
        updated.phone = blankToNil(f.phone.trimmed)
        replaceClaim(ref, updated)
        return updated
    }

    func deleteClaim(_ ref: String) {
        var s = state
        s.claims = s.claims.filter { $0.reference != ref }
        commit(s)
    }

    /// Demo helper: simulate the claims handler moving the claim to its next step.
    func advanceClaim(_ ref: String) throws -> InsClaim {
        guard let c = claim(ref) else { throw fail("Claim not found.") }
        let i: Int = CLAIM_FLOW.firstIndex(where: { $0.first == c.status }) ?? -1
        if i == CLAIM_FLOW.count - 1 { throw fail("Claim is already settled.") }
        let next = CLAIM_FLOW[i + 1]
        var updated = c
        updated.status = next.first
        updated.history = c.history + [ClaimEvent(status: next.first, at: TimeKit.nowInstant(), note: next.second)]
        replaceClaim(ref, updated)
        return updated
    }

    private func replaceClaim(_ ref: String, _ updated: InsClaim) {
        var s = state
        s.claims = s.claims.map { $0.reference == ref ? updated : $0 }
        commit(s)
    }

    // MARK: motor

    func motorQuotes() -> [MotorQuote] { state.motorQuotes.map { motorWithExpiry($0) } }
    func motorQuote(_ ref: String) -> MotorQuote? {
        state.motorQuotes.first(where: { $0.reference == ref }).map { motorWithExpiry($0) }
    }
    func motorPolicies() -> [MotorPolicy] { state.motorPolicies }
    func motorPolicy(_ num: String) -> MotorPolicy? { state.motorPolicies.first(where: { $0.policyNumber == num }) }

    private func motorWithExpiry(_ q: MotorQuote) -> MotorQuote {
        if q.status == "quoted" && q.validUntil < today() {
            var c = q
            c.status = "expired"
            return c
        }
        return q
    }

    /// upcoming | active | expired | cancelled
    func motorState(_ p: MotorPolicy) -> String {
        if p.cancelledAt != nil { return "cancelled" }
        let t = today()
        if t < p.startDate { return "upcoming" }
        return t > p.endDate ? "expired" : "active"
    }

    private func motorContactErrors(_ f: MotorFormData) -> [String: String] {
        var e: [String: String] = [:]
        for (k, v) in InsuranceEngine.validateContact(f.name, f.email) where k == "email" || k == "name" { e[k] = v }
        if !lengthIn(f.name.trimmed, 2...100) { e["name"] = "Please enter your name." }
        if !isMobile(f.phone.trimmed) { e["phone"] = "Enter a valid 10-digit mobile number." }
        for (k, v) in partnerError(f.partnerCode) { e[k] = v }
        return e
    }

    func createMotorQuote(_ f: MotorFormData) throws -> MotorQuote {
        let pv = MotorEngine.preview(f)
        try failIf(merged(pv.errors, motorContactErrors(f)))
        guard let vehicle = pv.vehicle, let sel = pv.sel, let pricing = pv.pricing else {
            throw fail("Please fix the highlighted fields.", pv.errors)
        }
        let q = MotorQuote(
            reference: newId("MQ", Set(state.motorQuotes.map { $0.reference })),
            name: f.name.trimmed, email: f.email.trimmed, phone: f.phone.trimmed,
            vehicle: vehicle, sel: sel, pricing: pricing,
            status: "quoted", validUntil: InsDate.plusDays(today(), 15),
            partnerCode: blankToNil(f.partnerCode.trimmed.uppercased())
        )
        var s = state
        s.motorQuotes = [q] + s.motorQuotes
        commit(s)
        return q
    }

    func updateMotorQuote(_ ref: String, _ f: MotorFormData) throws -> MotorQuote {
        guard let existing = motorQuote(ref) else { throw fail("Quote not found.") }
        if existing.status == "expired" { throw fail("This quote has expired. Please start a new quote.") }
        if existing.status != "quoted" { throw fail("This quote can no longer be changed.") }
        let pv = MotorEngine.preview(f)
        try failIf(merged(pv.errors, motorContactErrors(f)))
        guard let vehicle = pv.vehicle, let sel = pv.sel, let pricing = pv.pricing else {
            throw fail("Please fix the highlighted fields.", pv.errors)
        }
        var updated = existing
        updated.name = f.name.trimmed
        updated.email = f.email.trimmed
        updated.phone = f.phone.trimmed
        updated.vehicle = vehicle
        updated.sel = sel
        updated.pricing = pricing
        updated.partnerCode = blankToNil(f.partnerCode.trimmed.uppercased())
        var s = state
        s.motorQuotes = s.motorQuotes.map { $0.reference == ref ? updated : $0 }
        commit(s)
        return updated
    }

    func deleteMotorQuote(_ ref: String) throws {
        guard let q = state.motorQuotes.first(where: { $0.reference == ref }) else { return }
        if q.status == "purchased" {
            throw fail("A purchased quote can\u{2019}t be deleted \u{2013} it backs policy \(q.policyNumber ?? "null").")
        }
        var s = state
        s.motorQuotes = s.motorQuotes.filter { $0.reference != ref }
        commit(s)
    }

    func purchaseMotor(_ ref: String, _ f: MotorPurchaseForm) throws -> MotorPolicy {
        guard let q = motorQuote(ref) else { throw fail("Quote not found.") }
        if q.status == "purchased" { throw fail("This quote has already been purchased.") }
        if q.status == "expired" { throw fail("This quote has expired. Please start a new quote.") }
        var e: [String: String] = [:]
        let t = today()
        let start: String? = parseDate(f.startDate)
        let address = f.addressLine1.trimmed
        let city = f.city.trimmed
        let pincode = f.pincode.trimmed
        let engine = f.engineNo.trimmed.uppercased()
        let chassis = f.chassisNo.trimmed.uppercased()
        let alnum = "[A-Z0-9]{5,25}"
        if start == nil || start! < t || start! > InsDate.plusDays(t, 60) { e["startDate"] = "Use YYYY-MM-DD within the next 60 days." }
        if !lengthIn(address, 3...100) { e["addressLine1"] = "Enter your address." }
        if !lengthIn(city, 2...60) { e["city"] = "Enter your city." }
        if !fullMatch(pincode, "[1-9]\\d{5}") { e["pincode"] = "Enter a valid 6-digit pincode." }
        if !fullMatch(engine, alnum) { e["engineNo"] = "Enter the engine number (5\u{2013}25 letters/digits)." }
        if !fullMatch(chassis, alnum) { e["chassisNo"] = "Enter the chassis number (5\u{2013}25 letters/digits)." }
        if !q.sel.ownerPaOptOut {
            if !lengthIn(f.nomineeName.trimmed, 2...100) { e["nomineeName"] = "Enter the nominee\u{2019}s name." }
            if !["spouse", "parent", "child", "sibling", "other"].contains(f.nomineeRelation) { e["nomineeRelation"] = "Choose the relationship." }
        } else if !f.existingPaDeclared {
            e["existingPaDeclared"] = "Confirm you hold another personal accident policy."
        }
        if q.sel.ncb > 0 && f.prevInsurer.trimmed.count < 2 {
            e["prevInsurer"] = "Enter your previous insurer (needed for the no-claims bonus)."
        }
        if q.sel.plan == "od" {
            if f.tpPolicyNo.trimmed.count < 4 { e["tpPolicyNo"] = "Enter your existing third-party policy number." }
            let exp: String? = parseDate(f.tpExpiry)
            if exp == nil || exp! < (start ?? t) { e["tpExpiry"] = "The third-party policy must be valid on your start date (YYYY-MM-DD)." }
        }
        if MotorEngine.REGIONS[q.vehicle.region]?.puc == true && !f.pucDeclared {
            e["pucDeclared"] = "You must declare a valid PUC certificate."
        }
        if !f.declaration { e["declaration"] = "You must confirm the declaration." }
        let cardNumber = cleanCardNumber(f.cardNumber)
        cardErrors(f.cardName, cardNumber, f.expiry.trimmed, f.cvc.trimmed, &e)
        try failIf(e)
        if cardNumber == "4000000000000002" { throw fail("Your card was declined. Please try another card.") }
        if cardNumber == "4000000000009995" { throw fail("Your card has insufficient funds. Please try another card.") }

        let s0: String = start ?? t
        let ownerOptOut = q.sel.ownerPaOptOut
        let isOd = q.sel.plan == "od"
        let policy = MotorPolicy(
            policyNumber: newId("MP", Set(state.motorPolicies.map { $0.policyNumber })),
            quoteReference: q.reference, name: q.name, email: q.email, phone: q.phone,
            vehicle: q.vehicle, sel: q.sel, pricing: q.pricing,
            startDate: s0,
            endDate: InsDate.plusDays(InsDate.plusYears(s0, q.sel.tenure), -1),
            address: "\(address), \(city) \u{2013} \(pincode)",
            engineNo: engine, chassisNo: chassis,
            nomineeName: ownerOptOut ? nil : f.nomineeName.trimmed,
            nomineeRelation: ownerOptOut ? nil : f.nomineeRelation,
            prevInsurer: blankToNil(f.prevInsurer.trimmed),
            tpPolicyNo: isOd ? f.tpPolicyNo.trimmed : nil,
            tpExpiry: isOd ? f.tpExpiry.trimmed : nil,
            amountPaid: q.pricing.total, cardLast4: String(cardNumber.suffix(4)), issuedAt: TimeKit.nowInstant(),
            partnerCode: q.partnerCode
        )
        var s = state
        s.motorPolicies = [policy] + s.motorPolicies
        s.motorQuotes = s.motorQuotes.map { (item: MotorQuote) -> MotorQuote in
            if item.reference == ref {
                var c = item
                c.status = "purchased"
                c.policyNumber = policy.policyNumber
                return c
            }
            return item
        }
        s.commission = CommissionEngine.accrue(
            state.commission, policy.policyNumber, "motor", q.partnerCode, "INR",
            [CommSale(line: "motor_od", basis: Double(q.pricing.commissionOd)),
             CommSale(line: "motor_tp", basis: Double(q.pricing.commissionTp))]
        )
        commit(s)
        return policy
    }

    private func cardErrors(_ cardName: String, _ cardNumber: String, _ expiry: String, _ cvc: String, _ e: inout [String: String]) {
        if !lengthIn(cardName.trimmed, 2...100) { e["cardName"] = "Enter the name on the card." }
        if !fullMatch(cardNumber, "\\d{13,19}") || !luhn(cardNumber) { e["cardNumber"] = "Enter a valid card number." }
        if let msg = expiryError(expiry) { e["expiry"] = msg }
        if !fullMatch(cvc, "\\d{3,4}") { e["cvc"] = "Enter the 3 or 4 digit security code." }
    }

    func updateMotorPolicyDetails(_ num: String, _ address: String, _ nomineeName: String, _ nomineeRelation: String) throws -> MotorPolicy {
        guard let p = motorPolicy(num) else { throw fail("Policy not found.") }
        var e: [String: String] = [:]
        if !lengthIn(address.trimmed, 5...200) { e["address"] = "Enter your address." }
        if !p.sel.ownerPaOptOut {
            if !lengthIn(nomineeName.trimmed, 2...100) { e["nomineeName"] = "Enter the nominee\u{2019}s name." }
            if !["spouse", "parent", "child", "sibling", "other"].contains(nomineeRelation) { e["nomineeRelation"] = "Choose the relationship." }
        }
        try failIf(e)
        var updated = p
        updated.address = address.trimmed
        updated.nomineeName = p.sel.ownerPaOptOut ? nil : nomineeName.trimmed
        updated.nomineeRelation = p.sel.ownerPaOptOut ? nil : nomineeRelation
        var s = state
        s.motorPolicies = s.motorPolicies.map { $0.policyNumber == num ? updated : $0 }
        commit(s)
        return updated
    }

    /// Free-look (15 days) or before start: full refund. Otherwise pro-rata of the unused period, less a 250 fee.
    func cancelMotorPolicy(_ num: String) throws -> MotorPolicy {
        guard let p = motorPolicy(num) else { throw fail("Policy not found.") }
        let st = motorState(p)
        if st == "cancelled" { throw fail("This policy is already cancelled.") }
        if st == "expired" { throw fail("This policy has already expired.") }
        let t = today()
        let issuedDay = String(p.issuedAt.prefix(10))
        let freeLook = InsDate.daysBetween(issuedDay, t) <= InsuranceStore.freeLookDays
        let total = InsDate.daysBetween(p.startDate, p.endDate) + 1
        let full = freeLook || t < p.startDate
        let ratio: Double = full ? 1.0 : Double(max(0, InsDate.daysBetween(t, p.endDate))) / Double(total)
        let fee: Double = full ? 0.0 : 250.0
        let refund = Refund(
            amount: max(0.0, jround(Double(p.amountPaid) * ratio - fee)),
            fee: fee, freeLook: freeLook, unusedRatio: jround(ratio * 1000) / 1000.0, currency: "INR"
        )
        var updated = p
        updated.cancelledAt = TimeKit.nowInstant()
        updated.refund = refund
        var s = state
        s.motorPolicies = s.motorPolicies.map { $0.policyNumber == num ? updated : $0 }
        s.commission = CommissionEngine.clawback(state.commission, num, ratio)
        commit(s)
        return updated
    }

    func deleteMotorPolicy(_ num: String) {
        guard let p = motorPolicy(num) else { return }
        var s = state
        s.motorPolicies = s.motorPolicies.filter { $0.policyNumber != num }
        s.motorQuotes = s.motorQuotes.map { (item: MotorQuote) -> MotorQuote in
            if item.reference == p.quoteReference && item.status == "purchased" {
                var c = item
                c.status = "quoted"
                c.policyNumber = nil
                return c
            }
            return item
        }
        commit(s)
    }

    // MARK: partners & commission

    func commissionState() -> CommissionState { state.commission }
    func partners() -> [Partner] { state.commission.partners }
    func partner(_ code: String) -> Partner? { CommissionEngine.partner(state.commission, code) }

    func ledger(_ partnerCode: String? = nil) -> [LedgerEntry] {
        state.commission.ledger
            .filter { partnerCode == nil || $0.partnerCode == partnerCode }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func payouts(_ partnerCode: String? = nil) -> [Payout] {
        state.commission.payouts
            .filter { partnerCode == nil || $0.partnerCode == partnerCode }
            .sorted { $0.paidAt > $1.paidAt }
    }

    private func editCommission(_ block: (CommissionState) throws -> CommissionState) throws {
        var s = state
        s.commission = try block(state.commission)
        commit(s)
    }

    func createPartner(_ f: PartnerFormData) throws { try editCommission { try CommissionEngine.createPartner($0, f) } }
    func updatePartner(_ code: String, _ f: PartnerFormData) throws { try editCommission { try CommissionEngine.updatePartner($0, code, f) } }
    func setPartnerStatus(_ code: String, _ status: String) throws { try editCommission { try CommissionEngine.setStatus($0, code, status) } }
    func deletePartner(_ code: String) throws { try editCommission { try CommissionEngine.deletePartner($0, code) } }
    func setRule(_ type: String, _ line: String, _ pct: String) throws { try editCommission { try CommissionEngine.setRule($0, type, line, pct) } }
    func resetRules() { _ = try? editCommission { CommissionEngine.resetRules($0) } }

    @discardableResult
    func runPayout(_ code: String?) throws -> [Payout] {
        let result = try CommissionEngine.runPayout(state.commission, code)
        var s = state
        s.commission = result.0
        commit(s)
        return result.1
    }

    /// What-if calculator. product = business (a = net premium) or motor (a = OD + add-ons, b = third party).
    func commissionCalc(_ partnerCode: String, _ product: String, _ a: String, _ b: String) throws -> CommCalc {
        var e: [String: String] = [:]
        func num(_ k: String, _ v: String) -> Double {
            let n: Double = v.isBlank ? 0.0 : (Double(v.trimmed) ?? Double.nan)
            if n.isNaN || n < 0 || n > 1e10 { e[k] = "Enter a valid amount." }
            return n.isNaN ? 0.0 : n
        }
        var sales: [CommSale] = []
        if product == "motor" {
            let od = num("a", a)
            let tp = num("b", b)
            sales = [CommSale(line: "motor_od", basis: od), CommSale(line: "motor_tp", basis: tp)]
        } else {
            sales = [CommSale(line: "business", basis: num("a", a))]
        }
        if partner(partnerCode) == nil { e["partner"] = "Choose a partner." }
        if e.isEmpty && !sales.contains(where: { $0.basis > 0 }) { e["a"] = "Enter a premium greater than 0." }
        try failIf(e)
        guard let calc = CommissionEngine.compute(state.commission, partnerCode, product == "motor" ? "INR" : "GBP", sales) else {
            throw fail("Choose a partner.", ["partner": "Choose a partner."])
        }
        return calc
    }

    // MARK: demo data

    func resetToDemoData() { commit(InsuranceStore.seedState()) }

    func clearAll() {
        var s = InsState()
        s.schema = InsuranceStore.schemaVersion
        s.commission = CommissionState(rules: CommissionEngine.DEFAULT_RULES)
        commit(s)
    }

    fileprivate static func seedState() -> InsState {
        let email = "demo@expleo.com"
        let input = QuoteInput(
            industry: "tech", turnover: 450000.0, employees: 6,
            covers: ["pl", "cyber", "contents"], limit: 2, excess: 250
        )
        let t = TimeKit.today()
        let quote = InsQuote(
            reference: "ETI-DEMO01", name: "Demo Customer", email: email, input: input,
            validUntil: InsDate.plusDays(t, 30)
        )
        let start = InsDate.plusDays(t, -180)
        let pricing = InsuranceEngine.calculate(input, loadingPct: 0, ncdVoid: false)
        let policy = InsPolicy(
            policyNumber: "POL-DEMO01", quoteReference: "ETI-SEED01", name: "Demo Customer", email: email,
            tradingName: "Demo Digital Ltd", address: "1 Demo Street, London, EC1A 1BB", input: input,
            startDate: start, endDate: InsDate.plusDays(InsDate.plusYears(start, 1), -1), paymentFrequency: "monthly",
            amountPaid: pricing.monthly, annual: pricing.annual, cardLast4: "4242", issuedAt: TimeKit.nowInstant()
        )
        let claim = InsClaim(
            reference: "CLM-DEMO01", policyNumber: "POL-DEMO01", type: "cyber",
            incidentDate: InsDate.plusDays(t, -5),
            description: "Phishing attack compromised a shared mailbox; customer data may have been accessed.",
            estimate: 4500.0, excess: 250, limit: 2, status: "assessing",
            history: [
                ClaimEvent(status: "received", at: InsDate.instantMinusSeconds(2 * 86400), note: CLAIM_FLOW[0].second),
                ClaimEvent(status: "assessing", at: InsDate.instantMinusSeconds(86400), note: CLAIM_FLOW[1].second),
            ]
        )
        // Motor demo quote + policy (same data as the web app's seed) and partner/commission demo data.
        let year = InsDate.currentYear()
        let vehicleResult = MotorEngine.validateVehicle(
            MotorFormData(type: "car", make: "Maruti Suzuki", model: "Swift", fuel: "petrol", regNo: "KA01AB1234",
                          regMonth: "\(year - 3)-06", region: "bengaluru")
        )
        let mv: MotorVehicle = vehicleResult.1!
        let selResult = MotorEngine.validateSelection(
            MotorFormData(plan: "comprehensive", tenure: "1", ncb: "25", addons: ["zerodep", "rsa"]), mv
        )
        let msel: MotorSelection = selResult.1
        let mrange = selResult.2
        let mpricing = MotorEngine.price(mv, msel, mrange)
        let mquote = MotorQuote(
            reference: "MQ-DEMO01", name: "Demo Customer", email: email, phone: "9876543210",
            vehicle: mv, sel: msel, pricing: mpricing, status: "quoted", validUntil: InsDate.plusDays(t, 15)
        )
        let mstart = InsDate.plusDays(t, -60)
        let mpolicy = MotorPolicy(
            policyNumber: "MP-DEMO01", quoteReference: "MQ-SEED01", name: "Demo Customer", email: email, phone: "9876543210",
            vehicle: mv, sel: msel, pricing: mpricing,
            startDate: mstart, endDate: InsDate.plusDays(InsDate.plusYears(mstart, 1), -1),
            address: "12 MG Road, Bengaluru \u{2013} 560001",
            engineNo: "K12MN1234567", chassisNo: "MA3FJEB1S00123456",
            nomineeName: "Demo Nominee", nomineeRelation: "spouse", prevInsurer: "Sample General",
            tpPolicyNo: nil, tpExpiry: nil,
            amountPaid: mpricing.total, cardLast4: "4242", issuedAt: InsDate.instantMinusSeconds(60 * 86400)
        )
        return InsState(
            schema: schemaVersion, quotes: [quote], policies: [policy], claims: [claim],
            motorQuotes: [mquote], motorPolicies: [mpolicy], commission: CommissionEngine.seed()
        )
    }

    // MARK: formatting (Kotlin companion object)

    private static func formatted(_ value: Double, fractionDigits: Int, locale: String) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: locale)
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = fractionDigits
        f.maximumFractionDigits = fractionDigits
        f.roundingMode = .halfUp
        return f.string(from: NSNumber(value: value)) ?? String(format: "%.\(fractionDigits)f", value)
    }

    /// `\u{00A3}1,234.56`
    static func gbp(_ n: Double) -> String { "\u{00A3}" + formatted(n, fractionDigits: 2, locale: "en_GB") }
    /// `\u{00A3}1,235`
    static func gbp0(_ n: Double) -> String { "\u{00A3}" + formatted(n, fractionDigits: 0, locale: "en_GB") }
    /// `\u{20B9}12,34,567` (Indian digit grouping, rounded to a whole rupee)
    static func inr(_ n: Double) -> String { "\u{20B9}" + formatted(jround(n), fractionDigits: 0, locale: "en_IN") }
    static func inr(_ n: Int) -> String { inr(Double(n)) }
}
