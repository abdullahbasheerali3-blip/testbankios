import Foundation

// Offline commission management for vendors / third-party sellers (port of Android CommissionEngine.kt / commission.js).
//  commission = basis x (base rate for partner type + product line + volume-slab bonus)
//  TDS        = gross x partner TDS %
//  override   = % of a sub-agent's gross credited to the parent
//  clawback   = negative ledger entry when a policy is cancelled (full in free-look, else pro-rata)
// Amounts are tracked per currency (business = GBP, motor = INR).
//
// Unlike Kotlin (where `fail()` throws), the mutating operations that can fail are `throws` and raise `InsuranceException`.

// MARK: - Models

struct Partner: Codable, Equatable {
    var code: String
    var name: String
    var type: String
    var email: String
    var parentCode: String? = nil
    var tdsPct: Double = 5.0
    var status: String = "active"
    var onboardedAt: String
}

struct CommComp: Codable, Equatable {
    var line: String
    var label: String
    var basis: Double
    var baseRatePct: Double
    var slabPct: Double
    var ratePct: Double
    var amount: Double
}

struct LedgerEntry: Codable, Equatable {
    var id: String
    var kind: String
    var partnerCode: String
    var sourcePartner: String? = nil
    var policyNumber: String
    var product: String
    var currency: String
    var status: String = "accrued"
    var createdAt: String
    var payoutId: String? = nil
    var basis: Double
    var gross: Double
    var tds: Double
    var net: Double
    var tdsPct: Double = 0.0
    var slabBonusPct: Int = 0
    var components: [CommComp] = []
    var clawedBack: Bool = false
    var sourceEntry: String? = nil
    var ratio: Double? = nil
}

struct Payout: Codable, Equatable {
    var id: String
    var partnerCode: String
    var partnerName: String
    var currency: String
    var entries: Int
    var gross: Double
    var tds: Double
    var net: Double
    var paidAt: String
}

struct CommissionState: Codable, Equatable {
    var partners: [Partner] = []
    var ledger: [LedgerEntry] = []
    var payouts: [Payout] = []
    var rules: [String: [String: Double]] = CommissionEngine.DEFAULT_RULES
}

extension CommissionState {
    enum CodingKeys: String, CodingKey {
        case partners, ledger, payouts, rules
    }

    /// Tolerant decoding: missing fields fall back to the same defaults as Kotlin.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            partners: try c.decodeIfPresent([Partner].self, forKey: .partners) ?? [],
            ledger: try c.decodeIfPresent([LedgerEntry].self, forKey: .ledger) ?? [],
            payouts: try c.decodeIfPresent([Payout].self, forKey: .payouts) ?? [],
            rules: try c.decodeIfPresent([String: [String: Double]].self, forKey: .rules) ?? CommissionEngine.DEFAULT_RULES
        )
    }
}

struct CommSale: Equatable {
    var line: String
    var basis: Double
}

struct CommOverride: Equatable {
    var partnerCode: String
    var partnerName: String
    var pct: Double
    var gross: Double
    var tds: Double
    var net: Double
}

struct CommCalc {
    var partner: Partner
    var currency: String
    var mtdBefore: Double
    var slabBonusPct: Int
    var components: [CommComp]
    var basis: Double
    var gross: Double
    var tdsPct: Double
    var tds: Double
    var net: Double
    var `override`: CommOverride?
}

struct CommTotals: Equatable {
    var count: Int = 0
    var basis: Double = 0.0
    var gross: Double = 0.0
    var tds: Double = 0.0
    var net: Double = 0.0
    var accrued: Double = 0.0
    var paid: Double = 0.0
}

struct PartnerFormData: Equatable {
    var name: String = ""
    var type: String = "agent"
    var email: String = ""
    var parentCode: String = ""
    var tdsPct: String = "5"
}

// MARK: - Engine

enum CommissionEngine {
    /// type -> (label, code prefix)
    static let TYPES: OrderedMap<String, (first: String, second: String)> = OrderedMap([
        ("agent", (first: "Agent", second: "AGT")),
        ("broker", (first: "Broker", second: "BRK")),
        ("posp", (first: "POSP (point-of-sale person)", second: "PSP")),
        ("aggregator", (first: "Aggregator / comparison site", second: "AGG")),
        ("bancassurance", (first: "Bancassurance", second: "BNK")),
        ("affiliate", (first: "Affiliate / referral partner", second: "AFF")),
    ])

    static let LINES: OrderedMap<String, String> = OrderedMap([
        ("business", "Business insurance"),
        ("motor_od", "Motor – own damage & add-ons"),
        ("motor_tp", "Motor – third party"),
    ])

    static let DEFAULT_RULES: [String: [String: Double]] = [
        "agent": ["business": 15.0, "motor_od": 15.0, "motor_tp": 2.5],
        "broker": ["business": 12.0, "motor_od": 12.0, "motor_tp": 2.0],
        "posp": ["business": 10.0, "motor_od": 20.0, "motor_tp": 5.0],
        "aggregator": ["business": 8.0, "motor_od": 10.0, "motor_tp": 1.5],
        "bancassurance": ["business": 10.0, "motor_od": 12.0, "motor_tp": 2.0],
        "affiliate": ["business": 5.0, "motor_od": 6.0, "motor_tp": 1.0],
    ]

    /// Extra percentage points based on month-to-date premium (before the current sale). (threshold, bonus points)
    static let SLABS: [String: [(first: Double, second: Int)]] = [
        "GBP": [(first: 0.0, second: 0), (first: 10000.0, second: 1), (first: 50000.0, second: 2)],
        "INR": [(first: 0.0, second: 0), (first: 500000.0, second: 1), (first: 2500000.0, second: 2)],
    ]

    static let OVERRIDE_PCT: Double = 10.0

    private static func round2(_ n: Double) -> Double {
        return KMath.round2(n)
    }

    private static func newId(_ prefix: String) -> String {
        let hex: [Character] = Array("0123456789ABCDEF")
        var s = ""
        for _ in 0..<6 { s.append(hex[Int.random(in: 0..<16)]) }
        return prefix + "-" + s
    }

    private static func fail(_ msg: String, _ errors: [String: String] = [:]) -> InsuranceException {
        return InsuranceException(msg, errors)
    }

    private static func month(_ iso: String) -> String {
        return String(iso.prefix(7))
    }

    private static func validEmail(_ email: String) -> Bool {
        return fullMatch(email, "[^\\s@]+@[^\\s@]+\\.[^\\s@]+")
    }

    static func partner(_ s: CommissionState, _ code: String?) -> Partner? {
        guard let raw = code else { return nil }
        let c: String = raw.trimmed.uppercased()
        if c.isEmpty { return nil }
        return s.partners.first(where: { $0.code == c })
    }

    static func typeLabel(_ type: String) -> String {
        return TYPES[type]?.first ?? type
    }

    /// For quote flows: returns the error message for an unusable partner code, or nil if fine / blank.
    static func checkSellable(_ s: CommissionState, _ code: String) -> String? {
        if code.isBlank { return nil }
        guard let p = partner(s, code) else { return "Partner code not recognised." }
        return p.status != "active" ? "This partner is not currently active." : nil
    }

    private static func slabFor(_ currency: String, _ mtd: Double) -> Int {
        let slabs: [(first: Double, second: Int)] = SLABS[currency] ?? SLABS["GBP"] ?? []
        var result = 0
        for sl in slabs where mtd >= sl.first { result = sl.second }
        return result
    }

    private static func mtdPremium(_ s: CommissionState, _ code: String, _ currency: String, _ at: String) -> Double {
        var sum: Double = 0.0
        let m: String = month(at)
        for e in s.ledger where e.partnerCode == code && e.kind != "override" && e.currency == currency && month(e.createdAt) == m {
            sum += e.basis
        }
        return sum
    }

    static func compute(_ s: CommissionState, _ partnerCode: String, _ currency: String, _ sales: [CommSale], at: String = TimeKit.nowInstant()) -> CommCalc? {
        guard let p = partner(s, partnerCode) else { return nil }
        let mtd: Double = mtdPremium(s, p.code, currency, at)
        let slab: Int = slabFor(currency, mtd)
        var comps: [CommComp] = []
        for c in sales where c.basis > 0 {
            let base: Double = s.rules[p.type]?[c.line] ?? 0.0
            let slabPct: Double = base > 0 ? Double(slab) : 0.0
            let rate: Double = base + slabPct
            comps.append(CommComp(line: c.line, label: LINES[c.line] ?? c.line, basis: round2(c.basis), baseRatePct: base,
                                  slabPct: slabPct, ratePct: rate, amount: round2(c.basis * rate / 100)))
        }
        var basisSum: Double = 0.0
        var grossSum: Double = 0.0
        for c in comps { basisSum += c.basis; grossSum += c.amount }
        let basis: Double = round2(basisSum)
        let gross: Double = round2(grossSum)
        let tds: Double = round2(gross * p.tdsPct / 100)
        var ov: CommOverride? = nil
        if let parent = partner(s, p.parentCode), parent.status == "active", gross > 0 {
            let og: Double = round2(gross * OVERRIDE_PCT / 100)
            let otds: Double = round2(og * parent.tdsPct / 100)
            ov = CommOverride(partnerCode: parent.code, partnerName: parent.name, pct: OVERRIDE_PCT, gross: og, tds: otds,
                              net: round2(og - og * parent.tdsPct / 100))
        }
        return CommCalc(partner: p, currency: currency, mtdBefore: round2(mtd), slabBonusPct: slab, components: comps,
                        basis: basis, gross: gross, tdsPct: p.tdsPct, tds: tds, net: round2(gross - tds), override: ov)
    }

    static func accrue(_ s: CommissionState, _ policyNumber: String, _ product: String, _ partnerCode: String?, _ currency: String,
                       _ sales: [CommSale], createdAt: String = TimeKit.nowInstant()) -> CommissionState {
        guard let code = partnerCode, !code.isBlank else { return s }
        guard let c = compute(s, code, currency, sales, at: createdAt) else { return s }
        var entries: [LedgerEntry] = []
        entries.append(LedgerEntry(
            id: newId("COM"), kind: "commission", partnerCode: c.partner.code, sourcePartner: nil,
            policyNumber: policyNumber, product: product, currency: currency, status: "accrued",
            createdAt: createdAt, payoutId: nil,
            basis: c.basis, gross: c.gross, tds: c.tds, net: c.net, tdsPct: c.tdsPct,
            slabBonusPct: c.slabBonusPct, components: c.components
        ))
        if let o = c.override {
            entries.append(LedgerEntry(
                id: newId("COM"), kind: "override", partnerCode: o.partnerCode, sourcePartner: c.partner.code,
                policyNumber: policyNumber, product: product, currency: currency, status: "accrued",
                createdAt: createdAt, payoutId: nil,
                basis: 0.0, gross: o.gross, tds: o.tds, net: o.net, tdsPct: partner(s, o.partnerCode)?.tdsPct ?? 0.0
            ))
        }
        var out = s
        out.ledger = s.ledger + entries
        return out
    }

    /// Reverse commission for a cancelled policy. ratio = unearned share (1 = full).
    static func clawback(_ s: CommissionState, _ policyNumber: String, _ ratio: Double) -> CommissionState {
        let r: Double = min(1.0, max(0.0, ratio))
        let targets: [LedgerEntry] = s.ledger.filter { $0.policyNumber == policyNumber && $0.kind != "clawback" && !$0.clawedBack }
        if targets.isEmpty { return s }
        let ids: Set<String> = Set(targets.map { $0.id })
        var claws: [LedgerEntry] = []
        for e in targets {
            claws.append(LedgerEntry(
                id: newId("COM"), kind: "clawback", partnerCode: e.partnerCode, sourcePartner: nil,
                policyNumber: policyNumber, product: e.product, currency: e.currency, status: "accrued",
                createdAt: TimeKit.nowInstant(), payoutId: nil,
                basis: -round2(e.basis * r), gross: -round2(e.gross * r), tds: -round2(e.tds * r), net: -round2(e.net * r),
                tdsPct: e.tdsPct, slabBonusPct: 0, components: [], clawedBack: false, sourceEntry: e.id, ratio: r
            ))
        }
        var marked: [LedgerEntry] = []
        for var e in s.ledger {
            if ids.contains(e.id) { e.clawedBack = true }
            marked.append(e)
        }
        var out = s
        out.ledger = marked + claws
        return out
    }

    static func createPartner(_ s: CommissionState, _ f: PartnerFormData) throws -> CommissionState {
        var e: [String: String] = [:]
        let name: String = f.name.trimmed
        let email: String = f.email.trimmed
        let parent: String = f.parentCode.trimmed.uppercased()
        let tds: Double = f.tdsPct.isBlank ? 5.0 : (KMath.toDoubleOrNull(f.tdsPct.trimmed) ?? Double.nan)
        if !(name.utf16.count >= 2 && name.utf16.count <= 100) { e["name"] = "Enter the partner name." }
        if !TYPES.containsKey(f.type) { e["type"] = "Choose a partner type." }
        if !validEmail(email) {
            e["email"] = "Enter a valid email."
        } else if s.partners.contains(where: { $0.email.lowercased() == email.lowercased() }) {
            e["email"] = "A partner with this email already exists."
        }
        if !parent.isEmpty {
            if let pp = s.partners.first(where: { $0.code == parent }) {
                if pp.parentCode != nil { e["parentCode"] = "Only one level of sub-agents is supported." }
            } else {
                e["parentCode"] = "Parent partner not found."
            }
        }
        if tds.isNaN || tds < 0 || tds > 30 { e["tdsPct"] = "TDS must be 0–30%." }
        if !e.isEmpty { throw fail("Please fix the highlighted fields.", e) }
        let prefix: String = TYPES.getValue(f.type).second
        var n: Int = s.partners.filter({ $0.type == f.type }).count + 1
        var code: String = ""
        repeat {
            code = prefix + String(format: "%03d", n)
            n += 1
        } while s.partners.contains(where: { $0.code == code })
        let p = Partner(code: code, name: name, type: f.type, email: email, parentCode: parent.isEmpty ? nil : parent,
                        tdsPct: tds, status: "active", onboardedAt: TimeKit.nowInstant())
        var out = s
        out.partners = s.partners + [p]
        return out
    }

    static func updatePartner(_ s: CommissionState, _ code: String, _ f: PartnerFormData) throws -> CommissionState {
        guard let old = partner(s, code) else { throw fail("Partner not found.") }
        var e: [String: String] = [:]
        let name: String = f.name.trimmed
        let email: String = f.email.trimmed
        let tds: Double = f.tdsPct.isBlank ? 5.0 : (KMath.toDoubleOrNull(f.tdsPct.trimmed) ?? Double.nan)
        if !(name.utf16.count >= 2 && name.utf16.count <= 100) { e["name"] = "Enter the partner name." }
        if !validEmail(email) {
            e["email"] = "Enter a valid email."
        } else if s.partners.contains(where: { $0.code != old.code && $0.email.lowercased() == email.lowercased() }) {
            e["email"] = "A partner with this email already exists."
        }
        if tds.isNaN || tds < 0 || tds > 30 { e["tdsPct"] = "TDS must be 0–30%." }
        if !e.isEmpty { throw fail("Please fix the highlighted fields.", e) }
        var out = s
        out.partners = s.partners.map { (x: Partner) -> Partner in
            if x.code == old.code {
                var y = x
                y.name = name
                y.email = email
                y.tdsPct = tds
                return y
            }
            return x
        }
        return out
    }

    static func setStatus(_ s: CommissionState, _ code: String, _ status: String) throws -> CommissionState {
        guard let p = partner(s, code) else { throw fail("Partner not found.") }
        if !["active", "suspended"].contains(status) { throw fail("Status must be active or suspended.") }
        var out = s
        out.partners = s.partners.map { (x: Partner) -> Partner in
            if x.code == p.code {
                var y = x
                y.status = status
                return y
            }
            return x
        }
        return out
    }

    static func deletePartner(_ s: CommissionState, _ code: String) throws -> CommissionState {
        guard let p = partner(s, code) else { return s }
        if s.ledger.contains(where: { $0.partnerCode == p.code }) {
            throw fail("\(p.name) has commission history, so it can’t be deleted. Suspend the partner instead.")
        }
        if s.partners.contains(where: { $0.parentCode == p.code }) {
            throw fail("\(p.name) has sub-agents. Remove or reassign them first.")
        }
        var out = s
        out.partners = s.partners.filter { $0.code != p.code }
        return out
    }

    static func setRule(_ s: CommissionState, _ type: String, _ line: String, _ pct: String) throws -> CommissionState {
        let n: Double? = KMath.toDoubleOrNull(pct.trimmed)
        if !TYPES.containsKey(type) || !LINES.containsKey(line) { throw fail("Unknown partner type or product line.") }
        guard let v = n, !(v < 0 || v > 40) else { throw fail("Commission rate must be between 0% and 40%.") }
        var row: [String: Double] = s.rules[type] ?? [:]
        row[line] = v
        var out = s
        out.rules[type] = row
        return out
    }

    static func resetRules(_ s: CommissionState) -> CommissionState {
        var out = s
        out.rules = DEFAULT_RULES
        return out
    }

    /// Pays out all accrued commission with a positive balance (per partner and currency). Negative balances carry forward.
    static func runPayout(_ s: CommissionState, _ code: String?) throws -> (first: CommissionState, second: [Payout]) {
        let c: String = (code ?? "").trimmed.uppercased()
        var targets: [Partner] = []
        if !c.isEmpty {
            if let p = partner(s, c) { targets = [p] }
        } else {
            targets = s.partners
        }
        if !c.isEmpty && targets.isEmpty { throw fail("Partner not found.") }
        var ledger: [LedgerEntry] = s.ledger
        var made: [Payout] = []
        for p in targets {
            for cur in ["GBP", "INR"] {
                let open: [LedgerEntry] = ledger.filter { $0.partnerCode == p.code && $0.status == "accrued" && $0.currency == cur }
                var netSum: Double = 0.0
                var grossSum: Double = 0.0
                var tdsSum: Double = 0.0
                for e in open { netSum += e.net; grossSum += e.gross; tdsSum += e.tds }
                let net: Double = round2(netSum)
                if open.isEmpty || net <= 0 { continue }
                let rec = Payout(id: newId("PAY"), partnerCode: p.code, partnerName: p.name, currency: cur, entries: open.count,
                                 gross: round2(grossSum), tds: round2(tdsSum), net: net, paidAt: TimeKit.nowInstant())
                let ids: Set<String> = Set(open.map { $0.id })
                var updated: [LedgerEntry] = []
                for var e in ledger {
                    if ids.contains(e.id) {
                        e.status = "paid"
                        e.payoutId = rec.id
                    }
                    updated.append(e)
                }
                ledger = updated
                made.append(rec)
            }
        }
        if made.isEmpty { throw fail("Nothing to pay out – no accrued commission with a positive balance.") }
        var out = s
        out.ledger = ledger
        out.payouts = s.payouts + made
        return (first: out, second: made)
    }

    static func totals(_ entries: [LedgerEntry]) -> CommTotals {
        var t = CommTotals()
        for e in entries {
            t.count += (e.kind == "clawback") ? 0 : 1
            t.basis += e.basis
            t.gross += e.gross
            t.tds += e.tds
            t.net += e.net
            t.accrued += (e.status == "paid") ? 0.0 : e.net
            t.paid += (e.status == "paid") ? e.net : 0.0
        }
        return CommTotals(count: t.count, basis: round2(t.basis), gross: round2(t.gross), tds: round2(t.tds),
                          net: round2(t.net), accrued: round2(t.accrued), paid: round2(t.paid))
    }

    /// Totals per currency (GBP, INR order), omitting currencies with no activity.
    static func byCurrency(_ entries: [LedgerEntry]) -> OrderedMap<String, CommTotals> {
        var out = OrderedMap<String, CommTotals>()
        for c in ["GBP", "INR"] {
            let t: CommTotals = totals(entries.filter { $0.currency == c })
            if t.count > 0 || t.net != 0.0 { out[c] = t }
        }
        return out
    }

    /// (month-to-date premium, slab bonus points)
    static func mtd(_ s: CommissionState, _ code: String, _ currency: String) -> (first: Double, second: Int) {
        let m: Double = mtdPremium(s, code, currency, TimeKit.nowInstant())
        return (first: round2(m), second: slabFor(currency, m))
    }

    static func seed(nowMillis: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> CommissionState {
        func ago(_ d: Int) -> String {
            let ms: Int64 = nowMillis - Int64(d) * 86_400_000
            return TimeKit.instantString(Date(timeIntervalSince1970: Double(ms) / 1000.0))
        }
        let on: String = ago(90)
        var s = CommissionState(
            partners: [
                Partner(code: "AGT001", name: "Priya Sharma Insurance Agency", type: "agent", email: "priya@agency.example", parentCode: nil, tdsPct: 5.0, status: "active", onboardedAt: on),
                Partner(code: "BRK001", name: "Secure Brokers Pvt Ltd", type: "broker", email: "desk@securebrokers.example", parentCode: nil, tdsPct: 5.0, status: "active", onboardedAt: on),
                Partner(code: "PSP001", name: "Ravi Kumar (POSP)", type: "posp", email: "ravi@posp.example", parentCode: "BRK001", tdsPct: 5.0, status: "active", onboardedAt: on),
                Partner(code: "AGG001", name: "CompareNow.com", type: "aggregator", email: "partners@comparenow.example", parentCode: nil, tdsPct: 10.0, status: "active", onboardedAt: on),
                Partner(code: "BNK001", name: "Metro Bank Bancassurance", type: "bancassurance", email: "bancassurance@metrobank.example", parentCode: nil, tdsPct: 10.0, status: "active", onboardedAt: on),
                Partner(code: "AFF001", name: "SME Tips Blog", type: "affiliate", email: "hello@smetips.example", parentCode: nil, tdsPct: 5.0, status: "active", onboardedAt: on),
            ]
        )
        struct Sale {
            var pol: String
            var product: String
            var partner: String
            var cur: String
            var comps: [CommSale]
            var days: Int
        }
        let sales: [Sale] = [
            Sale(pol: "SEED-B1", product: "business", partner: "AGT001", cur: "GBP", comps: [CommSale(line: "business", basis: 640.0)], days: 40),
            Sale(pol: "SEED-B2", product: "business", partner: "AGG001", cur: "GBP", comps: [CommSale(line: "business", basis: 1180.0)], days: 35),
            Sale(pol: "SEED-M1", product: "motor", partner: "BRK001", cur: "INR", comps: [CommSale(line: "motor_od", basis: 9800.0), CommSale(line: "motor_tp", basis: 3416.0)], days: 32),
            Sale(pol: "SEED-M2", product: "motor", partner: "PSP001", cur: "INR", comps: [CommSale(line: "motor_od", basis: 15400.0), CommSale(line: "motor_tp", basis: 2094.0)], days: 20),
            Sale(pol: "SEED-M3", product: "motor", partner: "BNK001", cur: "INR", comps: [CommSale(line: "motor_od", basis: 22100.0), CommSale(line: "motor_tp", basis: 7897.0)], days: 3),
            Sale(pol: "SEED-B3", product: "business", partner: "AGT001", cur: "GBP", comps: [CommSale(line: "business", basis: 905.0)], days: 2),
        ]
        for sale in sales {
            s = accrue(s, sale.pol, sale.product, sale.partner, sale.cur, sale.comps, createdAt: ago(sale.days))
        }
        // one partner already paid, to show payout history
        if let paid = try? runPayout(s, "AGG001") { s = paid.first }
        return s
    }
}
