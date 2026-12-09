import Foundation
import CommonCrypto

// MARK: - User-facing errors raised by on-device stores (Android: LocalException & friends)

/// Any error whose `message` is already localised and can be shown to the user as-is.
protocol UserFacingError: Error {
    var message: String { get }
}

/// Failure raised by the local (on-device) backend; the message is already localised.
struct LocalException: UserFacingError {
    var message: String
    init(_ message: String) { self.message = message }
}

/// A wrong or locked UPI PIN, as opposed to a failure of the payment itself.
struct PinException: UserFacingError {
    var message: String
    init(_ message: String) { self.message = message }
}

/// A validation failure that belongs to a specific wizard step so the UI can jump back to it.
struct OnboardingException: UserFacingError {
    var message: String
    var step: Int
    init(message: String, step: Int) { self.message = message; self.step = step }
}

extension KycException: UserFacingError {}

// MARK: - Small string helpers

extension String {
    /// Kotlin `trim()`.
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Kotlin `isBlank()`.
    var isBlank: Bool { trimmed.isEmpty }
}

/// True when the whole string matches `pattern` (Kotlin `Regex.matches`). `pattern` must NOT contain anchors.
func fullMatch(_ value: String, _ pattern: String) -> Bool {
    value.range(of: "^(?:" + pattern + ")\\z", options: .regularExpression) != nil
}

// MARK: - Dates and instants (Java time equivalents)

enum TimeKit {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone.autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.autoupdatingCurrent
        return c
    }

    /// `Instant.now().toString()`.
    static func nowInstant() -> String { fractional.string(from: Date()) }

    static func instantString(_ date: Date) -> String { fractional.string(from: date) }

    /// Accepts instants with or without fractional seconds.
    static func parseInstant(_ value: String) -> Date? {
        if let d = fractional.date(from: value) { return d }
        return plain.date(from: value)
    }

    /// `LocalDate.now().toString()` (device time zone).
    static func today() -> String { dayFormatter.string(from: Date()) }

    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }

    /// Strict `LocalDate.parse` (yyyy-MM-dd, real calendar date).
    static func parseDay(_ value: String) -> Date? {
        guard value.count == 10, let d = dayFormatter.date(from: value), dayFormatter.string(from: d) == value else { return nil }
        return d
    }

    /// Local calendar day (yyyy-MM-dd) of an instant string; falls back to the first 10 chars, then today.
    static func localDay(ofInstant value: String) -> String {
        if let d = parseInstant(value) { return day(d) }
        let head = String(value.prefix(10))
        if parseDay(head) != nil { return head }
        return today()
    }

    /// Whole years elapsed between two dates (`ChronoUnit.YEARS.between`).
    static func years(from start: Date, to end: Date) -> Int {
        calendar.dateComponents([.year], from: start, to: end).year ?? 0
    }

    static func millisHex() -> String { String(Int64(Date().timeIntervalSince1970 * 1000), radix: 16) }

    /// Stand-in for `System.nanoTime()`; only used to make ids unique.
    static func nanoTime() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
}

// MARK: - Crypto helpers

enum SecretHasher {
    static let iterations = 60_000

    static func randomBytes(_ count: Int) -> [UInt8] {
        (0..<count).map { _ in UInt8.random(in: 0...255) }
    }

    static func newSaltBase64() -> String { Data(randomBytes(16)).base64EncodedString() }

    /// Salted PBKDF2-HMAC-SHA256 (256 bit), Base64 encoded.
    static func hash(_ secret: String, salt: [UInt8]) -> String {
        var derived = [UInt8](repeating: 0, count: 32)
        let status: Int32 = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2),
            secret, secret.utf8.count,
            salt, salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
            UInt32(iterations),
            &derived, derived.count
        )
        if status != Int32(kCCSuccess) { return "" }
        return Data(derived).base64EncodedString()
    }

    static func hash(_ secret: String, saltBase64: String) -> String {
        let salt: [UInt8] = Array(Data(base64Encoded: saltBase64) ?? Data())
        return hash(secret, salt: salt)
    }
}

// MARK: - Persistence helper

/// JSON-in-UserDefaults storage used by the local stores (Android: SharedPreferences + kotlinx JSON).
enum LocalJSON {
    static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func remove(key: String) { UserDefaults.standard.removeObject(forKey: key) }
}

/// Sanitise a file name for storage (Android: replace [^A-Za-z0-9._-] with _).
func safeFileName(_ name: String) -> String {
    name.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
}

/// Read once as `Documents`, creating nothing.
func documentsDirectory() -> URL {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
}
