import Foundation

// Port of Android data/Onboarding.kt: account-opening profile + per-step validation.

/// Attachment kinds collected during onboarding.
enum DocKind {
    static let idFront = "id_front"
    static let idBack = "id_back"
    static let selfie = "selfie"
    static let proofOfAddress = "proof_of_address"
    static let incomeProof = "income_proof"
    static let signature = "signature"
}

/// A file stored on the device (staged during onboarding, then moved into the user's private folder).
struct StoredFile: Codable, Hashable {
    var kind: String
    var filename: String
    var mime: String
    var sizeBytes: Int64
}

/// Everything collected in the account-opening flow. Stored on the device only.
struct LocalProfile: Codable, Hashable {
    // personal
    var title: String = ""
    var firstName: String = ""
    var lastName: String = ""
    var dateOfBirth: String = ""
    var nationality: String = ""
    var phone: String = ""
    // tax & compliance
    var taxCountry: String = ""
    var taxId: String = ""
    var politicallyExposed: Bool = false
    // address
    var street: String = ""
    var city: String = ""
    var postcode: String = ""
    var country: String = ""
    // employment & funds
    var employmentStatus: String = ""
    var employer: String = ""
    var occupation: String = ""
    var incomeBand: String = ""
    var sourceOfFunds: String = ""
    var accountPurpose: String = ""
    // account setup
    var openSavings: Bool = false
    var currency: String = "EUR"
    var virtualCard: Bool = false
    // identity document
    var idType: String = ""
    var idNumber: String = ""
    var idIssuingCountry: String = ""
    var idExpiry: String = ""
    // attachments + consents
    var files: [StoredFile] = []
    var acceptedTerms: Bool = false
    var acceptedPrivacy: Bool = false
    var declaredTrue: Bool = false
    var marketingOptIn: Bool = false
    var signedAt: String = ""
    var verificationStatus: String = "pending_review"

    var fullName: String { "\(firstName) \(lastName)".trimmed }
}

extension LocalProfile {
    // Tolerant decoding: missing/null fields fall back to defaults (Kotlin `coerceInputValues`).
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.v(.title, title)
        firstName = c.v(.firstName, firstName)
        lastName = c.v(.lastName, lastName)
        dateOfBirth = c.v(.dateOfBirth, dateOfBirth)
        nationality = c.v(.nationality, nationality)
        phone = c.v(.phone, phone)
        taxCountry = c.v(.taxCountry, taxCountry)
        taxId = c.v(.taxId, taxId)
        politicallyExposed = c.v(.politicallyExposed, politicallyExposed)
        street = c.v(.street, street)
        city = c.v(.city, city)
        postcode = c.v(.postcode, postcode)
        country = c.v(.country, country)
        employmentStatus = c.v(.employmentStatus, employmentStatus)
        employer = c.v(.employer, employer)
        occupation = c.v(.occupation, occupation)
        incomeBand = c.v(.incomeBand, incomeBand)
        sourceOfFunds = c.v(.sourceOfFunds, sourceOfFunds)
        accountPurpose = c.v(.accountPurpose, accountPurpose)
        openSavings = c.v(.openSavings, openSavings)
        currency = c.v(.currency, currency)
        virtualCard = c.v(.virtualCard, virtualCard)
        idType = c.v(.idType, idType)
        idNumber = c.v(.idNumber, idNumber)
        idIssuingCountry = c.v(.idIssuingCountry, idIssuingCountry)
        idExpiry = c.v(.idExpiry, idExpiry)
        files = c.v(.files, files)
        acceptedTerms = c.v(.acceptedTerms, acceptedTerms)
        acceptedPrivacy = c.v(.acceptedPrivacy, acceptedPrivacy)
        declaredTrue = c.v(.declaredTrue, declaredTrue)
        marketingOptIn = c.v(.marketingOptIn, marketingOptIn)
        signedAt = c.v(.signedAt, signedAt)
        verificationStatus = c.v(.verificationStatus, verificationStatus)
    }
}

enum Onboarding {
    static let stepAccount = 0
    static let stepPersonal = 1
    static let stepAddress = 2
    static let stepEmployment = 3
    static let stepSetup = 4
    static let stepIdentity = 5
    static let stepSignature = 6
    static let stepReview = 7
    static let stepCount = 8

    static let titles: [String] = ["mr", "mrs", "ms", "miss", "mx", "dr"]
    static let employment: [String] = ["employed", "self-employed", "student", "retired", "unemployed"]
    static let incomeBands: [String] = ["lt20", "20to50", "50to100", "gt100"]
    static let sources: [String] = ["salary", "savings", "business", "pension", "investments", "inheritance", "other"]
    static let purposes: [String] = ["p_everyday", "p_savings", "p_salary", "p_bills", "p_travel"]
    static let idTypes: [String] = ["passport", "national_id", "driving_licence"]
    static let currencies: [String] = ["EUR", "GBP", "USD", "INR"]
    static let maxFileBytes: Int = 10 * 1024 * 1024

    /// ISO country codes (code, localised display name) ordered by display name.
    static func countries() -> [(code: String, name: String)] {
        let locale = Locale(identifier: Localizer.shared.language)
        var result: [(code: String, name: String)] = []
        for code in Locale.isoRegionCodes {
            let name = locale.localizedString(forRegionCode: code) ?? ""
            if !name.isBlank { result.append((code: code, name: name)) }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func requiredDocs(_ profile: LocalProfile) -> [String] {
        var docs: [String] = [DocKind.idFront]
        if profile.idType != "passport" { docs.append(DocKind.idBack) }
        docs.append(DocKind.selfie)
        docs.append(DocKind.proofOfAddress)
        return docs
    }

    private static func hasLetter(_ s: String) -> Bool { s.contains { $0.isLetter } }
    private static func hasDigit(_ s: String) -> Bool {
        s.unicodeScalars.contains { CharacterSet.decimalDigits.contains($0) }
    }
    private static func digitCount(_ s: String) -> Int {
        s.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }.count
    }

    // MARK: Per-step validation (nil = OK)

    static func validateAccount(username: String, email: String, password: String, confirm: String, phone: String, store: LocalAccountStore?) -> String? {
        let name = username.trimmed
        if !fullMatch(name, "[A-Za-z0-9._-]{3,20}") { return tr("reg_username_invalid") }
        if let store = store, store.isReserved(name) || store.hasUser(name) { return tr("reg_username_taken") }
        if !fullMatch(email.trimmed, "[^@\\s]+@[^@\\s]+\\.[^@\\s]+") { return tr("reg_email_invalid") }
        let digits = digitCount(phone)
        if !fullMatch(phone.trimmed, "\\+?[0-9 ()-]+") || !(7...15).contains(digits) { return tr("ob_phone_invalid") }
        if password.utf16.count < 8 || !hasLetter(password) || !hasDigit(password) { return tr("reg_password_weak") }
        if password != confirm { return tr("reg_password_mismatch") }
        return nil
    }

    static func validatePersonal(_ p: LocalProfile) -> String? {
        if p.title.isBlank || p.firstName.isBlank || p.lastName.isBlank { return tr("ob_name_required") }
        guard let dob = TimeKit.parseDay(p.dateOfBirth) else { return tr("ob_dob_invalid") }
        if TimeKit.years(from: dob, to: Date()) < 18 { return tr("ob_dob_age") }
        if p.nationality.isBlank { return tr("ob_nationality_required") }
        if p.taxCountry.isBlank || !fullMatch(p.taxId.trimmed, "[A-Za-z0-9/-]{4,20}") { return tr("ob_tax_required") }
        return nil
    }

    static func validateAddress(_ p: LocalProfile) -> String? {
        if p.street.isBlank || p.city.isBlank || p.country.isBlank { return tr("kyc_address_required") }
        if !fullMatch(p.postcode.trimmed, "[A-Za-z0-9 -]{3,10}") { return tr("ob_postcode_invalid") }
        return nil
    }

    static func validateEmployment(_ p: LocalProfile) -> String? {
        if p.employmentStatus.isBlank { return tr("ob_employment_required") }
        if (p.employmentStatus == "employed" || p.employmentStatus == "self-employed") && (p.employer.isBlank || p.occupation.isBlank) {
            return tr("ob_employer_required")
        }
        if p.incomeBand.isBlank || p.sourceOfFunds.isBlank || p.accountPurpose.isBlank { return tr("ob_funds_required") }
        return nil
    }

    static func validateSetup(_ p: LocalProfile) -> String? {
        currencies.contains(p.currency) ? nil : tr("err_400")
    }

    static func validateIdentity(_ p: LocalProfile, attached: Set<String>) -> String? {
        if p.idType.isBlank || p.idIssuingCountry.isBlank || !fullMatch(p.idNumber.trimmed, "[A-Za-z0-9]{5,20}") {
            return tr("ob_id_required")
        }
        guard let expiry = TimeKit.parseDay(p.idExpiry) else { return tr("ob_id_expiry_invalid") }
        // `expiry.isAfter(today)`: compare calendar days (date-only strings sort lexicographically).
        if !(TimeKit.day(expiry) > TimeKit.today()) { return tr("ob_id_expiry_invalid") }
        let missing = requiredDocs(p).filter { !attached.contains($0) }
        if !missing.isEmpty { return tr("ob_docs_missing") }
        return nil
    }

    static func validateSignature(_ p: LocalProfile, attached: Set<String>) -> String? {
        if !attached.contains(DocKind.signature) { return tr("ob_signature_required") }
        if !p.acceptedTerms || !p.acceptedPrivacy { return tr("ob_terms_required") }
        if !p.declaredTrue { return tr("ob_declaration_required") }
        return nil
    }

    /// Re-checks every step; throws an `OnboardingException` naming the first step that fails.
    static func validateAll(username: String, email: String, password: String, profile: LocalProfile,
                            attached: Set<String>, store: LocalAccountStore) throws {
        func check(_ step: Int, _ message: String?) throws {
            if let m = message { throw OnboardingException(message: m, step: step) }
        }
        try check(stepAccount, validateAccount(username: username, email: email, password: password, confirm: password, phone: profile.phone, store: store))
        try check(stepPersonal, validatePersonal(profile))
        try check(stepAddress, validateAddress(profile))
        try check(stepEmployment, validateEmployment(profile))
        try check(stepSetup, validateSetup(profile))
        try check(stepIdentity, validateIdentity(profile, attached: attached))
        try check(stepSignature, validateSignature(profile, attached: attached))
    }
}
