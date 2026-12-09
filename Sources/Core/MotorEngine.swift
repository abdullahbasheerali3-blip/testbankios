import Foundation

// Offline motor pricing (port of Android MotorEngine.kt / web motor.js). Priced in INR.
// Rates, tariffs and rules are ILLUSTRATIVE demo values, not real filings.

// MARK: - Models

struct MotorVehicle: Codable, Equatable {
    var type: String
    var make: String
    var model: String
    var fuel: String
    var regNo: String
    var regMonth: String
    var region: String
    var cc: Int
    var exShowroom: Int
    var seats: Int
    var ageYears: Double
}

struct MotorSelection: Codable, Equatable {
    var plan: String = "comprehensive"
    var tenure: Int = 1
    var idv: Int
    var ncb: Int = 0
    var volDeductible: Int = 0
    var addons: [String] = []
    var antiTheft: Bool = false
    var ownerPaOptOut: Bool = false
    var llPaidDriver: Bool = false
}

extension MotorSelection {
    enum CodingKeys: String, CodingKey {
        case plan, tenure, idv, ncb, volDeductible, addons, antiTheft, ownerPaOptOut, llPaidDriver
    }

    /// Tolerant decoding: missing optional fields fall back to the same defaults as Kotlin.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            plan: try c.decodeIfPresent(String.self, forKey: .plan) ?? "comprehensive",
            tenure: try c.decodeIfPresent(Int.self, forKey: .tenure) ?? 1,
            idv: try c.decode(Int.self, forKey: .idv),
            ncb: try c.decodeIfPresent(Int.self, forKey: .ncb) ?? 0,
            volDeductible: try c.decodeIfPresent(Int.self, forKey: .volDeductible) ?? 0,
            addons: try c.decodeIfPresent([String].self, forKey: .addons) ?? [],
            antiTheft: try c.decodeIfPresent(Bool.self, forKey: .antiTheft) ?? false,
            ownerPaOptOut: try c.decodeIfPresent(Bool.self, forKey: .ownerPaOptOut) ?? false,
            llPaidDriver: try c.decodeIfPresent(Bool.self, forKey: .llPaidDriver) ?? false
        )
    }
}

struct MotorCoverLine: Codable, Equatable {
    var code: String
    var kind: String
    var label: String
    var amount: Int
    var mandated: Bool = false
    var includes: [String] = []
}

struct MotorDiscount: Codable, Equatable {
    var code: String
    var label: String
    var amount: Int
}

struct MotorAddonInfo: Codable, Equatable {
    var code: String
    var label: String
    var desc: String
    var eligible: Bool
    var reason: String?
    var cost: Int
    var selected: Bool
}

struct MotorSelAddon: Codable, Equatable {
    var code: String
    var label: String
    var amount: Int
}

struct MotorYear: Codable, Equatable {
    var year: Int
    var idv: Int
    var od: Int
    var tp: Int
    var addons: Int
}

struct MotorMandated: Codable, Equatable {
    var code: String
    var label: String
    var reason: String
}

struct MotorPricing: Codable, Equatable {
    var plan: String
    var planLabel: String
    var tenure: Int
    var idv: Int
    var idvMin: Int
    var idvMax: Int
    var idvRecommended: Int
    var vehicleLabel: String
    var ageYears: Double
    var regionLabel: String
    var covers: [MotorCoverLine]
    var discounts: [MotorDiscount]
    var addons: [MotorAddonInfo]
    var selectedAddons: [MotorSelAddon]
    var schedule: [MotorYear]
    var mandated: [MotorMandated]
    var advisory: String?
    var compulsoryDeductible: Int
    var odTotal: Int
    var tpTotal: Int
    var addonsTotal: Int
    var subtotal: Int
    var gst: Int
    var total: Int
    var perYear: Int
    var commissionOd: Int
    var commissionTp: Int
}

/// Raw form values for the motor flow.
struct MotorFormData: Equatable {
    var name: String = ""
    var email: String = ""
    var phone: String = ""
    var type: String = "car"
    var make: String = ""
    var model: String = ""
    var fuel: String = ""
    var regNo: String = ""
    var regMonth: String = ""
    var region: String = ""
    var plan: String = "comprehensive"
    var tenure: String = "1"
    var idv: String = ""
    var ncb: String = "0"
    var volDeductible: String = "0"
    var addons: Set<String> = []
    var antiTheft: Bool = false
    var ownerPaOptOut: Bool = false
    var llPaidDriver: Bool = false
    var partnerCode: String = ""
}

struct MotorPurchaseForm: Equatable {
    var startDate: String = TimeKit.today()
    var addressLine1: String = ""
    var city: String = ""
    var pincode: String = ""
    var engineNo: String = ""
    var chassisNo: String = ""
    var nomineeName: String = ""
    var nomineeRelation: String = ""
    var existingPaDeclared: Bool = false
    var prevInsurer: String = ""
    var tpPolicyNo: String = ""
    var tpExpiry: String = ""
    var pucDeclared: Bool = false
    var declaration: Bool = false
    var cardName: String = ""
    var cardNumber: String = ""
    var expiry: String = ""
    var cvc: String = ""
}

/// Kotlin `Triple<Int, Int, Int>` as used for IDV ranges: first = recommended, second = min, third = max.
typealias MotorIdvRange = (first: Int, second: Int, third: Int)

struct MotorPreview {
    var errors: [String: String]
    var vehicle: MotorVehicle?
    var sel: MotorSelection?
    var pricing: MotorPricing?
    var idvRange: MotorIdvRange? // recommended, min, max
}

/// model -> (cc, exShowroom)
typealias MotorModelMap = OrderedMap<String, (first: Int, second: Int)>
/// make -> models
typealias MotorMakeMap = OrderedMap<String, MotorModelMap>

// MARK: - Engine

enum MotorEngine {
    struct VType {
        var label: String
        var seats: Int
        var makes: MotorMakeMap
    }

    struct Region {
        var label: String
        var zone: Double
        var puc: Bool
        var advisory: String?
    }

    struct Plan {
        var label: String
        var desc: String
    }

    struct Ctx {
        var od: Double
        var idv: Double
        var type: String
        var seats: Int
    }

    struct Addon {
        var label: String
        var desc: String
        var plans: [String]
        var maxAge: Int? = nil
        var types: [String]? = nil
        var needsNcb: Bool = false
        var cost: (Ctx) -> Double

        init(label: String, desc: String, plans: [String], maxAge: Int? = nil, types: [String]? = nil,
             needsNcb: Bool = false, cost: @escaping (Ctx) -> Double) {
            self.label = label
            self.desc = desc
            self.plans = plans
            self.maxAge = maxAge
            self.types = types
            self.needsNcb = needsNcb
            self.cost = cost
        }
    }

    private static func models(_ items: [(String, Int, Int)]) -> MotorModelMap {
        var m = MotorModelMap()
        for it in items { m[it.0] = (first: it.1, second: it.2) }
        return m
    }

    private static func makes(_ items: [(String, MotorModelMap)]) -> MotorMakeMap {
        var m = MotorMakeMap()
        for it in items { m[it.0] = it.1 }
        return m
    }

    static let VEHICLE_TYPES: OrderedMap<String, VType> = {
        var m = OrderedMap<String, VType>()
        m["car"] = VType(label: "Private car", seats: 5, makes: makes([
            ("Maruti Suzuki", models([("Alto", 796, 450000), ("Swift", 1197, 650000)])),
            ("Hyundai", models([("Creta", 1497, 1200000)])),
            ("Tata", models([("Nexon", 1199, 1000000)])),
            ("Honda", models([("City", 1498, 1250000)])),
            ("Toyota", models([("Innova Crysta", 2393, 2000000)])),
            ("Mahindra", models([("XUV700", 1999, 1800000)])),
        ]))
        m["bike"] = VType(label: "Two-wheeler", seats: 2, makes: makes([
            ("Hero", models([("Splendor", 97, 80000)])),
            ("Honda", models([("Activa", 109, 85000)])),
            ("Bajaj", models([("Pulsar 150", 149, 125000)])),
            ("TVS", models([("Jupiter", 110, 80000)])),
            ("Royal Enfield", models([("Classic 350", 349, 200000)])),
            ("KTM", models([("Duke 390", 373, 320000)])),
        ]))
        m["commercial"] = VType(label: "Goods carrier (small commercial)", seats: 3, makes: makes([
            ("Tata", models([("Ace", 702, 550000)])),
            ("Mahindra", models([("Bolero Pickup", 2523, 950000)])),
            ("Ashok Leyland", models([("Dost", 1478, 780000)])),
        ]))
        return m
    }()

    static let FUELS: OrderedMap<String, String> = OrderedMap([
        ("petrol", "Petrol"), ("diesel", "Diesel"), ("cng", "CNG"), ("electric", "Electric"),
    ])

    private static let FUEL_OD: [String: Double] = ["petrol": 1.0, "diesel": 1.05, "cng": 1.03, "electric": 0.95]

    static let REGIONS: OrderedMap<String, Region> = OrderedMap([
        ("delhi", Region(label: "Delhi NCR", zone: 1.08, puc: true, advisory: "High traffic density – consider Zero depreciation and Roadside assistance.")),
        ("mumbai", Region(label: "Mumbai & Pune (Maharashtra)", zone: 1.08, puc: true, advisory: "Monsoon flooding is common – Engine protection is strongly recommended.")),
        ("bengaluru", Region(label: "Bengaluru (Karnataka)", zone: 1.0, puc: true, advisory: "Consider Consumables and Tyre protect for city driving.")),
        ("chennai", Region(label: "Chennai (Tamil Nadu)", zone: 1.0, puc: false, advisory: "Coastal flooding risk – Engine protection is recommended.")),
        ("kolkata", Region(label: "Kolkata (West Bengal)", zone: 0.97, puc: false, advisory: nil)),
        ("other", Region(label: "Rest of India", zone: 0.95, puc: false, advisory: nil)),
    ])

    static let NCB_LADDER: [Int] = [0, 20, 25, 35, 45, 50]

    static let VOL_DEDUCTIBLE: OrderedMap<Int, Int> = OrderedMap([(0, 0), (2500, 20), (5000, 25), (7500, 30), (15000, 35)])

    static let PLANS: OrderedMap<String, Plan> = OrderedMap([
        ("comprehensive", Plan(label: "Comprehensive", desc: "Own damage + third-party liability. Complete protection for you and your vehicle.")),
        ("od", Plan(label: "Own damage only", desc: "Covers your vehicle only. Needs a valid third-party policy.")),
        ("tp", Plan(label: "Third party only", desc: "The legal minimum: covers injury, death and property damage you cause to others.")),
    ])

    private static let GST: Double = 0.18
    private static let MULTI_YEAR_DISC: [Int: Int] = [1: 0, 2: 3, 3: 5]

    private static func odRate(_ type: String, _ cc: Int) -> Double {
        switch type {
        case "car":
            if cc <= 1000 { return 3.1 }
            if cc <= 1500 { return 3.2 }
            return 3.3
        case "bike":
            if cc <= 75 { return 1.7 }
            if cc <= 150 { return 1.8 }
            if cc <= 350 { return 1.9 }
            return 2.0
        default:
            return 2.5
        }
    }

    private static func tpRate(_ type: String, _ cc: Int) -> Int {
        switch type {
        case "car":
            if cc <= 1000 { return 2094 }
            if cc <= 1500 { return 3416 }
            return 7897
        case "bike":
            if cc <= 75 { return 538 }
            if cc <= 150 { return 714 }
            if cc <= 350 { return 1366 }
            return 2804
        default:
            return 16049
        }
    }

    private static let OWNER_PA: Int = 330
    private static let LL_PAID_DRIVER: Int = 50
    private static let CNG_KIT_TP: Int = 60

    private static func compulsoryDeductible(_ cc: Int) -> Int {
        return cc > 1500 ? 2000 : 1000
    }

    private static let bothPlans: [String] = ["comprehensive", "od"]
    private static let allPlans: [String] = ["comprehensive", "od", "tp"]

    static let ADDONS: OrderedMap<String, Addon> = {
        var m = OrderedMap<String, Addon>()
        m["zerodep"] = Addon(label: "Zero depreciation", desc: "Full cost of replaced parts – no depreciation deducted on claims.",
                             plans: ["comprehensive", "od"], maxAge: 5,
                             cost: { (c: Ctx) -> Double in c.od * (c.type == "bike" ? 0.12 : 0.15) })
        m["engine"] = Addon(label: "Engine protection", desc: "Engine, gearbox and water-ingress damage (e.g. flooding).",
                            plans: ["comprehensive", "od"], maxAge: 8, types: ["car", "commercial"],
                            cost: { (c: Ctx) -> Double in c.od * 0.07 })
        m["rti"] = Addon(label: "Return to invoice", desc: "Get the full invoice value if the vehicle is stolen or written off.",
                         plans: ["comprehensive", "od"], maxAge: 3,
                         cost: { (c: Ctx) -> Double in c.idv * 0.0015 })
        m["consumables"] = Addon(label: "Consumables cover", desc: "Nuts, bolts, oils, coolants and other consumables on a claim.",
                                 plans: ["comprehensive", "od"], maxAge: 8,
                                 cost: { (c: Ctx) -> Double in c.od * 0.03 })
        m["ncbprot"] = Addon(label: "NCB protection", desc: "Keep your no-claims bonus even after a claim.",
                             plans: ["comprehensive", "od"], needsNcb: true,
                             cost: { (c: Ctx) -> Double in c.od * 0.05 })
        m["tyre"] = Addon(label: "Tyre protect", desc: "Repair or replace tyres damaged in an accident.",
                          plans: ["comprehensive", "od"], maxAge: 5, types: ["car"],
                          cost: { (c: Ctx) -> Double in 899.0 })
        m["keylock"] = Addon(label: "Key & lock replacement", desc: "Replace lost or stolen keys and locks.",
                             plans: ["comprehensive", "od"], maxAge: 10,
                             cost: { (c: Ctx) -> Double in c.type == "bike" ? 149.0 : 249.0 })
        m["daily"] = Addon(label: "Daily allowance", desc: "₹500/day (up to 10 days) while your vehicle is in the garage after a claim.",
                           plans: ["comprehensive", "od"], types: ["car", "commercial"],
                           cost: { (c: Ctx) -> Double in 399.0 })
        m["rsa"] = Addon(label: "Roadside assistance", desc: "24×7 towing, flat tyre, battery jump-start and fuel delivery.",
                         plans: ["comprehensive", "od", "tp"],
                         cost: { (c: Ctx) -> Double in
                             if c.type == "car" { return 499.0 }
                             if c.type == "bike" { return 199.0 }
                             return 699.0
                         })
        m["pa_passenger"] = Addon(label: "Personal accident – passengers", desc: "₹1 lakh cover per seat for passengers travelling in your vehicle.",
                                  plans: ["comprehensive", "od", "tp"], types: ["car", "commercial"],
                                  cost: { (c: Ctx) -> Double in Double(c.seats - 1) * 80.0 })
        m["pillion"] = Addon(label: "Pillion rider cover", desc: "₹1 lakh personal accident cover for your pillion rider.",
                             plans: ["comprehensive", "od", "tp"], types: ["bike"],
                             cost: { (c: Ctx) -> Double in 150.0 })
        return m
    }()

    /// Kotlin `Math.round(d).toInt()`.
    private static func rnd(_ d: Double) -> Int {
        return Int(KMath.round(d))
    }

    /// Kotlin `(Math.round(n / 100.0) * 100).toInt()`.
    private static func round100(_ n: Double) -> Int {
        return Int(KMath.round(n / 100.0) * 100)
    }

    static func depreciation(_ age: Double) -> Int {
        if age <= 0.5 { return 5 }
        if age <= 1 { return 15 }
        if age <= 2 { return 20 }
        if age <= 3 { return 30 }
        if age <= 4 { return 40 }
        if age <= 5 { return 50 }
        return min(75, 50 + (Int(KMath.toLong(age.rounded(.up))) - 5) * 5)
    }

    /// Years since the first day of `regMonth` (yyyy-MM), using 365.25-day years.
    static func ageOf(_ regMonth: String) -> Double {
        guard let start = TimeKit.parseDay(regMonth + "-01") else { return 0.0 }
        let cal: Calendar = TimeKit.calendar
        let today: Date = cal.startOfDay(for: Date())
        let days: Int = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: today).day ?? 0
        return Double(days) / 365.25
    }

    static func validateVehicle(_ f: MotorFormData) -> (first: [String: String], second: MotorVehicle?) {
        var e: [String: String] = [:]
        let vt: VType? = VEHICLE_TYPES[f.type]
        let regNo: String = f.regNo.trimmed.uppercased().replacingOccurrences(of: "[\\s-]", with: "", options: .regularExpression)
        let spec: (first: Int, second: Int)? = vt?.makes[f.make]?[f.model]
        if let t = vt {
            if !t.makes.containsKey(f.make) {
                e["make"] = "Choose a make."
            } else if spec == nil {
                e["model"] = "Choose a model."
            }
        } else {
            e["type"] = "Choose a vehicle type."
        }
        if !FUELS.containsKey(f.fuel) { e["fuel"] = "Choose the fuel type." }
        if !fullMatch(regNo, "[A-Z]{2}[0-9]{2}[A-Z]{1,3}[0-9]{4}") { e["regNo"] = "Enter a valid registration number, e.g. KA01AB1234." }
        var age: Double = 0.0
        let month: String = f.regMonth.trimmed
        if !fullMatch(month, "[0-9]{4}-(0[1-9]|1[0-2])") {
            e["regMonth"] = "Use YYYY-MM, e.g. 2022-06."
        } else if month > String(TimeKit.today().prefix(7)) {
            e["regMonth"] = "Registration date can’t be in the future."
        } else {
            age = ageOf(month)
            if age > 15 { e["regMonth"] = "Vehicles older than 15 years can’t be insured online." }
        }
        if !REGIONS.containsKey(f.region) { e["region"] = "Choose where the vehicle is registered." }
        guard e.isEmpty, let t = vt, let s = spec else { return (first: e, second: nil) }
        let vehicle = MotorVehicle(
            type: f.type, make: f.make, model: f.model, fuel: f.fuel,
            regNo: regNo, regMonth: month, region: f.region,
            cc: s.first, exShowroom: s.second, seats: t.seats,
            ageYears: Double(KMath.round(age * 100)) / 100.0
        )
        return (first: e, second: vehicle)
    }

    /// recommended, min, max
    static func idvRange(_ v: MotorVehicle) -> MotorIdvRange {
        let rec: Int = round100(Double(v.exShowroom) * (1 - Double(depreciation(v.ageYears)) / 100.0))
        return (first: rec, second: round100(Double(rec) * 0.85), third: round100(Double(rec) * 1.15))
    }

    static func addonIneligible(_ code: String, _ plan: String, _ v: MotorVehicle, _ ncb: Int) -> String? {
        let a: Addon = ADDONS.getValue(code)
        if !a.plans.contains(plan) { return "not available on the \(PLANS.getValue(plan).label) plan." }
        if let types = a.types, !types.contains(v.type) {
            return "not available for a \(VEHICLE_TYPES.getValue(v.type).label.lowercased())."
        }
        if let maxAge = a.maxAge, v.ageYears > Double(maxAge) { return "only for vehicles up to \(maxAge) years old." }
        if a.needsNcb && ncb <= 0 { return "needs an existing no-claims bonus." }
        return nil
    }

    /// Selected add-ons in catalogue order (Swift `Set` has no insertion order); unknown codes follow, sorted.
    private static func orderedAddons(_ set: Set<String>) -> [String] {
        var out: [String] = []
        for k in ADDONS.keys where set.contains(k) { out.append(k) }
        for k in set.sorted() where !ADDONS.containsKey(k) { out.append(k) }
        return out
    }

    static func validateSelection(_ f: MotorFormData, _ v: MotorVehicle) -> (first: [String: String], second: MotorSelection, third: MotorIdvRange) {
        var e: [String: String] = [:]
        let plan: String = f.plan
        let tenure: Int = KMath.toIntOrNull(f.tenure) ?? -1
        let ncb: Int = KMath.toIntOrNull(f.ncb) ?? -1
        let vol: Int = KMath.toIntOrNull(f.volDeductible) ?? -1
        if !PLANS.containsKey(plan) { e["plan"] = "Choose a plan." }
        if !(tenure >= 1 && tenure <= 3) { e["tenure"] = "Choose a tenure of 1, 2 or 3 years." }
        if !NCB_LADDER.contains(ncb) {
            e["ncb"] = "Invalid no-claims bonus."
        } else if ncb > 0 && v.ageYears < 1 {
            e["ncb"] = "No-claims bonus needs a previous policy – not available for vehicles under 1 year old."
        }
        if !VOL_DEDUCTIBLE.containsKey(vol) { e["volDeductible"] = "Invalid voluntary deductible." }

        let range: MotorIdvRange = idvRange(v)
        let rec: Int = range.first
        let mn: Int = range.second
        let mx: Int = range.third
        let idv: Int = f.idv.isBlank ? rec : (KMath.toIntOrNull(f.idv.trimmed) ?? -1)
        if idv < mn || idv > mx { e["idv"] = "IDV must be between ₹\(mn) and ₹\(mx)." }

        let addons: [String] = orderedAddons(f.addons)
        let bad: String? = addons.first(where: { !ADDONS.containsKey($0) })
        if let b = bad {
            e["addons"] = "Unknown add-on: \(b)."
        } else if PLANS.containsKey(plan) {
            for a in addons {
                if let why = addonIneligible(a, plan, v, ncb) {
                    e["addons"] = "\(ADDONS.getValue(a).label): \(why)"
                    break
                }
            }
        }
        let sel = MotorSelection(plan: plan, tenure: tenure, idv: idv, ncb: ncb, volDeductible: vol, addons: addons,
                                 antiTheft: f.antiTheft, ownerPaOptOut: f.ownerPaOptOut, llPaidDriver: f.llPaidDriver)
        return (first: e, second: sel, third: range)
    }

    static func price(_ v: MotorVehicle, _ sel: MotorSelection, _ idvInfo: MotorIdvRange) -> MotorPricing {
        let reg: Region = REGIONS.getValue(v.region)
        let hasOd: Bool = sel.plan != "tp"
        let hasTp: Bool = sel.plan != "od"
        let years: Int = sel.tenure
        let ncbPct: Int = hasOd ? sel.ncb : 0
        let volPct: Int = hasOd ? VOL_DEDUCTIBLE.getValue(sel.volDeductible) : 0
        let ageAdj: Double = v.ageYears <= 5 ? 1.0 : (v.ageYears <= 10 ? 1.05 : 1.1)
        let fuelOd: Double = FUEL_OD[v.fuel] ?? 1.0
        let rate: Double = odRate(v.type, v.cc)
        var tOdBasic = 0, tVol = 0, tAnti = 0, tNcb = 0, tTp = 0, tOwnerPa = 0, tLl = 0, tCng = 0
        var addonTotals: [String: Int] = [:]
        for k in ADDONS.keys { addonTotals[k] = 0 }
        var schedule: [MotorYear] = []

        for y in 1...max(years, 1) {
            let idvY: Int = rnd(Double(sel.idv) * pow(0.9, Double(y - 1)))
            let odBasic: Int = hasOd ? rnd(Double(idvY) * rate / 100 * reg.zone * fuelOd * ageAdj) : 0
            let vol: Int = rnd(Double(odBasic * volPct) / 100.0)
            let anti: Int = (hasOd && sel.antiTheft) ? min(500, rnd(Double(odBasic) * 0.025)) : 0
            let ncb: Int = rnd(Double((odBasic - vol - anti) * ncbPct) / 100.0)
            let odNet: Int = odBasic - vol - anti - ncb
            let tpBase: Int = hasTp ? rnd(Double(tpRate(v.type, v.cc)) * (v.fuel == "electric" ? 0.85 : 1.0)) : 0
            let ownerPa: Int = (hasTp && !sel.ownerPaOptOut) ? OWNER_PA : 0
            let ll: Int = (hasTp && sel.llPaidDriver) ? LL_PAID_DRIVER : 0
            let cng: Int = (hasTp && v.fuel == "cng") ? CNG_KIT_TP : 0
            var addonsY = 0
            for a in sel.addons {
                let ctx = Ctx(od: Double(odBasic), idv: Double(idvY), type: v.type, seats: v.seats)
                let c: Int = rnd(ADDONS.getValue(a).cost(ctx))
                addonTotals[a] = (addonTotals[a] ?? 0) + c
                addonsY += c
            }
            tOdBasic += odBasic; tVol += vol; tAnti += anti; tNcb += ncb
            tTp += tpBase; tOwnerPa += ownerPa; tLl += ll; tCng += cng
            schedule.append(MotorYear(year: y, idv: idvY, od: odNet, tp: tpBase + ownerPa + ll + cng, addons: addonsY))
        }
        let odNetTotal: Int = tOdBasic - tVol - tAnti - tNcb
        let multiPct: Int = MULTI_YEAR_DISC[years] ?? 0
        let multi: Int = rnd(Double(odNetTotal * multiPct) / 100.0)
        if multi != 0 && !schedule.isEmpty {
            var left: Int = multi
            for i in 0..<schedule.count {
                let d: Int = (i == schedule.count - 1) ? left : rnd(Double(multi) / Double(schedule.count))
                schedule[i].od = schedule[i].od - d
                left -= d
            }
        }
        var addonsTotal = 0
        for (_, value) in addonTotals { addonsTotal += value }
        let odTotal: Int = odNetTotal - multi
        let tpTotal: Int = tTp + tOwnerPa + tLl + tCng
        let subtotal: Int = odTotal + addonsTotal + tpTotal
        let gst: Int = rnd(Double(subtotal) * GST)

        var covers: [MotorCoverLine] = []
        if hasOd {
            covers.append(MotorCoverLine(code: "od", kind: "od", label: "Own damage", amount: tOdBasic, mandated: false, includes: [
                "Accidental damage", "Fire & explosion", "Theft & burglary",
                "Natural calamities (flood, storm, earthquake)",
                "Man-made calamities (riot, strike, terrorism)",
                "Damage in transit by road, rail or air",
            ]))
        }
        if hasTp {
            covers.append(MotorCoverLine(code: "tp", kind: "tp", label: "Third-party liability", amount: tTp, mandated: true, includes: [
                "Death or injury to a third party (unlimited)",
                "Third-party property damage up to ₹7.5 lakh",
            ]))
            if !sel.ownerPaOptOut {
                covers.append(MotorCoverLine(code: "pa", kind: "tp", label: "Owner-driver personal accident (₹15 lakh)", amount: tOwnerPa, mandated: true,
                                             includes: ["Accidental death or permanent disability of the owner-driver"]))
            }
            if sel.llPaidDriver {
                covers.append(MotorCoverLine(code: "ll", kind: "tp", label: "Legal liability to paid driver / cleaner", amount: tLl, mandated: false,
                                             includes: ["Injury or death of your paid driver"]))
            }
            if tCng > 0 {
                covers.append(MotorCoverLine(code: "cng", kind: "tp", label: "CNG / LPG kit – third-party", amount: tCng, mandated: true,
                                             includes: ["Liability arising from the fitted CNG kit"]))
            }
        }
        var discounts: [MotorDiscount] = []
        if tVol > 0 { discounts.append(MotorDiscount(code: "vol", label: "Voluntary deductible (₹\(sel.volDeductible)) – \(volPct)% off OD", amount: -tVol)) }
        if tAnti > 0 { discounts.append(MotorDiscount(code: "antitheft", label: "Anti-theft device discount", amount: -tAnti)) }
        if tNcb > 0 { discounts.append(MotorDiscount(code: "ncb", label: "No-claims bonus (\(ncbPct)% off OD)", amount: -tNcb)) }
        if multi > 0 { discounts.append(MotorDiscount(code: "multi", label: "\(years)-year tenure discount (\(multiPct)% off OD)", amount: -multi)) }

        var addons: [MotorAddonInfo] = []
        for entry in ADDONS.entries {
            let code: String = entry.key
            let a: Addon = entry.value
            let reason: String? = addonIneligible(code, sel.plan, v, sel.ncb)
            var cost = 0
            for y in 1...max(years, 1) {
                let idvY: Int = rnd(Double(sel.idv) * pow(0.9, Double(y - 1)))
                let od: Int = hasOd ? rnd(Double(idvY) * rate / 100 * reg.zone * fuelOd * ageAdj) : 0
                let odUse: Double = od != 0 ? Double(od) : Double(rnd(Double(idvY) * rate / 100))
                cost += rnd(a.cost(Ctx(od: odUse, idv: Double(idvY), type: v.type, seats: v.seats)))
            }
            addons.append(MotorAddonInfo(code: code, label: a.label, desc: a.desc, eligible: reason == nil, reason: reason,
                                         cost: cost, selected: sel.addons.contains(code)))
        }

        var mandated: [MotorMandated] = []
        if hasTp {
            mandated.append(MotorMandated(code: "tp", label: "Third-party liability", reason: "Compulsory for every vehicle on the road (Motor Vehicles Act)."))
        } else {
            mandated.append(MotorMandated(code: "tp", label: "Valid third-party policy", reason: "Required for an own-damage-only plan – you’ll enter its details at checkout."))
        }
        if hasTp && !sel.ownerPaOptOut {
            mandated.append(MotorMandated(code: "pa", label: "Owner-driver personal accident (₹15 lakh)", reason: "Compulsory unless you already hold a personal accident policy."))
        }
        if v.fuel == "cng" && hasTp {
            mandated.append(MotorMandated(code: "cng", label: "CNG kit liability", reason: "Required for vehicles with a fitted CNG/LPG kit."))
        }
        if reg.puc {
            mandated.append(MotorMandated(code: "puc", label: "Valid Pollution Under Control (PUC) certificate", reason: "Declaration required for \(reg.label) (demo rule)."))
        }

        var selectedAddons: [MotorSelAddon] = []
        for a in addons where a.selected {
            selectedAddons.append(MotorSelAddon(code: a.code, label: a.label, amount: addonTotals[a.code] ?? 0))
        }
        let total: Int = subtotal + gst
        return MotorPricing(
            plan: sel.plan, planLabel: PLANS.getValue(sel.plan).label, tenure: years,
            idv: sel.idv, idvMin: idvInfo.second, idvMax: idvInfo.third, idvRecommended: idvInfo.first,
            vehicleLabel: "\(v.make) \(v.model) (\(FUELS.getValue(v.fuel)))", ageYears: v.ageYears, regionLabel: reg.label,
            covers: covers, discounts: discounts, addons: addons,
            selectedAddons: selectedAddons,
            schedule: schedule, mandated: mandated, advisory: reg.advisory,
            compulsoryDeductible: hasOd ? compulsoryDeductible(v.cc) : 0,
            odTotal: odTotal, tpTotal: tpTotal, addonsTotal: addonsTotal, subtotal: subtotal, gst: gst,
            total: total, perYear: rnd(Double(total) / Double(years)),
            commissionOd: odTotal + addonsTotal, commissionTp: tpTotal
        )
    }

    static func preview(_ f: MotorFormData) -> MotorPreview {
        let ve = validateVehicle(f)
        guard let vehicle = ve.second else {
            return MotorPreview(errors: ve.first, vehicle: nil, sel: nil, pricing: nil, idvRange: nil)
        }
        let s = validateSelection(f, vehicle)
        if !s.first.isEmpty {
            return MotorPreview(errors: s.first, vehicle: vehicle, sel: s.second, pricing: nil, idvRange: s.third)
        }
        return MotorPreview(errors: [:], vehicle: vehicle, sel: s.second, pricing: price(vehicle, s.second, s.third), idvRange: s.third)
    }

    /// Form values for an existing quote. (Android's `formOf(q: MotorQuote)` is provided by the store layer, which owns
    /// `MotorQuote`; it should call this with the quote's fields.)
    static func formOf(vehicle: MotorVehicle, sel: MotorSelection, name: String, email: String, phone: String, partnerCode: String?) -> MotorFormData {
        var f = MotorFormData()
        f.name = name
        f.email = email
        f.phone = phone
        f.type = vehicle.type
        f.make = vehicle.make
        f.model = vehicle.model
        f.fuel = vehicle.fuel
        f.regNo = vehicle.regNo
        f.regMonth = vehicle.regMonth
        f.region = vehicle.region
        f.plan = sel.plan
        f.tenure = String(sel.tenure)
        f.idv = String(sel.idv)
        f.ncb = String(sel.ncb)
        f.volDeductible = String(sel.volDeductible)
        f.addons = Set(sel.addons)
        f.antiTheft = sel.antiTheft
        f.ownerPaOptOut = sel.ownerPaOptOut
        f.llPaidDriver = sel.llPaidDriver
        f.partnerCode = partnerCode ?? ""
        return f
    }
}
