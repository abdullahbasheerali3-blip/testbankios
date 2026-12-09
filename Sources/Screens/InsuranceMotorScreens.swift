import SwiftUI
import UIKit

// Motor insurance: vehicle -> plan -> add-ons -> quote -> policy.
// Port of Android ui/InsuranceMotorScreens.kt. Engine / store access goes through `MotorAdapter`
// so the Kotlin-named data layer is touched in one place only.

private let motorRelations: [(String, String)] = [
    ("spouse", "Spouse"), ("parent", "Parent"), ("child", "Child"), ("sibling", "Sibling"), ("other", "Other")
]

private func motorRelationLabel(_ key: String) -> String {
    for r in motorRelations where r.0 == key { return r.1 }
    return "Select…"
}

private func motorMatches(_ text: String, _ pattern: String) -> Bool {
    return text.range(of: pattern, options: .regularExpression) != nil
}

private func motorYears(_ n: Int) -> String { return n > 1 ? "\(n) years" : "\(n) year" }

// MARK: - Adapter over the data layer (single place to reconcile names)

private enum MotorAdapter {
    static func planList() -> [(code: String, label: String, desc: String)] {
        var out: [(code: String, label: String, desc: String)] = []
        for e in MotorEngine.PLANS.entries { out.append((code: e.key, label: e.value.label, desc: e.value.desc)) }
        return out
    }

    static func hasPlan(_ code: String) -> Bool { return MotorEngine.PLANS.containsKey(code) }

    static func vehicleTypeOptions() -> [(String, String)] {
        var out: [(String, String)] = []
        for e in MotorEngine.VEHICLE_TYPES.entries { out.append((e.key, e.value.label)) }
        return out
    }

    static func vehicleTypeLabel(_ key: String) -> String {
        return MotorEngine.VEHICLE_TYPES[key]?.label ?? "Select…"
    }

    static func makes(_ type: String) -> [String] {
        return MotorEngine.VEHICLE_TYPES[type]?.makes.keys ?? []
    }

    /// (model, "Model · 1197 cc")
    static func models(_ type: String, _ make: String) -> [(String, String)] {
        var out: [(String, String)] = []
        guard let vt = MotorEngine.VEHICLE_TYPES[type], let models = vt.makes[make] else { return out }
        for e in models.entries { out.append((e.key, "\(e.key) · \(e.value.first) cc")) }
        return out
    }

    static func fuelOptions() -> [(String, String)] {
        var out: [(String, String)] = []
        for e in MotorEngine.FUELS.entries { out.append((e.key, e.value)) }
        return out
    }

    static func fuelLabel(_ key: String) -> String { return MotorEngine.FUELS[key] ?? "Select…" }

    static func regionOptions() -> [(String, String)] {
        var out: [(String, String)] = []
        for e in MotorEngine.REGIONS.entries { out.append((e.key, e.value.label)) }
        return out
    }

    static func regionLabel(_ key: String) -> String { return MotorEngine.REGIONS[key]?.label ?? "Select…" }

    static func regionAdvisory(_ key: String) -> String? { return MotorEngine.REGIONS[key]?.advisory }

    static func regionNeedsPuc(_ key: String) -> Bool { return MotorEngine.REGIONS[key]?.puc ?? false }

    static func ncbOptions() -> [(String, String)] {
        return MotorEngine.NCB_LADDER.map { (String($0), $0 == 0 ? "None" : "\($0)% NCB") }
    }

    static func deductibleOptions() -> [(String, String)] {
        var out: [(String, String)] = []
        for e in MotorEngine.VOL_DEDUCTIBLE.entries {
            out.append((String(e.key), e.key == 0 ? "None" : "₹\(e.key) (\(e.value)% off own damage)"))
        }
        return out
    }

    static func formOf(_ q: MotorQuote) -> MotorFormData {
        return MotorEngine.formOf(vehicle: q.vehicle, sel: q.sel, name: q.name, email: q.email, phone: q.phone, partnerCode: q.partnerCode)
    }
}

private func mInr(_ n: Int) -> String { return inr(n) }

// MARK: - Motor quote form

struct MotorFormScreen: View {
    @ObservedObject var store: InsuranceStore
    var ref: String?
    var onBack: () -> Void
    var onSaved: (String) -> Void

    @State private var step: Int = 0
    @State private var f: MotorFormData
    @State private var tried: Bool = false
    @State private var serverError: String?

    init(store: InsuranceStore, ref: String?, onBack: @escaping () -> Void, onSaved: @escaping (String) -> Void) {
        self.store = store
        self.ref = ref
        self.onBack = onBack
        self.onSaved = onSaved
        var initial = MotorFormData()
        if let ref = ref, let existing = store.motorQuote(ref) { initial = MotorAdapter.formOf(existing) }
        _f = State(initialValue: initial)
    }

    // MARK: derived state (recomputed per render, like Android's recomposition)

    private var vehicleResult: (errors: [String: String], vehicle: MotorVehicle?) {
        let r = MotorEngine.validateVehicle(f)
        return (errors: r.0, vehicle: r.1)
    }

    private func fittedForm(_ vehicle: MotorVehicle?) -> MotorFormData {
        var fp = f
        if let v = vehicle, MotorAdapter.hasPlan(f.plan) {
            let ncb = Int(f.ncb) ?? 0
            var kept = Set<String>()
            for a in f.addons where MotorEngine.addonIneligible(a, f.plan, v, ncb) == nil { kept.insert(a) }
            fp.addons = kept
        }
        return fp
    }

    private func contactErrors() -> [String: String] {
        var e: [String: String] = [:]
        let n = f.name.trimmingCharacters(in: .whitespaces).count
        if n < 2 || n > 100 { e["name"] = "Please enter your name." }
        if !motorMatches(f.email.trimmingCharacters(in: .whitespaces), "^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$") {
            e["email"] = "Enter a valid email."
        }
        if !motorMatches(f.phone.trimmingCharacters(in: .whitespaces), "^(\\+91[\\s-]?)?[6-9][0-9]{9}$") {
            e["phone"] = "Enter a valid 10-digit mobile number."
        }
        return e
    }

    private var idvKey: String {
        let v = vehicleResult.vehicle
        return "\(v?.make ?? "")|\(v?.model ?? "")|\(v?.regMonth ?? "")"
    }

    private func clampIdv() {
        guard let v = vehicleResult.vehicle else { return }
        let range = MotorEngine.idvRange(v)
        let rec = range.0
        let mn = range.1
        let mx = range.2
        if let cur = Int(f.idv) {
            if cur < mn || cur > mx { f.idv = String(rec) }
        } else {
            f.idv = String(rec)
        }
    }

    private let titles: [String] = ["Vehicle", "Plan", "Add-ons", "Quote"]

    var body: some View {
        let vr = vehicleResult
        let vehicle: MotorVehicle? = vr.vehicle
        let vErrors: [String: String] = vr.errors
        let fp = fittedForm(vehicle)
        var selErrors: [String: String] = [:]
        if let v = vehicle {
            let sel = MotorEngine.validateSelection(fp, v)
            selErrors = sel.0
        }
        let pv = MotorEngine.preview(fp)
        let cErrors = contactErrors()

        return SubScreen(title: ref == nil ? "Motor quote" : "Edit quote \(ref ?? "")", onBack: {
            if step > 0 { step -= 1 } else { onBack() }
        }) {
            InsPage {
                InsStepper(steps: titles, current: step)
                stepContent(step: step, vehicle: vehicle, vErrors: vErrors, selErrors: selErrors, cErrors: cErrors, pv: pv)

                if step >= 0 && step <= 2, let pricing = pv.pricing {
                    InsHero(tag: "ins_m_estimate") {
                        Text("Estimated premium").font(AppFont.labelMedium).foregroundColor(Color.white.opacity(0.75))
                        Text(mInr(pricing.total)).font(AppFont.headlineSmall).foregroundColor(.white)
                        Text("\(pricing.planLabel) · \(motorYears(pricing.tenure)) · incl. 18% GST")
                            .font(AppFont.bodySmall).foregroundColor(Color.white.opacity(0.85))
                    }
                }

                ErrorBanner(message: serverError)
                HStack(spacing: 10) {
                    if step > 0 {
                        InsSecondaryButton(text: "Back", tag: "ins_m_prev") { step -= 1 }
                    }
                    InsPrimaryButton(text: step < 3 ? "Next" : (ref == nil ? "Save quote" : "Save changes"),
                                     icon: step < 3 ? nil : "checkmark",
                                     tag: step < 3 ? "ins_m_next" : "ins_m_save") {
                        advance(vehicle: vehicle, selErrors: selErrors, cErrors: cErrors, fp: fp)
                    }
                }
            }
        }
        .onAppear { clampIdv() }
        .onChange(of: idvKey) { _ in clampIdv() }
    }

    private func advance(vehicle: MotorVehicle?, selErrors: [String: String], cErrors: [String: String], fp: MotorFormData) {
        serverError = nil
        tried = true
        switch step {
        case 0:
            if vehicle != nil { step = 1; tried = false }
        case 1:
            var rest = selErrors
            rest.removeValue(forKey: "addons")
            if rest.isEmpty { step = 2; tried = false }
        case 2:
            if selErrors.isEmpty { step = 3; tried = false }
        default:
            if cErrors.isEmpty {
                do {
                    let saved: MotorQuote
                    if let ref = ref { saved = try store.updateMotorQuote(ref, fp) } else { saved = try store.createMotorQuote(fp) }
                    onSaved(saved.reference)
                } catch let ex as InsuranceException {
                    serverError = ex.errors.values.first ?? ex.message
                } catch {
                    serverError = errMsg(error)
                }
            }
        }
    }

    @ViewBuilder
    private func stepContent(step: Int, vehicle: MotorVehicle?, vErrors: [String: String], selErrors: [String: String],
                             cErrors: [String: String], pv: MotorPreview) -> some View {
        switch step {
        case 0: vehicleStep(vehicle: vehicle, vErrors: vErrors)
        case 1: planStep(vehicle: vehicle, selErrors: selErrors)
        case 2: addonsStep(vehicle: vehicle, selErrors: selErrors, pv: pv)
        default: detailsStep(cErrors: cErrors, pv: pv)
        }
    }

    private func ve(_ errors: [String: String], _ key: String) -> String? { return tried ? errors[key] : nil }

    // Step 0
    @ViewBuilder
    private func vehicleStep(vehicle: MotorVehicle?, vErrors: [String: String]) -> some View {
        InsSectionTitle(text: "Add your vehicle")
        Selector(label: "Vehicle type", selectedLabel: MotorAdapter.vehicleTypeLabel(f.type),
                 options: MotorAdapter.vehicleTypeOptions()) { key in
            f.type = key; f.make = ""; f.model = ""; f.addons = []
        }
        Selector(label: "Make", selectedLabel: f.make.isEmpty ? "Select…" : f.make,
                 options: MotorAdapter.makes(f.type).map { ($0, $0) }) { key in
            f.make = key; f.model = ""
        }
        InsFieldError(message: ve(vErrors, "make"))
        Selector(label: "Model", selectedLabel: f.model.isEmpty ? "Select…" : f.model,
                 options: MotorAdapter.models(f.type, f.make)) { key in f.model = key }
        InsFieldError(message: ve(vErrors, "model"))
        Selector(label: "Fuel", selectedLabel: MotorAdapter.fuelLabel(f.fuel), options: MotorAdapter.fuelOptions()) { key in f.fuel = key }
        InsFieldError(message: ve(vErrors, "fuel"))
        InsField(label: "Registration number", text: $f.regNo, error: ve(vErrors, "regNo"),
                 tag: "ins_m_regno", hint: "e.g. KA01AB1234")
        InsField(label: "Registered (YYYY-MM)", text: $f.regMonth, error: ve(vErrors, "regMonth"),
                 tag: "ins_m_regmonth", hint: "e.g. 2022-06 · up to 15 years old")
        Selector(label: "Registered in", selectedLabel: MotorAdapter.regionLabel(f.region), options: MotorAdapter.regionOptions()) { key in f.region = key }
        InsFieldError(message: ve(vErrors, "region"))
        if let v = vehicle {
            let r = MotorEngine.idvRange(v)
            InsBanner(text: "Ex-showroom \(mInr(v.exShowroom)) · \(MotorEngine.depreciation(v.ageYears))% depreciation → recommended IDV \(mInr(r.0)) (range \(mInr(r.1)) – \(mInr(r.2)))",
                      color: InsColors.blue, icon: "info.circle.fill")
        }
    }

    // Step 1
    @ViewBuilder
    private func planStep(vehicle: MotorVehicle?, selErrors: [String: String]) -> some View {
        let tenureBinding = Binding<Int>(
            get: { (Int(f.tenure) ?? 1) - 1 },
            set: { f.tenure = String($0 + 1) }
        )
        InsSectionTitle(text: "Choose your plan")
        ForEach(Array(MotorAdapter.planList().enumerated()), id: \.offset) { _, plan in
            InsChoiceCard(title: plan.label, subtitle: plan.desc, trailing: nil, selected: f.plan == plan.code,
                          tag: "ins_m_plan_\(plan.code)") { f.plan = plan.code }
        }
        Text("Policy tenure").font(AppFont.labelLarge).foregroundColor(InsColors.muted)
        SegmentedTabs(options: ["1 year", "2 years (3% off)", "3 years (5% off)"], selected: tenureBinding)
        if f.plan != "tp" {
            if let v = vehicle {
                let r = MotorEngine.idvRange(v)
                InsField(label: "Insured Declared Value (₹)", text: $f.idv, error: ve(selErrors, "idv"),
                         tag: "ins_m_idv", keyboard: .numberPad,
                         hint: "Recommended \(mInr(r.0)) · allowed \(mInr(r.1)) – \(mInr(r.2))")
            }
            Selector(label: "No-claims bonus", selectedLabel: "\(f.ncb)%", options: MotorAdapter.ncbOptions()) { key in f.ncb = key }
            InsFieldError(message: ve(selErrors, "ncb"))
            Selector(label: "Voluntary deductible", selectedLabel: f.volDeductible == "0" ? "None" : "₹\(f.volDeductible)",
                     options: MotorAdapter.deductibleOptions()) { key in f.volDeductible = key }
            MotorToggleRow(title: "Anti-theft device fitted", subtitle: "Small discount on own damage",
                           checked: f.antiTheft, tag: "ins_m_antitheft") { f.antiTheft = $0 }
        }
        if f.plan != "od" {
            MotorToggleRow(title: "Opt out of owner-driver personal accident", subtitle: "Only if you already hold another PA policy",
                           checked: f.ownerPaOptOut, tag: "ins_m_optout") { f.ownerPaOptOut = $0 }
            MotorToggleRow(title: "Legal liability to paid driver / cleaner", subtitle: "+₹50 per year",
                           checked: f.llPaidDriver, tag: "ins_m_ll") { f.llPaidDriver = $0 }
        }
        InsFieldError(message: tried ? (selErrors["plan"] ?? selErrors["tenure"]) : nil)
    }

    // Step 2
    @ViewBuilder
    private func addonsStep(vehicle: MotorVehicle?, selErrors: [String: String], pv: MotorPreview) -> some View {
        InsSectionTitle(text: "Add-ons")
        if let v = vehicle, let advisory = MotorAdapter.regionAdvisory(v.region) {
            InsBanner(text: advisory, color: InsColors.amber, icon: "info.circle.fill")
        }
        let list: [MotorAddonInfo] = pv.pricing?.addons ?? []
        ForEach(Array(list.enumerated()), id: \.offset) { _, a in
            addonRow(a)
        }
        InsFieldError(message: tried ? selErrors["addons"] : nil)
    }

    private func addonRow(_ a: MotorAddonInfo) -> some View {
        let checked = f.addons.contains(a.code) && a.eligible
        return Button {
            guard a.eligible else { return }
            if checked { f.addons.remove(a.code) } else { f.addons.insert(a.code) }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22))
                    .foregroundColor(!a.eligible ? InsColors.line : (checked ? InsColors.accent : InsColors.muted))
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.label).font(AppFont.titleSmall).foregroundColor(a.eligible ? InsColors.ink : InsColors.muted)
                    Text(a.eligible ? a.desc : (a.reason ?? "")).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(a.eligible ? "+" + mInr(a.cost) : "–").font(AppFont.labelLarge).foregroundColor(InsColors.deep)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!a.eligible)
        .accessibilityIdentifier("ins_m_addon_\(a.code)")
    }

    // Step 3
    @ViewBuilder
    private func detailsStep(cErrors: [String: String], pv: MotorPreview) -> some View {
        InsSectionTitle(text: "Your details")
        InsField(label: "Full name", text: $f.name, error: ve(cErrors, "name"), tag: "ins_m_name")
        InsField(label: "Email", text: $f.email, error: ve(cErrors, "email"), tag: "ins_m_email", keyboard: .emailAddress)
        InsField(label: "Mobile number", text: $f.phone, error: ve(cErrors, "phone"), tag: "ins_m_phone",
                 keyboard: .phonePad, hint: "10-digit Indian mobile")
        InsField(label: "Partner code (optional)", text: $f.partnerCode, error: nil, tag: "ins_m_partner",
                 hint: partnerHint())
        if let pricing = pv.pricing { MotorSummary(p: pricing) }
    }

    private func partnerHint() -> String {
        if let p = store.partner(f.partnerCode), p.status == "active" { return "Arranged by \(p.name)" }
        return "Quoting through an agent or broker? e.g. PSP001"
    }
}

// MARK: - Shared small views

private struct MotorToggleRow: View {
    var title: String
    var subtitle: String
    var checked: Bool
    var tag: String
    var onChange: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(AppFont.bodyLarge).foregroundColor(InsColors.ink)
                Text(subtitle).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: Binding<Bool>(get: { checked }, set: { onChange($0) }))
                .labelsHidden()
                .tint(InsColors.accent)
                .accessibilityIdentifier(tag)
        }
    }
}

private struct MotorDivider: View {
    var body: some View { Rectangle().fill(InsColors.line).frame(height: 1) }
}

private struct MotorSummary: View {
    var p: MotorPricing

    var body: some View {
        InsCard {
            Text("Premium summary").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
            ForEach(Array(p.covers.enumerated()), id: \.offset) { _, c in
                InsRow(label: c.label, value: mInr(c.amount))
            }
            ForEach(Array(p.discounts.enumerated()), id: \.offset) { _, d in
                InsRow(label: d.label, value: "−" + mInr(-d.amount), color: InsColors.green)
            }
            ForEach(Array(p.selectedAddons.enumerated()), id: \.offset) { _, a in
                InsRow(label: "Add-on: \(a.label)", value: mInr(a.amount))
            }
            MotorDivider()
            InsRow(label: "Premium before tax", value: mInr(p.subtotal))
            InsRow(label: "GST (18%)", value: mInr(p.gst))
            InsRow(label: "Total payable", value: mInr(p.total), bold: true)
            if p.tenure > 1 { InsRow(label: "Approx. per year", value: mInr(p.perYear)) }
        }
    }
}

// MARK: - Motor quote

struct MotorQuoteScreen: View {
    @ObservedObject var store: InsuranceStore
    var ref: String
    var onBack: () -> Void
    var onEdit: () -> Void
    var onBuy: () -> Void
    var onOpenPolicy: (String) -> Void

    @State private var error: String?
    @State private var confirmDelete = false
    
    var body: some View {
        if let q = store.motorQuote(ref) {
            content(q)
        } else {
            Color.clear.onAppear { onBack() }
        }
    }

    private func content(_ q: MotorQuote) -> some View {
        let pr = q.pricing
        let partnerName: String? = store.partner(q.partnerCode ?? "")?.name
        return SubScreen(title: "Quote \(q.reference)", onBack: onBack) {
            InsPage {
                InsHero {
                    HStack {
                        Text(pr.vehicleLabel).font(AppFont.labelMedium).foregroundColor(Color.white.opacity(0.8))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: q.status)
                    }
                    Text(mInr(pr.total)).font(AppFont.headlineLarge).foregroundColor(.white)
                    Text("\(pr.planLabel) · \(motorYears(pr.tenure))" + (pr.tenure > 1 ? " · ≈ \(mInr(pr.perYear))/yr" : ""))
                        .font(AppFont.bodyMedium).foregroundColor(Color.white.opacity(0.85))
                }
                if let adv = pr.advisory { InsBanner(text: adv, color: InsColors.amber, icon: "info.circle.fill") }
                InsCard {
                    InsRow(label: "Prepared for", value: q.name)
                    InsRow(label: "Email", value: q.email)
                    InsRow(label: "Mobile", value: q.phone)
                    if let pn = partnerName { InsRow(label: "Arranged by", value: pn) }
                    InsRow(label: q.status == "expired" ? "Expired on" : "Valid until", value: fmtDate(q.validUntil))
                    InsRow(label: "Registration", value: q.vehicle.regNo)
                    InsRow(label: "Registered", value: "\(q.vehicle.regMonth) · \(pr.regionLabel)")
                    if q.sel.plan != "tp" {
                        InsRow(label: "IDV", value: mInr(q.sel.idv))
                        InsRow(label: "Compulsory deductible", value: mInr(pr.compulsoryDeductible))
                        if q.sel.ncb > 0 { InsRow(label: "No-claims bonus", value: "\(q.sel.ncb)%") }
                    }
                }

                ErrorBanner(message: error)
                if q.status == "quoted" {
                    InsPrimaryButton(text: "Buy now", icon: "creditcard.fill", tag: "ins_mq_buy", action: onBuy)
                    InsSecondaryButton(text: "Edit quote", icon: "pencil", tag: "ins_mq_edit", action: onEdit)
                } else if q.status == "purchased", let number = q.policyNumber {
                    InsPrimaryButton(text: "View policy \(number)", icon: "checkmark.shield.fill", tag: "ins_mq_view_policy") { onOpenPolicy(number) }
                }
                InsSecondaryButton(text: "Download quote (PDF)", icon: "doc.richtext", tag: "ins_mq_pdf") {
                    error = nil
                    insSharePdf(InsuranceDocs.motorQuote(q, partnerName))
                }

                InsCard {
                    Text("What’s covered").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                    ForEach(Array(pr.covers.enumerated()), id: \.offset) { _, c in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(c.label + (c.mandated ? " · mandated" : "")).font(AppFont.titleSmall)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(mInr(c.amount)).font(AppFont.bodyMedium)
                            }
                            ForEach(Array(c.includes.enumerated()), id: \.offset) { _, inc in
                                Text("•  \(inc)").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                            }
                        }
                    }
                    if !pr.selectedAddons.isEmpty {
                        MotorDivider()
                        ForEach(Array(pr.selectedAddons.enumerated()), id: \.offset) { _, a in
                            InsRow(label: "Add-on: \(a.label)", value: mInr(a.amount))
                        }
                    }
                    if !pr.discounts.isEmpty {
                        MotorDivider()
                        ForEach(Array(pr.discounts.enumerated()), id: \.offset) { _, d in
                            InsRow(label: d.label, value: "−" + mInr(-d.amount), color: InsColors.green)
                        }
                    }
                    MotorDivider()
                    InsRow(label: "Premium before tax", value: mInr(pr.subtotal))
                    InsRow(label: "GST (18%)", value: mInr(pr.gst))
                    InsRow(label: "Total payable", value: mInr(pr.total), bold: true)
                }
                if pr.schedule.count > 1 {
                    InsCard {
                        Text("Year-by-year").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                        ForEach(Array(pr.schedule.enumerated()), id: \.offset) { _, y in
                            InsRow(label: "Year \(y.year) · IDV \(mInr(y.idv))", value: mInr(y.od + y.tp + y.addons))
                        }
                        Text("IDV reduces by 10% in each year of a multi-year policy.").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                    }
                }
                InsCard {
                    Text("Mandatory requirements").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                    ForEach(Array(pr.mandated.enumerated()), id: \.offset) { _, m in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.label).font(AppFont.titleSmall)
                            Text(m.reason).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                        }
                    }
                }
                if q.status != "purchased" {
                    InsDangerButton(text: "Delete quote", tag: "ins_mq_delete") { confirmDelete = true }
                }
            }
        }
        .insConfirm(isPresented: $confirmDelete, title: "Delete quote?",
                    text: "Quote \(q.reference) will be removed from this device.", confirmLabel: "Delete") {
            confirmDelete = false
            do { try store.deleteMotorQuote(ref); onBack() } catch { self.error = errMsg(error) }
        }
    }
}

// MARK: - Purchase

struct MotorBuyScreen: View {
    @ObservedObject var store: InsuranceStore
    var ref: String
    var onBack: () -> Void
    var onBought: (String) -> Void

    @State private var f = MotorPurchaseForm()
    @State private var errors: [String: String] = [:]
    @State private var serverError: String?

    var body: some View {
        if let q = store.motorQuote(ref) {
            content(q)
        } else {
            Color.clear.onAppear { onBack() }
        }
    }

    private func content(_ q: MotorQuote) -> some View {
        let pucNeeded = MotorAdapter.regionNeedsPuc(q.vehicle.region)
        return SubScreen(title: "Buy policy", onBack: onBack) {
            InsPage {
                InsHero {
                    Text("\(q.pricing.vehicleLabel) · \(q.vehicle.regNo)").font(AppFont.labelMedium).foregroundColor(Color.white.opacity(0.8))
                    Text(mInr(q.pricing.total)).font(AppFont.headlineMedium).foregroundColor(.white)
                    Text("\(q.pricing.planLabel) · \(motorYears(q.pricing.tenure)) · single payment")
                        .font(AppFont.bodySmall).foregroundColor(Color.white.opacity(0.85))
                }
                InsSectionTitle(text: "Policy start & address")
                InsField(label: "Policy start date", text: $f.startDate, error: errors["startDate"],
                         tag: "ins_b_start", hint: "YYYY-MM-DD, within the next 60 days")
                InsField(label: "Address", text: $f.addressLine1, error: errors["addressLine1"], tag: "ins_b_address")
                InsField(label: "City", text: $f.city, error: errors["city"], tag: "ins_b_city")
                InsField(label: "Pincode", text: $f.pincode, error: errors["pincode"], tag: "ins_b_pincode", keyboard: .numberPad)
                InsSectionTitle(text: "Vehicle details")
                InsField(label: "Engine number", text: $f.engineNo, error: errors["engineNo"],
                         tag: "ins_b_engine", hint: "5–25 letters/digits")
                InsField(label: "Chassis number", text: $f.chassisNo, error: errors["chassisNo"],
                         tag: "ins_b_chassis", hint: "5–25 letters/digits")
                if q.sel.ncb > 0 {
                    InsField(label: "Previous insurer", text: $f.prevInsurer, error: errors["prevInsurer"],
                             tag: "ins_b_prev", hint: "Needed for your no-claims bonus")
                }
                if q.sel.plan == "od" {
                    InsField(label: "Existing third-party policy no.", text: $f.tpPolicyNo, error: errors["tpPolicyNo"], tag: "ins_b_tp")
                    InsField(label: "Third-party policy valid until", text: $f.tpExpiry, error: errors["tpExpiry"],
                             tag: "ins_b_tpexp", hint: "YYYY-MM-DD")
                }
                if !q.sel.ownerPaOptOut {
                    InsSectionTitle(text: "Nominee (owner-driver personal accident)")
                    InsField(label: "Nominee name", text: $f.nomineeName, error: errors["nomineeName"], tag: "ins_b_nominee")
                    Selector(label: "Relationship", selectedLabel: motorRelationLabel(f.nomineeRelation), options: motorRelations,
                             locator: "ins_b_relation") { key in f.nomineeRelation = key }
                    InsFieldError(message: errors["nomineeRelation"])
                } else {
                    CheckRow(checked: f.existingPaDeclared, onChange: { f.existingPaDeclared = $0 },
                             text: "I confirm I hold another personal accident policy.", locator: "ins_b_existing_pa")
                    InsFieldError(message: errors["existingPaDeclared"])
                }
                InsSectionTitle(text: "Declarations")
                if pucNeeded {
                    CheckRow(checked: f.pucDeclared, onChange: { f.pucDeclared = $0 },
                             text: "My vehicle has a valid Pollution Under Control (PUC) certificate.", locator: "ins_b_puc")
                    InsFieldError(message: errors["pucDeclared"])
                }
                CheckRow(checked: f.declaration, onChange: { f.declaration = $0 },
                         text: "I confirm the information above is true and complete.", locator: "ins_b_declaration")
                InsFieldError(message: errors["declaration"])

                InsSectionTitle(text: "Payment")
                InsField(label: "Name on card", text: $f.cardName, error: errors["cardName"], tag: "ins_b_cardname")
                InsField(label: "Card number", text: $f.cardNumber, error: errors["cardNumber"],
                         tag: "ins_b_cardnumber", keyboard: .numberPad, hint: "Test: 4242 4242 4242 4242")
                InsField(label: "Expiry (MM/YY)", text: $f.expiry, error: errors["expiry"], tag: "ins_b_expiry")
                InsField(label: "CVC", text: $f.cvc, error: errors["cvc"], tag: "ins_b_cvc", keyboard: .numberPad)
                ErrorBanner(message: serverError, title: "Couldn’t complete purchase")
                InsPrimaryButton(text: "Pay \(mInr(q.pricing.total))", icon: "creditcard.fill", tag: "ins_b_submit") {
                    serverError = nil
                    errors = [:]
                    do {
                        let policy = try store.purchaseMotor(ref, f)
                        onBought(policy.policyNumber)
                    } catch let ex as InsuranceException {
                        errors = ex.errors
                        serverError = ex.errors.isEmpty ? ex.message : nil
                    } catch {
                        serverError = errMsg(error)
                    }
                }
                Text("Simulated payment — nothing is charged and no card data is stored.")
                    .font(AppFont.bodySmall).foregroundColor(InsColors.muted)
            }
        }
    }
}

// MARK: - Motor policy

struct MotorPolicyScreen: View {
    @ObservedObject var store: InsuranceStore
    var number: String
    var onBack: () -> Void

    @State private var docs = false
    @State private var editing = false
    @State private var editAddr = ""
    @State private var editNominee = ""
    @State private var editRelation = ""
    @State private var editErrs: [String: String] = [:]
    @State private var confirmCancel = false
    @State private var confirmDelete = false
    @State private var error: String?
    
    var body: some View {
        if let p = store.motorPolicy(number) {
            content(p)
        } else {
            Color.clear.onAppear { onBack() }
        }
    }

    private func content(_ p: MotorPolicy) -> some View {
        let state = store.motorState(p)
        let pr = p.pricing
        return SubScreen(title: "Policy \(p.policyNumber)", onBack: onBack) {
            InsPage {
                InsHero {
                    HStack {
                        Text("\(p.vehicle.make) \(p.vehicle.model)").font(AppFont.titleLarge).foregroundColor(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: state)
                    }
                    Text("\(p.vehicle.regNo) · \(fmtDate(p.startDate)) – \(fmtDate(p.endDate))")
                        .font(AppFont.bodyMedium).foregroundColor(Color.white.opacity(0.85))
                }
                if let r = p.refund {
                    InsBanner(text: "Cancelled. Refund of \(inr(r.amount)) " + (r.freeLook ? "(free-look period, no fee)" : "(pro-rata, less \(inr(r.fee)) fee)") + ".",
                              color: InsColors.coral, icon: "exclamationmark.triangle.fill")
                }
                InsCard {
                    InsRow(label: "Policyholder", value: p.name)
                    InsRow(label: "Address", value: p.address)
                    InsRow(label: "Plan", value: "\(pr.planLabel) · \(motorYears(p.sel.tenure))")
                    if p.sel.plan != "tp" { InsRow(label: "IDV", value: mInr(p.sel.idv)) }
                    InsRow(label: "Engine no.", value: p.engineNo)
                    InsRow(label: "Chassis no.", value: p.chassisNo)
                    if let nn = p.nomineeName {
                        InsRow(label: "Nominee", value: "\(nn) (\(p.nomineeRelation ?? ""))")
                    } else {
                        InsRow(label: "Owner-driver PA", value: "Opted out")
                    }
                    if let prev = p.prevInsurer { InsRow(label: "Previous insurer", value: prev) }
                    if let tp = p.tpPolicyNo { InsRow(label: "Third-party policy", value: "\(tp) · to \(fmtDate(p.tpExpiry))") }
                    InsRow(label: "Paid", value: inr(p.amountPaid))
                    InsRow(label: "Card", value: "•••• \(p.cardLast4)")
                    if let partner = store.partner(p.partnerCode ?? "") { InsRow(label: "Arranged by", value: partner.name) }
                }
                ErrorBanner(message: error)
                InsSecondaryButton(text: "Documents (PDF)", icon: "doc.richtext", tag: "ins_mp_docs") { docs = true }
                InsSecondaryButton(text: "Edit address & nominee", icon: "pencil", tag: "ins_mp_edit") {
                    editAddr = p.address
                    editNominee = p.nomineeName ?? ""
                    editRelation = p.nomineeRelation ?? ""
                    editErrs = [:]
                    editing = true
                }

                InsCard {
                    Text("Cover included").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                    ForEach(Array(pr.covers.enumerated()), id: \.offset) { _, c in Text("•  \(c.label)").font(AppFont.bodyMedium) }
                    ForEach(Array(pr.selectedAddons.enumerated()), id: \.offset) { _, a in Text("•  \(a.label) (add-on)").font(AppFont.bodyMedium) }
                    if pr.compulsoryDeductible > 0 {
                        Text("Compulsory deductible \(mInr(pr.compulsoryDeductible)) applies to own-damage claims.")
                            .font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                    }
                }
                MotorSummary(p: pr)

                if state != "cancelled" && state != "expired" {
                    InsSecondaryButton(text: "Cancel policy", icon: "info.circle", tag: "ins_mp_cancel") { confirmCancel = true }
                }
                InsDangerButton(text: "Delete policy", tag: "ins_mp_delete") { confirmDelete = true }
            }
        }
        .insDocsDialog(isPresented: $docs) { kind in
            docs = false
            error = nil
            insSharePdf(InsuranceDocs.motorPolicy(p, state, kind))
        }
        .insDialog(isPresented: $editing, title: "Edit details") {
            InsField(label: "Address", text: $editAddr, error: editErrs["address"], tag: "ins_mp_edit_address", minLines: 2)
            if !p.sel.ownerPaOptOut {
                InsField(label: "Nominee name", text: $editNominee, error: editErrs["nomineeName"], tag: "ins_mp_edit_nominee")
                Selector(label: "Relationship", selectedLabel: motorRelationLabel(editRelation), options: motorRelations,
                         locator: "ins_mp_edit_relation") { key in editRelation = key }
                InsFieldError(message: editErrs["nomineeRelation"])
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { editing = false }
                    .font(AppFont.labelLarge)
                    .foregroundColor(InsColors.accent)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .accessibilityIdentifier("ins_mp_edit_cancel")
                Button("Save") {
                    do {
                        _ = try store.updateMotorPolicyDetails(number, editAddr, editNominee, editRelation)
                        editing = false
                    } catch let ex as InsuranceException {
                        editErrs = ex.errors
                    } catch {
                        editErrs = [:]
                    }
                }
                .font(AppFont.labelLarge)
                .foregroundColor(InsColors.accent)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .accessibilityIdentifier("ins_mp_edit_save")
            }
        }
        .insConfirm(isPresented: $confirmCancel, title: "Cancel policy?",
                    text: "Within 15 days of issue (or before the start date) you get a full refund. After that the refund is pro-rata for the unused period, less a ₹250 fee. Any partner commission is reversed.",
                    confirmLabel: "Cancel policy") {
            confirmCancel = false
            do { _ = try store.cancelMotorPolicy(number) } catch { self.error = errMsg(error) }
        }
        .insConfirm(isPresented: $confirmDelete, title: "Delete policy?",
                    text: "This removes \(p.policyNumber) from this device. The quote becomes available to buy again.",
                    confirmLabel: "Delete") {
            confirmDelete = false
            store.deleteMotorPolicy(number)
            onBack()
        }
    }
}
