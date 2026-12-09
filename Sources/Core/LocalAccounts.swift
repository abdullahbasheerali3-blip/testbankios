import Foundation

// Port of Android data/LocalAccounts.kt: accounts created inside the app plus each one's banking data.
// Nothing here ever touches the remote API.

struct LocalUser: Codable, Hashable {
    var id: String
    var username: String
    var displayName: String
    var email: String
    var salt: String
    var passwordHash: String
    var createdAt: String
    var profile: LocalProfile = LocalProfile()

    func toUser() -> User {
        var u = User()
        u.id = id
        u.username = username
        u.displayName = displayName
        u.email = email
        u.role = "customer"
        u.status = "active"
        u.mfaEnabled = false
        u.createdAt = createdAt
        return u
    }
}

/// Everything a locally created user owns. Stored on the device only.
struct LocalUserData: Codable {
    var accounts: [Account] = []
    var transactions: [Transaction] = []
    var beneficiaries: [Beneficiary] = []
    var payments: [Payment] = []
    var standingOrders: [StandingOrder] = []
    var loans: [Loan] = []
    var loanApplications: [LoanApplication] = []
}

extension LocalUserData {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accounts = c.v(.accounts, accounts)
        transactions = c.v(.transactions, transactions)
        beneficiaries = c.v(.beneficiaries, beneficiaries)
        payments = c.v(.payments, payments)
        standingOrders = c.v(.standingOrders, standingOrders)
        loans = c.v(.loans, loans)
        loanApplications = c.v(.loanApplications, loanApplications)
    }
}

final class LocalAccountStore {
    static let welcomeCreditMinor: Int64 = 100_000
    private static let keyUsers = "local_accounts.users"
    private static let keyActive = "local_accounts.active_user"
    private static let dataPrefix = "local_accounts.data_"

    private let lock = NSRecursiveLock()
    private let defaults = UserDefaults.standard
    private var activeId: String?

    private var stagingDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("onboarding", isDirectory: true)
    }
    private var usersDir: URL {
        documentsDirectory().appendingPathComponent("local_users", isDirectory: true)
    }

    init() {
        activeId = defaults.string(forKey: LocalAccountStore.keyActive)
    }

    // MARK: users

    private func users() -> [LocalUser] {
        lock.lock(); defer { lock.unlock() }
        return LocalJSON.load([LocalUser].self, key: LocalAccountStore.keyUsers) ?? []
    }

    func hasUser(_ username: String) -> Bool {
        let name = username.trimmed
        return users().contains { $0.username.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Usernames that look like the seeded API test users are reserved so the two worlds never collide.
    func isReserved(_ username: String) -> Bool {
        fullMatch(username.lowercased(), "cust[0-9]+") || username.caseInsensitiveCompare("admin") == .orderedSame
    }

    /// Opens a new customer from the full onboarding form. Everything is re-validated here, the staged
    /// attachments are moved into the user's private storage, and the opening accounts are created.
    func register(username: String, email: String, password: String, profile: LocalProfile, files: [StoredFile]) throws -> LocalUser {
        lock.lock(); defer { lock.unlock() }
        let name = username.trimmed
        let attached = Set(files.map { $0.kind })
        try Onboarding.validateAll(username: name, email: email, password: password, profile: profile, attached: attached, store: self)
        // Every attachment must really be staged before we commit anything.
        if files.contains(where: { stagedFile(kind: $0.kind) == nil }) {
            throw OnboardingException(message: tr("ob_docs_missing"), step: Onboarding.stepIdentity)
        }

        let saltBytes = SecretHasher.randomBytes(16)
        let id = "usr_" + TimeKit.millisHex() + String(Int.random(in: 0..<4096), radix: 16)
        var clean = profile
        clean.firstName = profile.firstName.trimmed
        clean.lastName = profile.lastName.trimmed
        clean.phone = profile.phone.trimmed
        clean.taxId = profile.taxId.trimmed
        clean.street = profile.street.trimmed
        clean.city = profile.city.trimmed
        clean.postcode = profile.postcode.trimmed
        clean.employer = profile.employer.trimmed
        clean.occupation = profile.occupation.trimmed
        clean.idNumber = profile.idNumber.trimmed.uppercased()
        clean.files = files
        clean.signedAt = TimeKit.nowInstant()
        clean.verificationStatus = "pending_review"

        let user = LocalUser(
            id: id,
            username: name,
            displayName: clean.fullName,
            email: email.trimmed,
            salt: Data(saltBytes).base64EncodedString(),
            passwordHash: SecretHasher.hash(password, salt: saltBytes),
            createdAt: TimeKit.nowInstant(),
            profile: clean
        )
        commitFiles(userId: id, files: files)
        LocalJSON.save(users() + [user], key: LocalAccountStore.keyUsers)
        writeData(userId: id, data: welcomeData(user))
        return user
    }

    // MARK: attachments

    /// Copies a picked/captured file into temporary staging; nothing is kept for a user until `register`.
    func stageFile(kind: String, data: Data, filename: String, mime: String, allowPdf: Bool) throws -> StoredFile {
        if data.count > Onboarding.maxFileBytes { throw LocalException(tr("kyc_file_too_large")) }
        let ok = mime.hasPrefix("image/") || (allowPdf && mime == "application/pdf")
        if !ok { throw LocalException(tr(allowPdf ? "ob_file_type_any" : "ob_file_type_image")) }
        return try writeStaged(kind: kind, name: filename, mime: mime, data: data)
    }

    /// Stores the drawn signature (PNG bytes, e.g. `UIImage.pngData()`).
    func stageSignature(pngData: Data) throws -> StoredFile {
        try writeStaged(kind: DocKind.signature, name: "signature.png", mime: "image/png", data: pngData)
    }

    private func writeStaged(kind: String, name: String, mime: String, data: Data) throws -> StoredFile {
        unstage(kind: kind)
        try? FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        do {
            try data.write(to: stagingDir.appendingPathComponent("\(kind)__\(safeFileName(name))"))
        } catch {
            throw LocalException(tr("kyc_file_read_error"))
        }
        return StoredFile(kind: kind, filename: name, mime: mime, sizeBytes: Int64(data.count))
    }

    func unstage(kind: String) {
        for url in listFiles(stagingDir) where url.lastPathComponent.hasPrefix("\(kind)__") {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func stagedFile(kind: String) -> URL? {
        listFiles(stagingDir).first { $0.lastPathComponent.hasPrefix("\(kind)__") }
    }

    func clearStaged() { try? FileManager.default.removeItem(at: stagingDir) }

    /// A committed attachment belonging to `userId`.
    func userFile(userId: String, kind: String) -> URL? {
        listFiles(usersDir.appendingPathComponent(userId, isDirectory: true)).first { $0.lastPathComponent.hasPrefix("\(kind)__") }
    }

    private func listFiles(_ dir: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    }

    private func commitFiles(userId: String, files: [StoredFile]) {
        let dest = usersDir.appendingPathComponent(userId, isDirectory: true)
        try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        for f in files {
            guard let src = stagedFile(kind: f.kind) else { continue }
            let target = dest.appendingPathComponent(src.lastPathComponent)
            try? FileManager.default.removeItem(at: target)
            try? FileManager.default.copyItem(at: src, to: target)
        }
        clearStaged()
    }

    /// Returns the user when the credentials match, otherwise nil.
    func authenticate(username: String, password: String) -> LocalUser? {
        let name = username.trimmed
        guard let user = users().first(where: { $0.username.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
        guard let salt = Data(base64Encoded: user.salt) else { return nil }
        let candidate = SecretHasher.hash(password, salt: Array(salt))
        return (!candidate.isEmpty && candidate == user.passwordHash) ? user : nil
    }

    // MARK: session

    func hasActiveUser() -> Bool { activeUser() != nil }

    func activeUser() -> LocalUser? {
        lock.lock(); defer { lock.unlock() }
        guard let id = activeId else { return nil }
        return users().first { $0.id == id }
    }

    func signIn(_ user: LocalUser) {
        lock.lock(); defer { lock.unlock() }
        activeId = user.id
        defaults.set(user.id, forKey: LocalAccountStore.keyActive)
    }

    func signOut() {
        lock.lock(); defer { lock.unlock() }
        activeId = nil
        defaults.removeObject(forKey: LocalAccountStore.keyActive)
    }

    // MARK: per-user data

    private func requireActiveId() throws -> String {
        guard let id = activeId else { throw LocalException(tr("err_401")) }
        return id
    }

    func data() throws -> LocalUserData {
        lock.lock(); defer { lock.unlock() }
        return readData(userId: try requireActiveId())
    }

    /// Atomically read-modify-write the active user's data. `block` returns the new data and a result.
    @discardableResult
    func update<T>(_ block: (LocalUserData) throws -> (LocalUserData, T)) throws -> T {
        lock.lock(); defer { lock.unlock() }
        let id = try requireActiveId()
        let (next, result) = try block(readData(userId: id))
        writeData(userId: id, data: next)
        return result
    }

    private func readData(userId: String) -> LocalUserData {
        LocalJSON.load(LocalUserData.self, key: LocalAccountStore.dataPrefix + userId) ?? LocalUserData()
    }

    private func writeData(userId: String, data: LocalUserData) {
        LocalJSON.save(data, key: LocalAccountStore.dataPrefix + userId)
    }

    /// A new customer starts with a current account (plus savings if chosen) and a synthetic welcome credit.
    private func welcomeData(_ user: LocalUser) -> LocalUserData {
        let currency = user.profile.currency
        let accountId = "acc_\(user.id)_1"
        let current = Account(
            id: accountId, userId: user.id, name: tr("reg_default_account_name"), type: "current",
            currency: currency, balanceMinor: LocalAccountStore.welcomeCreditMinor, iban: generateIban(), status: "active"
        )
        let savings = Account(
            id: "acc_\(user.id)_2", userId: user.id, name: tr("reg_savings_account_name"), type: "savings",
            currency: currency, balanceMinor: 0, iban: generateIban(), status: "active"
        )
        let txn = Transaction(
            id: "txn_\(TimeKit.nanoTime())", accountId: accountId, bookedAt: TimeKit.nowInstant(), valueDate: TimeKit.today(),
            amountMinor: LocalAccountStore.welcomeCreditMinor, currency: currency,
            counterparty: tr("reg_welcome_counterparty"), reference: tr("reg_welcome_reference"),
            category: "income", balanceAfterMinor: LocalAccountStore.welcomeCreditMinor
        )
        var result = LocalUserData()
        result.accounts = user.profile.openSavings ? [current, savings] : [current]
        result.transactions = [txn]
        return result
    }

    /// Stable key for per-user local feature data (cheques, UPI). API users share the "api" bucket.
    func userKey() -> String { activeId ?? "api" }

    /// Books a debit (negative) or credit (positive) on one of the active local user's accounts and
    /// records the matching transaction. Fails if a debit would overdraw the account.
    @discardableResult
    func postTransaction(accountId: String, amountMinor: Int64, counterparty: String, reference: String, category: String) throws -> Transaction {
        try update { (data: LocalUserData) -> (LocalUserData, Transaction) in
            guard let account = data.accounts.first(where: { $0.id == accountId }) else { throw LocalException(tr("err_404")) }
            let newBalance = account.balanceMinor + amountMinor
            if newBalance < 0 { throw LocalException(tr("local_insufficient_funds")) }
            let txn = Transaction(
                id: "txn_\(TimeKit.nanoTime())", accountId: accountId, bookedAt: TimeKit.nowInstant(), valueDate: TimeKit.today(),
                amountMinor: amountMinor, currency: account.currency, counterparty: counterparty, reference: reference,
                category: category, balanceAfterMinor: newBalance
            )
            var next = data
            next.accounts = data.accounts.map { acc -> Account in
                var a = acc
                if a.id == accountId { a.balanceMinor = newBalance }
                return a
            }
            next.transactions = data.transactions + [txn]
            return (next, txn)
        }
    }

    // MARK: helpers

    /// Salted PBKDF2 digest, also used for the UPI PIN.
    func hashSecret(_ secret: String, saltBase64: String) -> String {
        SecretHasher.hash(secret, saltBase64: saltBase64)
    }

    func newSalt() -> String { SecretHasher.newSaltBase64() }

    /// Synthetic German-style IBAN with valid mod-97 check digits.
    private func generateIban() -> String {
        var bban = ""
        for _ in 0..<18 { bban += String(Int.random(in: 0..<10)) }
        var remainder = 0
        for ch in bban + "131400" { // D=13, E=14, check digits "00"
            remainder = (remainder * 10 + (ch.wholeNumberValue ?? 0)) % 97
        }
        let check = 98 - remainder
        return "DE" + String(format: "%02d", check) + bban
    }
}
