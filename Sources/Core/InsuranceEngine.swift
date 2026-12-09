import Foundation

// Pure, offline pricing + validation for the Insurance area (port of Android InsuranceEngine.kt / web pricing.js).
// Nothing here touches the network or the banking stores.

// MARK: - Shared numeric / collection helpers (Kotlin / Java equivalents)

enum KMath {
    /// Java `Math.round` / Kotlin `roundToLong`: nearest integer, ties toward positive infinity. NaN -> 0, saturating.
    static func round(_ x: Double) -> Int64 {
        if x.isNaN { return 0 }
        let fl: Double = x.rounded(.down)
        let r: Double = (x - fl >= 0.5) ? fl + 1 : fl
        return toLong(r)
    }

    /// Kotlin `Double.toLong()`: truncates toward zero, NaN -> 0, saturating at Long bounds.
    static func toLong(_ d: Double) -> Int64 {
        if d.isNaN { return 0 }
        if d >= 9.2233720368547758e18 { return Int64.max }
        if d <= -9.2233720368547758e18 { return Int64.min }
        return Int64(d)
    }

    /// `(n * 100).roundToLong() / 100.0`
    static func round2(_ n: Double) -> Double {
        return Double(round(n * 100)) / 100.0
    }

    static func clamp(_ n: Double, _ lo: Double, _ hi: Double) -> Double {
        return min(hi, max(lo, n))
    }

    /// Kotlin `String.toDoubleOrNull()` (no trimming, like Kotlin).
    static func toDoubleOrNull(_ s: String) -> Double? {
        if s.isEmpty { return nil }
        return Double(s)
    }

    /// Kotlin `String.toIntOrNull()` (no trimming, like Kotlin).
    static func toIntOrNull(_ s: String) -> Int? {
        if s.isEmpty { return nil }
        return Int(s)
    }
}

/// Insertion-ordered dictionary (Kotlin `linkedMapOf`). Iterate with `entries`.
struct OrderedMap<K: Hashable, V> {
    private(set) var keys: [K] = []
    private var storage: [K: V] = [:]

    init() {}

    init(_ pairs: [(K, V)]) {
        for p in pairs { self[p.0] = p.1 }
    }

    var values: [V] { keys.compactMap { storage[$0] } }
    var count: Int { keys.count }
    var isEmpty: Bool { keys.isEmpty }
    var entries: [(key: K, value: V)] {
        var out: [(key: K, value: V)] = []
        for k in keys { if let v = storage[k] { out.append((key: k, value: v)) } }
        return out
    }

    func containsKey(_ k: K) -> Bool { storage[k] != nil }

    /// Kotlin `getValue` (traps if missing, like the Kotlin exception).
    func getValue(_ k: K) -> V { storage[k]! }

    subscript(_ k: K) -> V? {
        get { storage[k] }
        set {
            if let nv = newValue {
                if storage[k] == nil { keys.append(k) }
                storage[k] = nv
            } else if storage[k] != nil {
                storage[k] = nil
                keys.removeAll(where: { $0 == k })
            }
        }
    }
}

// MARK: - Models

struct QuoteInput: Equatable {
    var industry: String
    var turnover: Double
    var employees: Int
    var covers: [String]
    var limit: Int = 2
    var excess: Int = 250
    var region: String = "other"
    var security: String = "basic"
    var ncdYears: Int = 0
    var sumInsured: Double = 50000.0
    var promo: String = ""
    var level: String = "standard"
    var buildingValue: Double = 250000.0
    var assetValue: Double = 100000.0
    var fleetSize: Int = 1
}

extension QuoteInput: Codable {
    enum CodingKeys: String, CodingKey {
        case industry, turnover, employees, covers, limit, excess, region, security, ncdYears
        case sumInsured, promo, level, buildingValue, assetValue, fleetSize
    }

    /// Tolerant decoding: missing optional fields fall back to the same defaults as Kotlin.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            industry: try c.decode(String.self, forKey: .industry),
            turnover: try c.decode(Double.self, forKey: .turnover),
            employees: try c.decode(Int.self, forKey: .employees),
            covers: try c.decode([String].self, forKey: .covers),
            limit: try c.decodeIfPresent(Int.self, forKey: .limit) ?? 2,
            excess: try c.decodeIfPresent(Int.self, forKey: .excess) ?? 250,
            region: try c.decodeIfPresent(String.self, forKey: .region) ?? "other",
            security: try c.decodeIfPresent(String.self, forKey: .security) ?? "basic",
            ncdYears: try c.decodeIfPresent(Int.self, forKey: .ncdYears) ?? 0,
            sumInsured: try c.decodeIfPresent(Double.self, forKey: .sumInsured) ?? 50000.0,
            promo: try c.decodeIfPresent(String.self, forKey: .promo) ?? "",
            level: try c.decodeIfPresent(String.self, forKey: .level) ?? "standard",
            buildingValue: try c.decodeIfPresent(Double.self, forKey: .buildingValue) ?? 250000.0,
            assetValue: try c.decodeIfPresent(Double.self, forKey: .assetValue) ?? 100000.0,
            fleetSize: try c.decodeIfPresent(Int.self, forKey: .fleetSize) ?? 1
        )
    }
}

/// Raw (string) form values as typed by the user.
struct QuoteFormData: Equatable {
    var name: String = ""
    var email: String = ""
    var industry: String = ""
    var turnover: String = ""
    var employees: String = ""
    var region: String = "other"
    var security: String = "basic"
    var ncdYears: String = "0"
    var limit: String = "2"
    var excess: String = "250"
    var covers: Set<String> = []
    var sumInsured: String = ""
    var promo: String = ""
    var level: String = "standard"
    var buildingValue: String = ""
    var assetValue: String = ""
    var fleetSize: String = ""
    var partnerCode: String = ""
}

struct InsuranceException: UserFacingError {
    var message: String
    var errors: [String: String]

    init(_ message: String, _ errors: [String: String] = [:]) {
        self.message = message
        self.errors = errors
    }

    init(_ message: String, errors: [String: String]) {
        self.message = message
        self.errors = errors
    }
}

struct PriceLine: Equatable {
    var code: String
    var label: String
    var annual: Double
}

struct LimitOption: Equatable {
    var limit: Int
    var annual: Double
    var monthly: Double
}

struct PromoApplied: Equatable {
    var code: String
    var label: String
    var pct: Int
    var amount: Double
}

struct PriceResult {
    var lines: [PriceLine]
    var multiCoverDiscountPct: Int
    var ncdPct: Int
    var claimsLoadingPct: Int
    var promo: PromoApplied?
    var subtotal: Double
    var multiDiscount: Double
    var ncdDiscount: Double
    var loading: Double
    var promoDiscount: Double
    var net: Double
    var iptRate: Int
    var ipt: Double
    var adminFee: Double
    var annual: Double
    var monthly: Double
    var monthlyTotal: Double
    var saving: Double
    var levelLabel: String
    var limitApplies: Bool
    var options: [LimitOption]
}

struct ParsedQuote {
    var errors: [String: String]
    var input: QuoteInput
}

// MARK: - Engine

enum InsuranceEngine {
    struct Industry { var label: String; var risk: Double }
    struct Region { var label: String; var f: Double }
    struct Security { var label: String; var f: Double }
    struct Level { var label: String; var f: Double; var desc: String }

    struct CoverDef {
        var code: String
        var label: String
        var base: Double
        var liability: Bool = false
        var group: String? = nil
        var sumField: String? = nil
        var minStaff: Int = 0
        var factor: (QuoteInput) -> Double

        init(code: String, label: String, base: Double, liability: Bool = false, group: String? = nil,
             sumField: String? = nil, minStaff: Int = 0, factor: @escaping (QuoteInput) -> Double) {
            self.code = code
            self.label = label
            self.base = base
            self.liability = liability
            self.group = group
            self.sumField = sumField
            self.minStaff = minStaff
            self.factor = factor
        }

        var groupLabel: String {
            if let g = group { return g }
            return liability ? "Liability" : "Property & general"
        }
    }

    struct Promo {
        var pct: Int
        var label: String
        var expires: String? = nil
    }

    static let INDUSTRY: OrderedMap<String, Industry> = OrderedMap([
        ("consulting", Industry(label: "Consulting & professional services", risk: 1.0)),
        ("tech", Industry(label: "Technology & IT", risk: 1.15)),
        ("retail", Industry(label: "Retail & e-commerce", risk: 1.2)),
        ("hospitality", Industry(label: "Hospitality & food", risk: 1.5)),
        ("construction", Industry(label: "Construction & trades", risk: 2.0)),
        ("health", Industry(label: "Health & wellbeing", risk: 1.6)),
    ])

    static let REGION: OrderedMap<String, Region> = OrderedMap([
        ("london", Region(label: "London", f: 1.2)),
        ("southeast", Region(label: "South East & East of England", f: 1.1)),
        ("other", Region(label: "Rest of England & Wales", f: 1.0)),
        ("scotni", Region(label: "Scotland & Northern Ireland", f: 0.95)),
    ])

    static let SECURITY: OrderedMap<String, Security> = OrderedMap([
        ("basic", Security(label: "Standard locks", f: 1.0)),
        ("alarm", Security(label: "Intruder alarm", f: 0.94)),
        ("monitored", Security(label: "Monitored alarm & CCTV", f: 0.88)),
    ])

    static let NCD: [Int: Int] = [0: 0, 1: 5, 2: 10, 3: 15, 4: 20, 5: 25]

    static let LIMIT_FACTOR: OrderedMap<Int, Double> = OrderedMap([(1, 1.0), (2, 1.25), (5, 1.7)])

    static let EXCESS_FACTOR: OrderedMap<Int, Double> = OrderedMap([(100, 1.08), (250, 1.0), (500, 0.93), (1000, 0.85)])

    static let LEVEL: OrderedMap<String, Level> = OrderedMap([
        ("essential", Level(label: "Essential", f: 0.85, desc: "Core cover, standard sub-limits")),
        ("standard", Level(label: "Standard", f: 1.0, desc: "Balanced cover with legal helpline")),
        ("premium", Level(label: "Premium", f: 1.2, desc: "Higher sub-limits, 24/7 claims support, new-for-old")),
    ])

    private static let IPT_RATE: Double = 0.12
    private static let ADMIN_FEE: Double = 25.0
    private static let INSTALMENT_CHARGE: Double = 0.08

    private static func turnoverF(_ q: QuoteInput) -> Double {
        return 1 + min(q.turnover, 5_000_000.0) / 1_000_000 * 0.35
    }

    private static func staffF(_ q: QuoteInput) -> Double {
        return 1 + Double(q.employees) * 0.015
    }

    private static func sec(_ q: QuoteInput) -> Double {
        return SECURITY[q.security]?.f ?? 1.0
    }

    private static func productIndustryFactor(_ industry: String) -> Double {
        switch industry {
        case "retail": return 1.3
        case "hospitality": return 1.2
        case "construction": return 1.2
        default: return 0.8
        }
    }

    static let COVER: OrderedMap<String, CoverDef> = {
        var m = OrderedMap<String, CoverDef>()
        func add(_ d: CoverDef) { m[d.code] = d }
        add(CoverDef(code: "pl", label: "Public liability", base: 90.0, liability: true,
                     factor: { (q: QuoteInput) -> Double in InsuranceEngine.turnoverF(q) * InsuranceEngine.staffF(q) }))
        add(CoverDef(code: "pi", label: "Professional indemnity", base: 140.0, liability: true,
                     factor: { (q: QuoteInput) -> Double in InsuranceEngine.turnoverF(q) * InsuranceEngine.staffF(q) }))
        add(CoverDef(code: "cyber", label: "Cyber", base: 110.0, liability: true,
                     factor: { (q: QuoteInput) -> Double in InsuranceEngine.turnoverF(q) * InsuranceEngine.staffF(q) }))
        add(CoverDef(code: "el", label: "Employers’ liability", base: 60.0, liability: true,
                     factor: { (q: QuoteInput) -> Double in 1 + Double(q.employees) * 0.05 }))
        add(CoverDef(code: "product", label: "Product liability", base: 85.0, liability: true,
                     factor: { (q: QuoteInput) -> Double in InsuranceEngine.turnoverF(q) * InsuranceEngine.productIndustryFactor(q.industry) }))
        add(CoverDef(code: "do", label: "Directors’ & officers’", base: 160.0, liability: true,
                     factor: { (q: QuoteInput) -> Double in InsuranceEngine.turnoverF(q) * InsuranceEngine.staffF(q) * 1.1 }))
        add(CoverDef(code: "fleet", label: "Commercial vehicles / fleet", base: 420.0, group: "Vehicles",
                     factor: { (q: QuoteInput) -> Double in pow(Double(q.fleetSize), 0.9) }))
        add(CoverDef(code: "building", label: "Buildings", base: 110.0, group: "Property & assets", sumField: "buildingValue",
                     factor: { (q: QuoteInput) -> Double in KMath.clamp(0.4 + q.buildingValue / 250000, 0.4, 9.0) * InsuranceEngine.sec(q) }))
        add(CoverDef(code: "machinery", label: "Machinery & plant breakdown", base: 85.0, group: "Property & assets", sumField: "assetValue",
                     factor: { (q: QuoteInput) -> Double in KMath.clamp(0.5 + q.assetValue / 150000, 0.5, 8.0) }))
        add(CoverDef(code: "allrisk", label: "All-risks portable assets", base: 70.0, group: "Property & assets", sumField: "assetValue",
                     factor: { (q: QuoteInput) -> Double in KMath.clamp(0.6 + q.assetValue / 200000, 0.6, 6.0) }))
        add(CoverDef(code: "ghealth", label: "Group health", base: 95.0, group: "Employees", minStaff: 3,
                     factor: { (q: QuoteInput) -> Double in Double(q.employees) }))
        add(CoverDef(code: "gpa", label: "Group personal accident", base: 28.0, group: "Employees", minStaff: 1,
                     factor: { (q: QuoteInput) -> Double in Double(q.employees) }))
        add(CoverDef(code: "fidelity", label: "Employee dishonesty (fidelity)", base: 75.0, group: "Employees", minStaff: 1,
                     factor: { (q: QuoteInput) -> Double in 1 + Double(q.employees) * 0.02 }))
        add(CoverDef(code: "keyperson", label: "Key person", base: 120.0, group: "Employees",
                     factor: { (q: QuoteInput) -> Double in InsuranceEngine.turnoverF(q) }))
        add(CoverDef(code: "legal", label: "Legal expenses", base: 45.0,
                     factor: { (q: QuoteInput) -> Double in 1 + Double(q.employees) * 0.01 }))
        add(CoverDef(code: "contents", label: "Contents & equipment", base: 75.0, sumField: "sumInsured",
                     factor: { (q: QuoteInput) -> Double in KMath.clamp(0.5 + q.sumInsured / 300000, 0.5, 6.0) * InsuranceEngine.sec(q) }))
        add(CoverDef(code: "property", label: "Commercial property", base: 120.0, sumField: "sumInsured",
                     factor: { (q: QuoteInput) -> Double in KMath.clamp(0.5 + q.sumInsured / 200000, 0.5, 8.0) * InsuranceEngine.sec(q) }))
        add(CoverDef(code: "bi", label: "Business interruption", base: 95.0,
                     factor: { (q: QuoteInput) -> Double in (0.6 + min(q.turnover, 5_000_000.0) / 1_000_000 * 0.4) * InsuranceEngine.sec(q) }))
        add(CoverDef(code: "git", label: "Goods in transit", base: 55.0, sumField: "sumInsured",
                     factor: { (q: QuoteInput) -> Double in KMath.clamp(0.8 + q.sumInsured / 500000, 0.8, 3.0) }))
        return m
    }()

    static let PROMO: [String: Promo] = [
        "WELCOME10": Promo(pct: 10, label: "Welcome offer"),
        "EXPLEO15": Promo(pct: 15, label: "Expleo partner offer"),
        "SUMMER20": Promo(pct: 20, label: "Summer sale", expires: "2025-09-01"),
    ]

    static func validateContact(_ name: String, _ email: String) -> [String: String] {
        var e: [String: String] = [:]
        let n: String = name.trimmed
        let m: String = email.trimmed
        if n.isEmpty || n.utf16.count > 100 { e["name"] = "Please enter your name." }
        if !fullMatch(m, "[^\\s@]+@[^\\s@]+\\.[^\\s@]+") || m.utf16.count > 200 { e["email"] = "Enter a valid email." }
        return e
    }

    static func validateContact(name: String, email: String) -> [String: String] {
        return validateContact(name, email)
    }

    /// Order the selected covers the way the catalogue lists them (Swift `Set` has no insertion order).
    private static func orderedCovers(_ set: Set<String>) -> [String] {
        var out: [String] = []
        for k in COVER.keys where set.contains(k) { out.append(k) }
        for k in set.sorted() where !COVER.containsKey(k) { out.append(k) }
        return out
    }

    /// Validates raw form values; always returns a normalised `QuoteInput` (possibly invalid when errors exist).
    static func parse(_ f: QuoteFormData) -> ParsedQuote {
        var errors: [String: String] = [:]
        let turnover: Double = KMath.toDoubleOrNull(f.turnover.trimmed) ?? Double.nan
        let employees: Int = KMath.toIntOrNull(f.employees.trimmed) ?? -1
        let limit: Int = KMath.toIntOrNull(f.limit) ?? -1
        let excess: Int = KMath.toIntOrNull(f.excess) ?? -1
        let ncd: Int = KMath.toIntOrNull(f.ncdYears) ?? -1
        let promo: String = f.promo.trimmed.uppercased()
        let covers: [String] = orderedCovers(f.covers)

        func num(_ v: String, _ d: Double) -> Double {
            if v.isBlank { return d }
            return KMath.toDoubleOrNull(v.trimmed) ?? Double.nan
        }
        let rawSum: Double = num(f.sumInsured, 50000.0)
        let rawBuilding: Double = num(f.buildingValue, 250000.0)
        let rawAsset: Double = num(f.assetValue, 100000.0)
        let rawFleet: Int = f.fleetSize.isBlank ? 1 : (KMath.toIntOrNull(f.fleetSize.trimmed) ?? -1)
        let level: String = f.level

        if !INDUSTRY.containsKey(f.industry) { errors["industry"] = "Please choose an industry." }
        if turnover.isNaN || turnover < 1000 || turnover > 1e9 { errors["turnover"] = "Enter a turnover of at least £1,000." }
        if employees < 0 || employees > 250 { errors["employees"] = "Enter 0–250 employees." }
        if !LIMIT_FACTOR.containsKey(limit) { errors["limit"] = "Invalid cover limit." }
        if !EXCESS_FACTOR.containsKey(excess) { errors["excess"] = "Invalid excess." }
        if !REGION.containsKey(f.region) { errors["region"] = "Choose where your business is based." }
        if !SECURITY.containsKey(f.security) { errors["security"] = "Invalid security level." }
        if NCD[ncd] == nil { errors["ncdYears"] = "Choose 0–5 years." }
        if !LEVEL.containsKey(level) { errors["level"] = "Choose a cover level." }

        let anyInvalidCover: Bool = covers.contains(where: { !COVER.containsKey($0) })
        if covers.isEmpty || anyInvalidCover {
            errors["covers"] = "Select at least one valid cover type."
        } else if covers.contains("el") && employees < 1 {
            errors["covers"] = "Employers’ liability needs at least 1 employee."
        } else {
            var bad: CoverDef? = nil
            for c in covers {
                let d: CoverDef = COVER.getValue(c)
                if d.minStaff > 0 && employees < d.minStaff { bad = d; break }
            }
            if let b = bad {
                errors["covers"] = "\(b.label) needs at least \(b.minStaff) employee\(b.minStaff > 1 ? "s" : "")."
            }
        }

        func valueOk(_ raw: Double, _ lo: Double, _ hi: Double) -> Bool {
            return !raw.isNaN && raw >= lo && raw <= hi
        }
        func needs(_ field: String) -> Bool {
            return covers.contains(where: { COVER[$0]?.sumField == field })
        }
        let sumOk: Bool = valueOk(rawSum, 1000.0, 5_000_000.0)
        let buildingOk: Bool = valueOk(rawBuilding, 10000.0, 50_000_000.0)
        let assetOk: Bool = valueOk(rawAsset, 1000.0, 20_000_000.0)
        if needs("sumInsured") && !sumOk { errors["sumInsured"] = "Enter a value between £1,000 and £5,000,000." }
        if needs("buildingValue") && !buildingOk { errors["buildingValue"] = "Enter a rebuild value between £10,000 and £50,000,000." }
        if needs("assetValue") && !assetOk { errors["assetValue"] = "Enter a value between £1,000 and £20,000,000." }
        let fleetOk: Bool = rawFleet >= 1 && rawFleet <= 50
        if covers.contains("fleet") && !fleetOk { errors["fleetSize"] = "Enter 1–50 vehicles." }

        if !promo.isEmpty {
            if let p = PROMO[promo] {
                if let exp = p.expires, exp <= TimeKit.today() { errors["promo"] = "This promo code has expired." }
            } else {
                errors["promo"] = "Promo code not recognised."
            }
        }

        let input = QuoteInput(
            industry: f.industry,
            turnover: turnover.isNaN ? 0.0 : turnover,
            employees: employees,
            covers: covers,
            limit: limit,
            excess: excess,
            region: f.region,
            security: f.security,
            ncdYears: ncd,
            sumInsured: sumOk ? rawSum : 50000.0,
            promo: promo,
            level: level,
            buildingValue: buildingOk ? rawBuilding : 250000.0,
            assetValue: assetOk ? rawAsset : 100000.0,
            fleetSize: fleetOk ? rawFleet : 1
        )
        return ParsedQuote(errors: errors, input: input)
    }

    static func formOf(_ q: QuoteInput, name: String = "", email: String = "") -> QuoteFormData {
        var f = QuoteFormData()
        f.name = name
        f.email = email
        f.industry = q.industry
        f.turnover = String(KMath.toLong(q.turnover))
        f.employees = String(q.employees)
        f.region = q.region
        f.security = q.security
        f.ncdYears = String(q.ncdYears)
        f.limit = String(q.limit)
        f.excess = String(q.excess)
        f.covers = Set(q.covers)
        f.sumInsured = String(KMath.toLong(q.sumInsured))
        f.promo = q.promo
        f.level = q.level
        f.buildingValue = String(KMath.toLong(q.buildingValue))
        f.assetValue = String(KMath.toLong(q.assetValue))
        f.fleetSize = String(q.fleetSize)
        return f
    }

    private static func price(_ q: QuoteInput, _ loadingPct: Int, _ ncdVoid: Bool) -> PriceResult {
        let ncdPct: Int = ncdVoid ? 0 : (NCD[q.ncdYears] ?? 0)
        let ind: Industry = INDUSTRY.getValue(q.industry)
        let reg: Region = REGION.getValue(q.region)
        var lines: [PriceLine] = []
        for c in q.covers {
            let d: CoverDef = COVER.getValue(c)
            let limitF: Double = d.liability ? LIMIT_FACTOR.getValue(q.limit) : 1.0
            let levelF: Double = LEVEL[q.level]?.f ?? 1.0
            let mult: Double = ind.risk * reg.f * limitF * EXCESS_FACTOR.getValue(q.excess) * levelF
            lines.append(PriceLine(code: c, label: d.label, annual: KMath.round2(d.base * mult * d.factor(q))))
        }
        var subtotal: Double = 0.0
        for l in lines { subtotal += l.annual }
        let multiDisc: Double
        if q.covers.count >= 5 { multiDisc = 0.85 }
        else if q.covers.count >= 3 { multiDisc = 0.9 }
        else if q.covers.count == 2 { multiDisc = 0.95 }
        else { multiDisc = 1.0 }
        let afterMulti: Double = subtotal * multiDisc
        let ncdAmount: Double = afterMulti * Double(ncdPct) / 100
        let afterNcd: Double = afterMulti - ncdAmount
        let loadingAmount: Double = afterNcd * Double(loadingPct) / 100
        let afterLoading: Double = afterNcd + loadingAmount
        let promo: Promo? = q.promo.isEmpty ? nil : PROMO[q.promo]
        let promoAmount: Double = promo != nil ? afterLoading * Double(promo!.pct) / 100 : 0.0
        let net: Double = afterLoading - promoAmount
        let ipt: Double = net * IPT_RATE
        let total: Double = net + ipt + ADMIN_FEE
        let monthlyTotal: Double = total * (1 + INSTALMENT_CHARGE)
        var applied: PromoApplied? = nil
        if let p = promo { applied = PromoApplied(code: q.promo, label: p.label, pct: p.pct, amount: KMath.round2(promoAmount)) }
        return PriceResult(
            lines: lines,
            multiCoverDiscountPct: Int(KMath.round((1 - multiDisc) * 100)),
            ncdPct: ncdPct,
            claimsLoadingPct: loadingPct,
            promo: applied,
            subtotal: KMath.round2(subtotal),
            multiDiscount: KMath.round2(subtotal - afterMulti),
            ncdDiscount: KMath.round2(ncdAmount),
            loading: KMath.round2(loadingAmount),
            promoDiscount: KMath.round2(promoAmount),
            net: KMath.round2(net),
            iptRate: Int(IPT_RATE * 100),
            ipt: KMath.round2(ipt),
            adminFee: ADMIN_FEE,
            annual: KMath.round2(total),
            monthly: KMath.round2(monthlyTotal / 12),
            monthlyTotal: KMath.round2(monthlyTotal),
            saving: KMath.round2(monthlyTotal - total),
            levelLabel: LEVEL[q.level]?.label ?? "Standard",
            limitApplies: false,
            options: []
        )
    }

    /// Full price breakdown plus the same quote at each cover limit. Input must already be valid.
    static func calculate(_ q: QuoteInput, loadingPct: Int = 0, ncdVoid: Bool = false) -> PriceResult {
        var base: PriceResult = price(q, loadingPct, ncdVoid)
        base.limitApplies = q.covers.contains(where: { COVER[$0]?.liability == true })
        var opts: [LimitOption] = []
        for l in LIMIT_FACTOR.keys {
            var q2: QuoteInput = q
            q2.limit = l
            let r: PriceResult = price(q2, loadingPct, ncdVoid)
            opts.append(LimitOption(limit: l, annual: r.annual, monthly: r.monthly))
        }
        base.options = opts
        return base
    }

    static func coverLabel(_ code: String) -> String {
        return COVER[code]?.label ?? code
    }
}
