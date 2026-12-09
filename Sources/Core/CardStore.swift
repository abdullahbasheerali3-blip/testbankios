import Foundation
import CryptoKit

// Port of Android data/LocalBank.kt (CardStore + card models): local card management,
// controls, limits, lifecycle and spend tracking.

struct CardEvent: Codable, Hashable {
    var at: String
    var code: String
    var arg: String = ""
}

extension CardEvent {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(at: c.v(.at, ""), code: c.v(.code, ""), arg: c.v(.arg, ""))
    }
}

struct CardSettings: Codable, Hashable {
    var cardId: String
    var online: Bool = true
    var contactless: Bool = true
    var atm: Bool = true
    var international: Bool = true
    var dailyLimitMinor: Int64 = 100_000
    var monthlyLimitMinor: Int64 = 500_000
    /// blocked / cancelled applied on top of a server card's own status.
    var statusOverride: String? = nil
    var pinHash: String? = nil
    var events: [CardEvent] = []
}

extension CardSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(cardId: c.v(.cardId, ""))
        online = c.v(.online, online)
        contactless = c.v(.contactless, contactless)
        atm = c.v(.atm, atm)
        international = c.v(.international, international)
        dailyLimitMinor = c.v(.dailyLimitMinor, dailyLimitMinor)
        monthlyLimitMinor = c.v(.monthlyLimitMinor, monthlyLimitMinor)
        statusOverride = c.o(.statusOverride)
        pinHash = c.o(.pinHash)
        events = c.v(.events, events)
    }
}

struct LocalCard: Codable, Hashable, Identifiable {
    var id: String
    var accountId: String
    var holderName: String
    var brand: String // visa | mastercard
    var type: String // debit | credit
    var form: String // physical | virtual
    var pan: String
    var cvv: String
    var expiry: String
    var status: String // inactive | active | frozen | blocked | cancelled
    var createdAt: String
    var replacesId: String? = nil
}

struct CardPurchase: Codable, Hashable, Identifiable {
    var id: String
    var cardId: String
    var at: String
    var merchant: String
    var amountMinor: Int64
    var currency: String
    var channel: String // pos | contactless | online | atm
    var approved: Bool
    var reason: String = ""
}

extension CardPurchase {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: c.v(.id, ""), cardId: c.v(.cardId, ""), at: c.v(.at, ""), merchant: c.v(.merchant, ""),
            amountMinor: c.v(.amountMinor, Int64(0)), currency: c.v(.currency, "EUR"), channel: c.v(.channel, "pos"),
            approved: c.v(.approved, false), reason: c.v(.reason, "")
        )
    }
}

private struct CardState: Codable {
    var cards: [LocalCard] = []
    var settings: [CardSettings] = []
    var purchases: [CardPurchase] = []
}

extension CardState {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cards = c.v(.cards, cards)
        settings = c.v(.settings, settings)
        purchases = c.v(.purchases, purchases)
    }
}

/// Kotlin's `kotlin.random.Random(seed)` (XorWow), so server-card details match the Android app exactly.
private struct KotlinRandom {
    private var x: UInt32
    private var y: UInt32
    private var z: UInt32 = 0
    private var w: UInt32 = 0
    private var v: UInt32
    private var addend: UInt32

    init(seed: Int64) {
        let seed1 = UInt32(truncatingIfNeeded: seed)
        let seed2 = UInt32(truncatingIfNeeded: seed >> 32)
        x = seed1
        y = seed2
        v = ~seed1
        addend = (seed1 << 10) ^ (seed2 >> 4)
        for _ in 0..<64 { _ = nextBits32() }
    }

    private mutating func nextBits32() -> UInt32 {
        var t = x
        t ^= (t >> 2)
        x = y
        y = z
        z = w
        let v0 = v
        w = v0
        t = (t ^ (t << 1)) ^ v0 ^ (v0 << 4)
        v = t
        addend = addend &+ 362437
        return t &+ addend
    }

    /// `nextInt(from, until)` for positive ranges.
    mutating func nextInt(_ from: Int32, _ until: Int32) -> Int32 {
        let n: Int32 = until - from
        var rnd: Int32
        if (n & (0 &- n)) == n {
            let bitCount = 31 - n.leadingZeroBitCount
            rnd = Int32(bitPattern: nextBits32() >> UInt32(32 - bitCount))
        } else {
            var bits: Int32
            var value: Int32
            repeat {
                bits = Int32(bitPattern: nextBits32() >> 1)
                value = bits % n
            } while (bits &- value &+ (n &- 1)) < 0
            rnd = value
        }
        return from + rnd
    }

    mutating func nextInt(_ until: Int32) -> Int32 { nextInt(0, until) }
}

/// Java `String.hashCode()`.
private func javaHashCode(_ s: String) -> Int32 {
    var h: Int32 = 0
    for unit in s.utf16 { h = 31 &* h &+ Int32(unit) }
    return h
}

final class CardStore {
    private static let key = "cards_local.state"
    private let lock = NSRecursiveLock()

    private func read() -> CardState {
        lock.lock(); defer { lock.unlock() }
        return LocalJSON.load(CardState.self, key: CardStore.key) ?? CardState()
    }

    private func write(_ state: CardState) {
        lock.lock(); defer { lock.unlock() }
        LocalJSON.save(state, key: CardStore.key)
    }

    func localCards() -> [LocalCard] { read().cards }

    func settings(cardId: String) -> CardSettings {
        read().settings.first { $0.cardId == cardId } ?? CardSettings(cardId: cardId)
    }

    func saveSettings(_ settings: CardSettings) {
        lock.lock(); defer { lock.unlock() }
        var s = read()
        s.settings = s.settings.filter { $0.cardId != settings.cardId } + [settings]
        write(s)
    }

    func logEvent(cardId: String, code: String, arg: String = "") {
        lock.lock(); defer { lock.unlock() }
        var cur = settings(cardId: cardId)
        cur.events = Array(([CardEvent(at: TimeKit.nowInstant(), code: code, arg: arg)] + cur.events).prefix(30))
        saveSettings(cur)
    }

    func addLocalCard(_ card: LocalCard, settings: CardSettings) {
        lock.lock(); defer { lock.unlock() }
        var s = read()
        s.cards = s.cards.filter { $0.id != card.id } + [card]
        s.settings = s.settings.filter { $0.cardId != card.id } + [settings]
        write(s)
    }

    func updateLocalCard(_ card: LocalCard) {
        lock.lock(); defer { lock.unlock() }
        var s = read()
        s.cards = s.cards.map { $0.id == card.id ? card : $0 }
        write(s)
    }

    func removeLocalCard(id: String) {
        lock.lock(); defer { lock.unlock() }
        var s = read()
        s.cards = s.cards.filter { $0.id != id }
        s.settings = s.settings.filter { $0.cardId != id }
        s.purchases = s.purchases.filter { $0.cardId != id }
        write(s)
    }

    func purchases(cardId: String) -> [CardPurchase] {
        read().purchases.filter { $0.cardId == cardId }.sorted { $0.at > $1.at }
    }

    func addPurchase(_ p: CardPurchase) {
        lock.lock(); defer { lock.unlock() }
        var s = read()
        s.purchases = Array((s.purchases + [p]).suffix(300))
        write(s)
    }

    /// Sum of approved local purchases since `from`.
    func spent(cardId: String, from: Date) -> Int64 {
        read().purchases
            .filter { p -> Bool in
                guard p.cardId == cardId, p.approved, let at = TimeKit.parseInstant(p.at) else { return false }
                return at >= from
            }
            .reduce(Int64(0)) { $0 + $1.amountMinor }
    }

    func effectiveStatus(_ card: BankCard) -> String {
        if let local = localCards().first(where: { $0.id == card.id }) { return local.status }
        return settings(cardId: card.id).statusOverride ?? card.status
    }

    /// Server cards (with local status overrides) followed by cards created on this device.
    func merged(api: [BankCard], holderFallback: String = "") -> [BankCard] {
        let localAsBank: [BankCard] = localCards().map { lc -> BankCard in
            var b = BankCard()
            b.id = lc.id
            b.accountId = lc.accountId
            b.maskedPan = "**** **** **** " + String(lc.pan.suffix(4))
            b.holderName = lc.holderName.isBlank ? holderFallback : lc.holderName
            b.expiry = lc.expiry
            b.type = lc.type
            b.status = lc.status
            return b
        }
        let remote: [BankCard] = api.map { card -> BankCard in
            var b = card
            b.status = effectiveStatus(card)
            return b
        }
        return remote + localAsBank
    }

    func isLocal(cardId: String) -> Bool { localCards().contains { $0.id == cardId } }

    func brand(of card: BankCard) -> String {
        if let lc = localCards().first(where: { $0.id == card.id }) { return lc.brand }
        return card.type.caseInsensitiveCompare("credit") == .orderedSame ? "mastercard" : "visa"
    }

    /// Full card number + CVV. Real values for local cards, stable synthetic ones for server cards.
    func details(_ card: BankCard) -> (pan: String, cvv: String) {
        if let lc = localCards().first(where: { $0.id == card.id }) { return (pan: lc.pan, cvv: lc.cvv) }
        var rnd = KotlinRandom(seed: Int64(javaHashCode(card.id)))
        let digits = card.maskedPan.filter { $0.isNumber }
        let last4 = String(String(digits.suffix(4)).paddingLeft(to: 4, with: "0"))
        var first = brand(of: card) == "visa" ? "4" : "5"
        for _ in 1...11 { first += String(rnd.nextInt(10)) }
        let cvv = String(rnd.nextInt(100, 1000))
        return (pan: first + last4, cvv: cvv)
    }

    func hashPin(_ pin: String, cardId: String) -> String {
        SHA256.hash(data: Data("\(cardId):\(pin)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: generators

    static func luhnCheckDigit(_ body: String) -> Int {
        var sum = 0
        for (i, ch) in body.reversed().enumerated() {
            var d = ch.wholeNumberValue ?? 0
            if i % 2 == 0 {
                d *= 2
                if d > 9 { d -= 9 }
            }
            sum += d
        }
        return (10 - sum % 10) % 10
    }

    static func generatePan(brand: String) -> String {
        let prefix: String = brand == "visa" ? "4" : "5" + String(Int.random(in: 1..<6))
        var body = prefix
        for _ in 0..<(15 - prefix.count) { body += String(Int.random(in: 0..<10)) }
        return body + String(luhnCheckDigit(body))
    }

    static func generateCvv() -> String { String(Int.random(in: 100..<1000)) }

    static func newExpiry() -> String {
        let d = TimeKit.calendar.date(byAdding: .year, value: 4, to: Date()) ?? Date()
        let parts = TimeKit.calendar.dateComponents([.year, .month], from: d)
        return String(format: "%02d/%02d", parts.month ?? 1, (parts.year ?? 2000) % 100)
    }

    static func formatPan(_ pan: String) -> String {
        var groups: [String] = []
        var current = ""
        for ch in pan {
            current.append(ch)
            if current.count == 4 { groups.append(current); current = "" }
        }
        if !current.isEmpty { groups.append(current) }
        return groups.joined(separator: " ")
    }
}

private extension String {
    func paddingLeft(to length: Int, with pad: Character) -> String {
        count >= length ? self : String(repeating: pad, count: length - count) + self
    }
}
