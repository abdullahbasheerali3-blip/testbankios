import Foundation

// Port of Android data/LocalServices.kt: cheque and UPI data for the signed-in user, stored on the device only.

/// One cheque-related request: a deposit, a chequebook order or a stop-payment.
struct ChequeItem: Codable, Hashable, Identifiable {
    var id: String
    var kind: String // deposit | chequebook | stop
    var accountId: String
    var createdAt: String
    var status: String // deposit: clearing|cleared  chequebook: requested|dispatched|delivered  stop: stopped
    var number: String = ""
    var party: String = "" // drawer (deposit)
    var bank: String = ""
    var chequeDate: String = ""
    var amountMinor: Int64 = 0
    var currency: String = "EUR"
    var leaves: Int = 0
    var address: String = ""
    var reason: String = ""
    var credited: Bool = false
    var files: [StoredFile] = []
}

extension ChequeItem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: c.v(.id, ""), kind: c.v(.kind, "deposit"), accountId: c.v(.accountId, ""),
            createdAt: c.v(.createdAt, ""), status: c.v(.status, "")
        )
        number = c.v(.number, number)
        party = c.v(.party, party)
        bank = c.v(.bank, bank)
        chequeDate = c.v(.chequeDate, chequeDate)
        amountMinor = c.v(.amountMinor, amountMinor)
        currency = c.v(.currency, currency)
        leaves = c.v(.leaves, leaves)
        address = c.v(.address, address)
        reason = c.v(.reason, reason)
        credited = c.v(.credited, credited)
        files = c.v(.files, files)
    }
}

struct UpiProfile: Codable, Hashable {
    var upiId: String
    var accountId: String
    var pinSalt: String
    var pinHash: String
    var failedAttempts: Int = 0
    var createdAt: String
}

extension UpiProfile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            upiId: c.v(.upiId, ""), accountId: c.v(.accountId, ""), pinSalt: c.v(.pinSalt, ""),
            pinHash: c.v(.pinHash, ""), failedAttempts: c.v(.failedAttempts, 0), createdAt: c.v(.createdAt, "")
        )
    }
}

struct UpiTxn: Codable, Hashable, Identifiable {
    var id: String
    var at: String
    var type: String // sent | request
    var peer: String
    var amountMinor: Int64
    var currency: String
    var note: String = ""
    var status: String // success | pending | paid
    var accountId: String
}

extension UpiTxn {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: c.v(.id, ""), at: c.v(.at, ""), type: c.v(.type, "sent"), peer: c.v(.peer, ""),
            amountMinor: c.v(.amountMinor, Int64(0)), currency: c.v(.currency, "EUR"), note: c.v(.note, ""),
            status: c.v(.status, "success"), accountId: c.v(.accountId, "")
        )
    }
}

final class ServiceStore {
    static let handle = "exptb"
    static let clearingSeconds: Int = 90
    static let maxPinAttempts = 3
    static let perTxnLimitMinor: Int64 = 10_000_000 // 100,000.00
    static let dailyLimitMinor: Int64 = 20_000_000 // 200,000.00

    private let accounts: LocalAccountStore
    private let lock = NSRecursiveLock()
    private var chequeDir: URL { documentsDirectory().appendingPathComponent("cheques", isDirectory: true) }

    init(accounts: LocalAccountStore) { self.accounts = accounts }

    private func key(_ name: String) -> String { "services_local.\(name)_\(accounts.userKey())" }

    // MARK: cheques

    func cheques() -> [ChequeItem] {
        lock.lock(); defer { lock.unlock() }
        return LocalJSON.load([ChequeItem].self, key: key("cheques")) ?? []
    }

    private func saveCheques(_ items: [ChequeItem]) {
        lock.lock(); defer { lock.unlock() }
        LocalJSON.save(items, key: key("cheques"))
    }

    /// Advances time-based statuses (clearing, dispatch) and returns the up-to-date list.
    /// A cleared deposit on a locally created account credits the account exactly once.
    func settle() -> [ChequeItem] {
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        let localSession = accounts.hasActiveUser()
        let updated: [ChequeItem] = cheques().map { item -> ChequeItem in
            var c = item
            let created = TimeKit.parseInstant(c.createdAt) ?? now
            let age = Int(now.timeIntervalSince(created))
            if c.kind == "deposit" && c.status == "clearing" && age >= ServiceStore.clearingSeconds {
                var credited = c.credited
                if localSession && !credited {
                    let counterparty = c.party.isBlank ? tr("chq_title") : c.party
                    if (try? accounts.postTransaction(
                        accountId: c.accountId, amountMinor: c.amountMinor, counterparty: counterparty,
                        reference: tr("chq_deposit_ref", c.number), category: "cheque")) != nil {
                        credited = true
                    }
                }
                c.status = "cleared"
                c.credited = credited
            } else if c.kind == "chequebook" && c.status == "requested" && age >= 120 {
                c.status = "dispatched"
            } else if c.kind == "chequebook" && c.status == "dispatched" && age >= 300 {
                c.status = "delivered"
            }
            return c
        }
        saveCheques(updated)
        return updated.sorted { $0.createdAt > $1.createdAt }
    }

    func newChequeId() -> String { "chq_\(TimeKit.millisHex())\(TimeKit.nanoTime() % 1000)" }

    /// Stores a cheque image (front/back) for a draft cheque.
    func attachChequeImage(chequeId: String, side: String, data: Data, filename: String, mime: String) throws -> StoredFile {
        if data.count > Onboarding.maxFileBytes { throw LocalException(tr("kyc_file_too_large")) }
        if !mime.hasPrefix("image/") { throw LocalException(tr("ob_file_type_image")) }
        removeChequeImage(chequeId: chequeId, side: side)
        try? FileManager.default.createDirectory(at: chequeDir, withIntermediateDirectories: true)
        do {
            try data.write(to: chequeDir.appendingPathComponent("\(chequeId)__\(side)"))
        } catch {
            throw LocalException(tr("kyc_file_read_error"))
        }
        return StoredFile(kind: side, filename: filename.isEmpty ? "cheque" : filename, mime: mime, sizeBytes: Int64(data.count))
    }

    func chequeImage(chequeId: String, side: String) -> URL? {
        let url = chequeDir.appendingPathComponent("\(chequeId)__\(side)")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func removeChequeImage(chequeId: String, side: String) {
        try? FileManager.default.removeItem(at: chequeDir.appendingPathComponent("\(chequeId)__\(side)"))
    }

    func addCheque(_ item: ChequeItem) {
        lock.lock(); defer { lock.unlock() }
        saveCheques(cheques() + [item])
    }

    // MARK: UPI

    func upiProfile() -> UpiProfile? {
        lock.lock(); defer { lock.unlock() }
        return LocalJSON.load(UpiProfile.self, key: key("upi_profile"))
    }

    private func saveProfile(_ p: UpiProfile) {
        lock.lock(); defer { lock.unlock() }
        LocalJSON.save(p, key: key("upi_profile"))
    }

    func upiTxns() -> [UpiTxn] {
        lock.lock(); defer { lock.unlock() }
        let items = LocalJSON.load([UpiTxn].self, key: key("upi_txns")) ?? []
        return items.sorted { $0.at > $1.at }
    }

    private func saveTxns(_ items: [UpiTxn]) {
        lock.lock(); defer { lock.unlock() }
        LocalJSON.save(Array(items.suffix(200)), key: key("upi_txns"))
    }

    func isValidUpiId(_ id: String) -> Bool {
        fullMatch(id.trimmed, "[A-Za-z0-9._-]{2,40}@[A-Za-z]{2,20}")
    }

    private func isMobile(_ s: String) -> Bool { fullMatch(s, "\\+?\\d{10,15}") }

    func activateUpi(localPart: String, accountId: String, pin: String, confirm: String) throws -> UpiProfile {
        lock.lock(); defer { lock.unlock() }
        let id = "\(localPart.trimmed.lowercased())@\(ServiceStore.handle)"
        if !isValidUpiId(id) { throw LocalException(tr("upi_id_invalid")) }
        if !fullMatch(pin, "\\d{6}") { throw LocalException(tr("upi_pin_invalid")) }
        if pin != confirm { throw LocalException(tr("upi_pin_mismatch")) }
        let ownedAccounts: [Account] = try accounts.data().accounts
        if !ownedAccounts.contains(where: { $0.id == accountId }) { throw LocalException(tr("err_404")) }
        let salt = accounts.newSalt()
        let profile = UpiProfile(
            upiId: id, accountId: accountId, pinSalt: salt, pinHash: accounts.hashSecret(pin, saltBase64: salt),
            failedAttempts: 0, createdAt: TimeKit.nowInstant()
        )
        saveProfile(profile)
        return profile
    }

    /// Throws if the PIN is wrong (counting attempts) or the PIN is locked.
    func verifyPin(_ pin: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard var p = upiProfile() else { throw LocalException(tr("upi_not_active")) }
        if p.failedAttempts >= ServiceStore.maxPinAttempts { throw PinException(tr("upi_pin_locked")) }
        let ok = accounts.hashSecret(pin, saltBase64: p.pinSalt) == p.pinHash
        if !ok {
            let attempts = p.failedAttempts + 1
            p.failedAttempts = attempts
            saveProfile(p)
            throw PinException(
                attempts >= ServiceStore.maxPinAttempts ? tr("upi_pin_locked") : tr("upi_pin_wrong", ServiceStore.maxPinAttempts - attempts)
            )
        }
        if p.failedAttempts != 0 {
            p.failedAttempts = 0
            saveProfile(p)
        }
    }

    /// Re-sets the PIN after the user proves their account password (clears a lock).
    func resetPin(accountPassword: String, pin: String, confirm: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard let user = accounts.activeUser() else { throw LocalException(tr("err_401")) }
        if accounts.authenticate(username: user.username, password: accountPassword) == nil {
            throw LocalException(tr("local_invalid_credentials"))
        }
        if !fullMatch(pin, "\\d{6}") { throw LocalException(tr("upi_pin_invalid")) }
        if pin != confirm { throw LocalException(tr("upi_pin_mismatch")) }
        guard var p = upiProfile() else { throw LocalException(tr("upi_not_active")) }
        let salt = accounts.newSalt()
        p.pinSalt = salt
        p.pinHash = accounts.hashSecret(pin, saltBase64: salt)
        p.failedAttempts = 0
        saveProfile(p)
    }

    /// Sent today (in the account currency, minor units) for the daily limit.
    func sentToday() -> Int64 {
        let today = TimeKit.today()
        return upiTxns()
            .filter { $0.type == "sent" && TimeKit.localDay(ofInstant: $0.at) == today }
            .reduce(Int64(0)) { $0 + $1.amountMinor }
    }

    /// Pays `peer`; the caller has already verified the PIN.
    func pay(peer: String, amountMinor: Int64, note: String) throws -> UpiTxn {
        lock.lock(); defer { lock.unlock() }
        guard let p = upiProfile() else { throw LocalException(tr("upi_not_active")) }
        let target = peer.trimmed
        if !isMobile(target) && !isValidUpiId(target) { throw LocalException(tr("upi_payee_invalid")) }
        if target.caseInsensitiveCompare(p.upiId) == .orderedSame { throw LocalException(tr("upi_self_pay")) }
        if amountMinor <= 0 { throw LocalException(tr("err_400")) }
        if amountMinor > ServiceStore.perTxnLimitMinor { throw LocalException(tr("upi_limit_txn")) }
        if sentToday() + amountMinor > ServiceStore.dailyLimitMinor { throw LocalException(tr("upi_limit_daily")) }
        let txn = try accounts.postTransaction(
            accountId: p.accountId, amountMinor: -amountMinor, counterparty: target,
            reference: note.isBlank ? tr("upi_default_note") : note, category: "upi"
        )
        let record = UpiTxn(
            id: "upi_\(TimeKit.millisHex())", at: TimeKit.nowInstant(), type: "sent", peer: target,
            amountMinor: amountMinor, currency: txn.currency, note: note, status: "success", accountId: p.accountId
        )
        saveTxns(upiTxns() + [record])
        return record
    }

    func createRequest(payer: String, amountMinor: Int64, note: String) throws -> UpiTxn {
        lock.lock(); defer { lock.unlock() }
        guard let p = upiProfile() else { throw LocalException(tr("upi_not_active")) }
        let target = payer.trimmed
        if !isValidUpiId(target) && !isMobile(target) { throw LocalException(tr("upi_payee_invalid")) }
        if amountMinor <= 0 || amountMinor > ServiceStore.perTxnLimitMinor { throw LocalException(tr("upi_limit_txn")) }
        var currency = "EUR"
        if let list = try? accounts.data().accounts, let linked = list.first(where: { $0.id == p.accountId }) {
            currency = linked.currency
        }
        let record = UpiTxn(
            id: "upi_\(TimeKit.millisHex())", at: TimeKit.nowInstant(), type: "request", peer: target,
            amountMinor: amountMinor, currency: currency, note: note, status: "pending", accountId: p.accountId
        )
        saveTxns(upiTxns() + [record])
        return record
    }

    /// Demo: the payer settled a collect request, so the money lands in the linked account.
    func markRequestPaid(id: String) throws {
        lock.lock(); defer { lock.unlock() }
        let all = upiTxns()
        guard let req = all.first(where: { $0.id == id && $0.type == "request" && $0.status == "pending" }) else { return }
        try accounts.postTransaction(
            accountId: req.accountId, amountMinor: req.amountMinor, counterparty: req.peer,
            reference: req.note.isBlank ? tr("upi_default_note") : req.note, category: "upi"
        )
        saveTxns(all.map { t -> UpiTxn in
            var n = t
            if n.id == id { n.status = "paid" }
            return n
        })
    }

    /// `upi://pay?...` deep link / QR payload (Android `Uri.encode` semantics).
    func paymentLink(profile: UpiProfile, name: String, amountMinor: Int64, currency: String, note: String) -> String {
        func enc(_ s: String) -> String {
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
            return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
        }
        let amount = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), Double(amountMinor) / 100.0)
        return "upi://pay?pa=\(enc(profile.upiId))&pn=\(enc(name))&am=\(amount)&cu=\(enc(currency))&tn=\(enc(note))"
    }
}
