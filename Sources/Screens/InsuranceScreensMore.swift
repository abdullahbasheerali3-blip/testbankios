import SwiftUI

// Claims, More tab, FAQ and Demo tools. Port of the matching composables in Android InsuranceScreens.kt.

// MARK: - Claims list

struct InsClaimsTab: View {
    @ObservedObject var store: InsuranceStore
    var onNew: () -> Void
    var onOpen: (String) -> Void

    var body: some View {
        let _ = store.version
        let claims: [InsClaim] = store.claims()
        InsPage {
            ScreenHeader(title: "Claims", subtitle: "Report an incident and track it through to settlement.")
            InsPrimaryButton(text: "Make a claim", icon: "plus", tag: "ins_new_claim", action: onNew)
            if claims.isEmpty {
                EmptyState(systemName: "exclamationmark.triangle.fill", title: "No claims", message: "If something goes wrong, report it here.")
            }
            ForEach(claims, id: \.reference) { c in
                InsCard(accent: InsColors.coral, tag: "ins_claim_\(c.reference)", onClick: { onOpen(c.reference) }) {
                    HStack {
                        Text(c.reference).font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: c.status)
                    }
                    Text("\(InsuranceEngine.coverLabel(c.type)) · \(c.policyNumber)").font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                    Text("Incident \(fmtDate(c.incidentDate)) · est. \(gbp(c.estimate))").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }
            }
        }
    }
}

/// Kotlin `Double.toString().removeSuffix(".0")`.
func insPlainNumber(_ n: Double) -> String {
    if n == n.rounded() && abs(n) < 1e15 { return String(Int64(n)) }
    return String(n)
}

// MARK: - Claim form

struct InsClaimFormScreen: View {
    @ObservedObject var store: InsuranceStore
    var policyArg: String?
    var ref: String?
    var onBack: () -> Void
    var onSaved: (String) -> Void

    @State private var policyNumber: String?
    @State private var f: ClaimFormData
    @State private var errors: [String: String] = [:]
    @State private var serverError: String? = nil

    init(store: InsuranceStore, policyArg: String?, ref: String?, onBack: @escaping () -> Void, onSaved: @escaping (String) -> Void) {
        self.store = store
        self.policyArg = policyArg
        self.ref = ref
        self.onBack = onBack
        self.onSaved = onSaved
        let existing: InsClaim? = ref.flatMap { store.claim($0) }
        let eligible: [InsPolicy] = store.policies().filter { !$0.cancelled }
        _policyNumber = State(initialValue: existing?.policyNumber ?? policyArg ?? eligible.first?.policyNumber)
        var initial = ClaimFormData()
        if let c = existing {
            initial = ClaimFormData(type: c.type, incidentDate: c.incidentDate, description: c.description,
                                    estimate: insPlainNumber(c.estimate), phone: c.phone ?? "")
        }
        _f = State(initialValue: initial)
    }

    private func submit() {
        serverError = nil
        errors = [:]
        do {
            let saved: InsClaim
            if let r = ref { saved = try store.updateClaim(r, f) } else { saved = try store.createClaim(policyNumber ?? "", f) }
            onSaved(saved.reference)
        } catch let ex as InsuranceException {
            errors = ex.errors
            serverError = ex.errors.isEmpty ? ex.message : nil
        } catch {
            serverError = errMsg(error)
        }
    }

    var body: some View {
        let existing: InsClaim? = ref.flatMap { store.claim($0) }
        let eligible: [InsPolicy] = store.policies().filter { !$0.cancelled }
        let policy: InsPolicy? = policyNumber.flatMap { store.policy($0) }
        let title: String = ref == nil ? "New claim" : "Edit claim \(ref ?? "")"
        SubScreen(title: title, onBack: onBack) {
            InsPage {
                if ref == nil {
                    if eligible.isEmpty {
                        ErrorBanner(message: "You need an active business policy before you can make a claim.", title: "No policy")
                    } else {
                        Selector(label: "Policy", selectedLabel: policyNumber ?? "Select…",
                                 options: eligible.map { ($0.policyNumber, "\($0.policyNumber) · \($0.tradingName)") },
                                 locator: "ins_c_policy") { (picked: String) in
                            policyNumber = picked
                            f.type = ""
                        }
                    }
                } else {
                    InsRow(label: "Policy", value: existing?.policyNumber ?? "")
                }
                if let policy = policy {
                    Selector(label: "What happened?", selectedLabel: InsuranceEngine.COVER[f.type]?.label ?? "Select…",
                             options: policy.input.covers.map { ($0, InsuranceEngine.coverLabel($0)) },
                             locator: "ins_c_type") { f.type = $0 }
                    InsFieldError(message: errors["type"])
                    InsField(label: "Date of incident", text: $f.incidentDate, error: errors["incidentDate"], tag: "ins_c_date",
                             hint: "YYYY-MM-DD · policy \(fmtDate(policy.startDate)) – \(fmtDate(policy.endDate))")
                    InsField(label: "What happened?", text: $f.description, error: errors["description"], tag: "ins_c_desc", minLines: 4,
                             hint: "\(f.description.trimmingCharacters(in: .whitespacesAndNewlines).count)/1000 · at least 20 characters")
                    InsField(label: "Estimated cost (£)", text: $f.estimate, error: errors["estimate"], tag: "ins_c_estimate", keyboard: .decimalPad)
                    InsField(label: "Contact phone (optional)", text: $f.phone, error: errors["phone"], tag: "ins_c_phone", keyboard: .phonePad)
                }
                ErrorBanner(message: serverError)
                InsPrimaryButton(text: ref == nil ? "Submit claim" : "Save changes", icon: "checkmark",
                                 enabled: policy != nil, tag: "ins_c_submit", action: submit)
            }
        }
    }
}

// MARK: - Claim detail

struct InsClaimDetailScreen: View {
    @ObservedObject var store: InsuranceStore
    var ref: String
    var onBack: () -> Void
    var onEdit: () -> Void

    @State private var error: String? = nil
    @State private var confirmDelete: Bool = false

    var body: some View {
        if let c = store.claim(ref) {
            detail(c)
        } else {
            Color.clear.onAppear { onBack() }
        }
    }

    private func progressRow(_ c: InsClaim, _ index: Int, _ status: String) -> some View {
        let event: ClaimEvent? = c.history.first(where: { $0.status == status })
        let reached: Bool = event != nil
        return HStack(alignment: .top, spacing: 10) {
            Circle().fill(reached ? InsColors.green : InsColors.line).frame(width: 14, height: 14).padding(.top, 3)
            VStack(alignment: .leading, spacing: 0) {
                Text(insCapitalised(status))
                    .font(AppFont.bodyMedium)
                    .fontWeight(status == c.status ? .bold : .regular)
                    .foregroundColor(reached ? InsColors.ink : InsColors.muted)
                if let event = event {
                    Text("\(fmtDateTime(event.at)) · \(event.note)").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private func detail(_ c: InsClaim) -> some View {
        let settled: Bool = c.status == CLAIM_FLOW.last?.0
        SubScreen(title: "Claim \(c.reference)", onBack: onBack) {
            InsPage {
                InsCard(accent: insColor(c.status)) {
                    HStack {
                        Text(InsuranceEngine.coverLabel(c.type)).font(AppFont.titleLarge).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: c.status)
                    }
                    InsRow(label: "Policy", value: c.policyNumber)
                    InsRow(label: "Incident date", value: fmtDate(c.incidentDate))
                    InsRow(label: "Estimated cost", value: gbp(c.estimate))
                    InsRow(label: "Your excess", value: "£\(c.excess)")
                    if InsuranceEngine.COVER[c.type]?.liability == true {
                        InsRow(label: "Cover limit", value: limitLabel(c.limit))
                    }
                    if let phone = c.phone { InsRow(label: "Contact phone", value: phone) }
                    Text(c.description).font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                }
                InsCard {
                    Text("Progress").font(AppFont.titleMedium).fontWeight(.bold).foregroundColor(InsColors.ink)
                    ForEach(Array(CLAIM_FLOW.enumerated()), id: \.offset) { pair in
                        progressRow(c, pair.offset, pair.element.0)
                    }
                }
                ErrorBanner(message: error)
                if !settled {
                    InsSecondaryButton(text: "Simulate next step (demo)", icon: "testtube.2", tag: "ins_c_advance") {
                        error = nil
                        do { _ = try store.advanceClaim(ref) } catch { self.error = errMsg(error) }
                    }
                }
                if c.status == "received" {
                    InsSecondaryButton(text: "Edit claim", icon: "pencil", tag: "ins_c_edit", action: onEdit)
                }
                InsDangerButton(text: "Delete claim", tag: "ins_c_delete") { confirmDelete = true }
            }
        }
        .insConfirm(isPresented: $confirmDelete, title: "Delete claim?", text: "Claim \(c.reference) will be removed from this device.", confirmLabel: "Delete") {
            confirmDelete = false
            store.deleteClaim(ref)
            onBack()
        }
    }
}

// MARK: - More

struct InsMoreTab: View {
    var onPartners: () -> Void
    var onFaq: () -> Void
    var onDemo: () -> Void
    var onExit: () -> Void

    var body: some View {
        InsPage {
            ScreenHeader(title: "More", subtitle: "Partners, help and tools.")
            InsMoreRow(icon: "person.3.fill", title: "Partners & commission", subtitle: "Agents, brokers, rates, ledger and payouts",
                       color: InsColors.violet, tag: "ins_more_partners", onClick: onPartners)
            InsMoreRow(icon: "info.circle.fill", title: "Help & FAQs", subtitle: "Cover, claims, motor and payments",
                       color: InsColors.blue, tag: "ins_more_faq", onClick: onFaq)
            InsMoreRow(icon: "slider.horizontal.3", title: "Demo tools", subtitle: "Reset data, test cards and promo codes",
                       color: InsColors.amber, tag: "ins_more_demo", onClick: onDemo)
            InsMoreRow(icon: "building.columns.fill", title: "Back to Banking", subtitle: "Return to the banking login",
                       color: InsColors.deep, tag: "ins_more_banking", onClick: onExit)
        }
    }
}

struct InsMoreRow: View {
    var icon: String
    var title: String
    var subtitle: String
    var color: Color
    var tag: String
    var onClick: () -> Void

    var body: some View {
        InsCard(tag: tag, onClick: onClick) {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(color.opacity(0.14))
                    .frame(width: 44, height: 44)
                    .overlay(Image(systemName: icon).font(.system(size: 20)).foregroundColor(color))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.titleSmall).fontWeight(.bold).foregroundColor(InsColors.ink)
                    Text(subtitle).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - FAQ

private let insFaqs: [(String, String)] = [
    ("Where is my data kept?", "Everything – quotes, policies, claims and partner data – is stored on this device only. Nothing is sent anywhere."),
    ("What does each business cover protect?", "Public liability covers injury or damage to others. Professional indemnity covers mistakes in your advice or work. Cyber covers data breaches and attacks. Contents & equipment covers stock, tools and office kit. Buildings, machinery, fleet and employee covers (group health, personal accident, fidelity, key person) are available too."),
    ("What are the cover levels?", "Essential is core cover with standard sub-limits. Standard adds a legal helpline. Premium has higher sub-limits, 24/7 claims support and new-for-old. The level scales your premium."),
    ("What is the excess?", "The part of any claim you pay yourself. A higher excess lowers your premium."),
    ("Why was my application referred or declined?", "Applications with several recent claims, adverse history or very large construction risks are reviewed by an underwriter. Four or more claims in five years are declined."),
    ("How is my business premium calculated?", "Each cover has a base price adjusted for your industry, region, turnover, staff, values insured, security, cover level, limit and excess. We then apply the multi-cover discount (5% for 2 covers, 10% for 3–4, 15% for 5+), your no-claims discount and any promo code. Insurance Premium Tax (12%) and a £25 admin fee are added."),
    ("Is paying monthly more expensive?", "Yes, monthly payments include an 8% instalment charge. Paying annually avoids it."),
    ("Which promo codes can I try?", "WELCOME10 (10% off) and EXPLEO15 (15% off). SUMMER20 has expired."),
    ("How do I make a claim?", "Open the Claims tab, choose a business policy and describe the incident. You can track progress and, in this demo, simulate the next step."),
    ("What happens if I cancel a policy?", "Within 15 days of issue (or before the start date) you get a full refund. After that the refund is pro-rata for the unused period, less a fee (£25 business, ₹250 motor). Any partner commission is reversed."),
    ("What is IDV?", "Insured Declared Value is the most we will pay if your vehicle is stolen or written off. It starts from the ex-showroom price less age-based depreciation, and you can edit it within ±15% – a higher IDV means a higher premium."),
    ("Which motor plan should I choose?", "Comprehensive covers your vehicle and third parties. Own damage only covers your vehicle if you already hold a valid third-party policy. Third party only is the legal minimum."),
    ("How do partners earn commission?", "Partners quote with their code. When a policy is bought they earn a percentage of the premium (excluding tax and fees) set by partner type and product, plus a volume bonus. Cancelled policies reverse the commission."),
    ("Is this a real insurer?", "No – this is a demonstration application. No real payments are taken and no real cover is provided."),
]

struct InsFaqScreen: View {
    var onBack: () -> Void

    @State private var open: Int = 0

    var body: some View {
        SubScreen(title: "Help & FAQs", onBack: onBack) {
            InsPage {
                ForEach(Array(insFaqs.enumerated()), id: \.offset) { pair in
                    let i: Int = pair.offset
                    InsCard(tag: "ins_faq_\(i)", onClick: { open = (open == i) ? -1 : i }) {
                        HStack {
                            Text(pair.element.0).font(AppFont.titleSmall).fontWeight(.bold).foregroundColor(InsColors.ink)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: open == i ? "chevron.up" : "chevron.down").foregroundColor(InsColors.accent)
                        }
                        if open == i {
                            Text(pair.element.1).font(AppFont.bodyMedium).foregroundColor(InsColors.muted)
                                .multilineTextAlignment(.leading)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Demo tools

struct InsDemoScreen: View {
    @ObservedObject var store: InsuranceStore
    var onBack: () -> Void

    @State private var confirmClear: Bool = false
    @State private var confirmReset: Bool = false
    @State private var notice: String? = nil

    private var promos: [(String, InsuranceEngine.Promo)] {
        InsuranceEngine.PROMO.sorted(by: { $0.value.pct < $1.value.pct }).map { (entry: (key: String, value: InsuranceEngine.Promo)) -> (String, InsuranceEngine.Promo) in
            (entry.key, entry.value)
        }
    }

    var body: some View {
        let _ = store.version
        SubScreen(title: "Demo tools", onBack: onBack) {
            InsPage {
                SuccessBanner(message: notice)
                InsCard {
                    Text("Test data").font(AppFont.titleMedium).fontWeight(.bold).foregroundColor(InsColors.ink)
                    Text("Demo customer · demo@expleo.com").font(AppFont.bodySmall).foregroundColor(InsColors.ink)
                    Text("Seeded: ETI-DEMO01 / POL-DEMO01 / CLM-DEMO01 (business), MQ-DEMO01 / MP-DEMO01 (motor), plus six sample partners.")
                        .font(AppFont.bodySmall).foregroundColor(InsColors.ink)
                    InsSecondaryButton(text: "Reset to demo data", icon: "testtube.2", tag: "ins_demo_reset") { confirmReset = true }
                    InsDangerButton(text: "Clear all insurance data", tag: "ins_demo_clear") { confirmClear = true }
                }
                InsCard {
                    Text("Promo codes (business)").font(AppFont.titleMedium).fontWeight(.bold).foregroundColor(InsColors.ink)
                    ForEach(promos, id: \.0) { entry in
                        InsRow(label: entry.0, value: entry.1.expires != nil ? "\(entry.1.pct)% · expired" : "\(entry.1.pct)% off")
                    }
                }
                InsCard {
                    Text("Partner codes").font(AppFont.titleMedium).fontWeight(.bold).foregroundColor(InsColors.ink)
                    ForEach(store.partners(), id: \.code) { p in
                        InsRow(label: p.code, value: p.name)
                    }
                }
                InsCard {
                    Text("Test cards").font(AppFont.titleMedium).fontWeight(.bold).foregroundColor(InsColors.ink)
                    InsRow(label: "4242 4242 4242 4242", value: "Success")
                    InsRow(label: "4000 0000 0000 0002", value: "Declined")
                    InsRow(label: "4000 0000 0000 9995", value: "Insufficient funds")
                    Text("Any future expiry (MM/YY) and 3-digit CVC.").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }
                InsCard {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "shield.fill").font(.system(size: 14)).foregroundColor(InsColors.muted)
                        Text("Synthetic demo only. Data stays on this device and no real payments are taken.")
                            .font(AppFont.bodySmall).foregroundColor(InsColors.ink)
                    }
                }
            }
        }
        .insConfirm(isPresented: $confirmReset, title: "Reset demo data?",
                    text: "Your quotes, policies, claims and partner data will be replaced with the demo set.", confirmLabel: "Reset") {
            confirmReset = false
            store.resetToDemoData()
            notice = "Demo data restored."
        }
        .insConfirm(isPresented: $confirmClear, title: "Clear everything?",
                    text: "All quotes, policies, claims and partners will be deleted from this device.", confirmLabel: "Clear") {
            confirmClear = false
            store.clearAll()
            notice = "All insurance data cleared."
        }
    }
}
