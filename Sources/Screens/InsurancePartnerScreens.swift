import SwiftUI
import UIKit

// Partners & commission: agents, brokers, POSPs, aggregators, bancassurance, affiliates.
// Port of Android ui/InsurancePartnerScreens.kt.

private let partnerTabNames: [String] = ["Dashboard", "Partners", "Rates", "Calculator", "Ledger", "Payouts"]
private let partnerCurrencies: [String] = ["GBP", "INR"]
private let partnerPending = Color(hex: 0xB7791F)

private func curName(_ c: String) -> String { return c == "INR" ? "Motor · INR" : "Business · GBP" }

private func trimPct(_ d: Double) -> String {
    if d.truncatingRemainder(dividingBy: 1) == 0 { return String(Int(d)) }
    return String(d)
}

private func partnerPlural(_ n: Int, _ one: String, _ many: String) -> String { return n == 1 ? one : many }

private struct PartnerDivider: View {
    var body: some View { Rectangle().fill(InsColors.line).frame(height: 1) }
}

// MARK: - Partners hub

struct PartnersScreen: View {
    @ObservedObject var store: InsuranceStore
    var onBack: () -> Void
    var onOpenPartner: (String) -> Void
    var onNewPartner: () -> Void

    @State private var tab: Int = 0

    var body: some View {
        SubScreen(title: "Partners & commission", onBack: onBack) {
            InsPage {
                SegmentedTabs(options: partnerTabNames, selected: $tab)
                panel
            }
        }
    }

    @ViewBuilder
    private var panel: some View {
        switch tab {
        case 0: PartnerDashboardPanel(store: store, onOpenPartner: onOpenPartner)
        case 1: PartnerListPanel(store: store, onOpen: onOpenPartner, onNew: onNewPartner)
        case 2: PartnerRulesPanel(store: store)
        case 3: PartnerCalculatorPanel(store: store)
        case 4: PartnerLedgerPanel(store: store)
        default: PartnerPayoutsPanel(store: store)
        }
    }
}

private struct TotalsCard: View {
    var currency: String
    var t: CommTotals

    var body: some View {
        InsCard(accent: currency == "INR" ? InsColors.blue : InsColors.accent) {
            Text(curName(currency)).font(AppFont.titleMedium).foregroundColor(InsColors.ink)
            InsRow(label: "Sales", value: String(t.count))
            InsRow(label: "Premium basis", value: moneyOf(currency, t.basis))
            InsRow(label: "Gross commission", value: moneyOf(currency, t.gross))
            InsRow(label: "TDS withheld", value: moneyOf(currency, t.tds))
            InsRow(label: "Net commission", value: moneyOf(currency, t.net), bold: true)
            PartnerDivider()
            InsRow(label: "Accrued (unpaid)", value: moneyOf(currency, t.accrued), color: partnerPending)
            InsRow(label: "Paid out", value: moneyOf(currency, t.paid), color: InsColors.green)
        }
    }
}

// MARK: - Dashboard

private struct PartnerDashboardPanel: View {
    @ObservedObject var store: InsuranceStore
    var onOpenPartner: (String) -> Void

    var body: some View {
        let cs: CommissionState = store.commissionState()
        let totals = CommissionEngine.byCurrency(cs.ledger)
        let activeCount: Int = cs.partners.filter { $0.status == "active" }.count
        let saleCount: Int = cs.ledger.filter { $0.kind == "commission" }.count

        var byType: [(type: String, totals: OrderedMap<String, CommTotals>)] = []
        for type in CommissionEngine.TYPES.keys {
            let entries: [LedgerEntry] = cs.ledger.filter { e in
                let owner: Partner? = cs.partners.first(where: { $0.code == e.partnerCode })
                return owner?.type == type
            }
            if !entries.isEmpty { byType.append((type: type, totals: CommissionEngine.byCurrency(entries))) }
        }

        return VStack(alignment: .leading, spacing: 12) {
            InsHero {
                Text("\(cs.partners.count) partners").font(AppFont.headlineSmall).foregroundColor(.white)
                Text("\(activeCount) active · \(saleCount) commissioned sales")
                    .font(AppFont.bodyMedium).foregroundColor(Color.white.opacity(0.85))
            }
            if totals.isEmpty {
                EmptyState(systemName: "person.3.fill", title: "No commission yet", message: "Sales made with a partner code will appear here.")
            }
            ForEach(Array(totals.entries.enumerated()), id: \.offset) { _, e in
                TotalsCard(currency: e.key, t: e.value)
            }
            if !byType.isEmpty {
                InsCard {
                    Text("By partner type").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                    ForEach(Array(byType.enumerated()), id: \.offset) { _, item in
                        InsRow(label: CommissionEngine.typeLabel(item.type),
                               value: item.totals.entries.map { moneyOf($0.key, $0.value.net) }.joined(separator: " · "))
                    }
                }
            }
            InsCard {
                Text("Top partners").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                ForEach(Array(cs.partners.enumerated()), id: \.offset) { _, p in
                    let t = CommissionEngine.byCurrency(cs.ledger.filter { $0.partnerCode == p.code })
                    VStack(alignment: .leading, spacing: 2) {
                        Button(p.name) { onOpenPartner(p.code) }
                            .font(AppFont.labelLarge)
                            .foregroundColor(InsColors.accent)
                            .padding(.vertical, 4)
                        Text(t.isEmpty ? "No sales yet" : t.entries.map { "\(moneyOf($0.key, $0.value.net)) net" }.joined(separator: " · "))
                            .font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                    }
                }
            }
        }
    }
}

// MARK: - Partners list

private struct PartnerListPanel: View {
    @ObservedObject var store: InsuranceStore
    var onOpen: (String) -> Void
    var onNew: () -> Void

    var body: some View {
        let partners: [Partner] = store.partners()
        return VStack(alignment: .leading, spacing: 12) {
            InsPrimaryButton(text: "Add partner", icon: "plus", tag: "ins_partner_new", action: onNew)
            if partners.isEmpty {
                EmptyState(systemName: "person.3.fill", title: "No partners", message: "Add an agent, broker or other seller.")
            }
            ForEach(Array(partners.enumerated()), id: \.offset) { _, p in
                InsCard(accent: insColor(p.status), tag: "ins_partner_\(p.code)", onClick: { onOpen(p.code) }) {
                    HStack {
                        Text(p.code).font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: p.status)
                    }
                    Text(p.name).font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                    Text(partnerSubtitle(p)).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }
            }
        }
    }

    private func partnerSubtitle(_ p: Partner) -> String {
        var text = CommissionEngine.typeLabel(p.type)
        if let parent = p.parentCode {
            text += " · sub-agent of \(store.partner(parent)?.name ?? parent)"
        }
        return text
    }
}

// MARK: - Rates

private struct RateEdit {
    var type: String
    var line: String
    var value: String
}

private struct PartnerRulesPanel: View {
    @ObservedObject var store: InsuranceStore

    @State private var editing: RateEdit?
    @State private var editShown = false
    @State private var editValue = ""
    @State private var error: String?

    var body: some View {
        let cs: CommissionState = store.commissionState()
        return VStack(alignment: .leading, spacing: 12) {
            Text("Base commission rates by partner type and product line. A volume bonus is added on top, and sub-agents pay a \(Int(CommissionEngine.OVERRIDE_PCT))% override to their parent.")
                .font(AppFont.bodySmall).foregroundColor(InsColors.muted)
            ErrorBanner(message: error)
            ForEach(Array(CommissionEngine.TYPES.entries.enumerated()), id: \.offset) { _, te in
                let type: String = te.key
                InsCard {
                    Text(te.value.first).font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                    ForEach(Array(CommissionEngine.LINES.entries.enumerated()), id: \.offset) { _, le in
                        let line: String = le.key
                        let pct: Double = cs.rules[type]?[line] ?? 0.0
                        HStack {
                            Text(le.value).font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(trimPct(pct))%").font(AppFont.labelLarge).foregroundColor(InsColors.ink)
                            Button("Edit") {
                                editing = RateEdit(type: type, line: line, value: trimPct(pct))
                                editValue = trimPct(pct)
                                editShown = true
                            }
                            .font(AppFont.labelLarge)
                            .foregroundColor(InsColors.accent)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .accessibilityIdentifier("ins_rule_\(type)_\(line)")
                        }
                    }
                }
            }
            InsCard {
                Text("Volume bonus (month-to-date premium)").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                ForEach(partnerCurrencies, id: \.self) { cur in
                    let slabs: [(first: Double, second: Int)] = CommissionEngine.SLABS[cur] ?? []
                    ForEach(Array(slabs.enumerated()), id: \.offset) { _, slab in
                        InsRow(label: "\(curName(cur)) · from \(wholePart(moneyOf(cur, slab.first)))", value: "+\(slab.second) pts")
                    }
                }
            }
            InsSecondaryButton(text: "Reset rates to defaults", icon: "flask", tag: "ins_rules_reset") { store.resetRules() }
        }
        .insDialog(isPresented: $editShown, title: dialogTitle) {
            InsField(label: "Commission rate (%)", text: $editValue, error: nil, tag: "ins_rule_value", keyboard: .decimalPad, hint: "0–40%")
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { editShown = false; editing = nil }
                    .font(AppFont.labelLarge)
                    .foregroundColor(InsColors.accent)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .accessibilityIdentifier("ins_rule_cancel")
                Button("Save") { saveRule() }
                    .font(AppFont.labelLarge)
                    .foregroundColor(InsColors.accent)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .accessibilityIdentifier("ins_rule_save")
            }
        }
    }

    private var dialogTitle: String {
        guard let e = editing else { return "Commission rate" }
        let lineLabel: String = CommissionEngine.LINES[e.line] ?? e.line
        return "\(CommissionEngine.typeLabel(e.type)) · \(lineLabel)"
    }

    private func saveRule() {
        guard let e = editing else { editShown = false; return }
        do {
            try store.setRule(e.type, e.line, editValue)
            error = nil
        } catch {
            self.error = errMsg(error)
        }
        editShown = false
        editing = nil
    }

    /// Kotlin `substringBefore(".")`.
    private func wholePart(_ text: String) -> String {
        if let dot = text.firstIndex(of: ".") { return String(text[text.startIndex..<dot]) }
        return text
    }
}

// MARK: - Calculator

private struct PartnerCalculatorPanel: View {
    @ObservedObject var store: InsuranceStore

    @State private var code: String = ""
    @State private var product: Int = 0
    @State private var a: String = ""
    @State private var b: String = ""
    @State private var errors: [String: String] = [:]
    @State private var result: CommCalc?

    var body: some View {
        let partners: [Partner] = store.partners()
        let motor: Bool = product == 1
        let chosen: Partner? = partners.first(where: { $0.code == effectiveCode(partners) })
        let selectedLabel: String = chosen.map { "\($0.code) · \($0.name)" } ?? "Select…"
        let options: [(String, String)] = partners.map { ($0.code, "\($0.code) · \($0.name)") }
        let productBinding = Binding<Int>(
            get: { product },
            set: { product = $0; result = nil; errors = [:] }
        )

        return VStack(alignment: .leading, spacing: 12) {
            Text("Work out the commission on a sale before it happens.").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
            Selector(label: "Partner", selectedLabel: selectedLabel, options: options, locator: "ins_calc_partner") { key in code = key }
            InsFieldError(message: errors["partner"])
            SegmentedTabs(options: ["Business (£)", "Motor (₹)"], selected: productBinding)
            if motor {
                InsField(label: "Own damage + add-ons premium (₹)", text: $a, error: errors["a"], tag: "ins_calc_od", keyboard: .decimalPad)
                InsField(label: "Third-party premium (₹)", text: $b, error: errors["b"], tag: "ins_calc_tp", keyboard: .decimalPad)
            } else {
                InsField(label: "Net premium, before tax & fees (£)", text: $a, error: errors["a"], tag: "ins_calc_net", keyboard: .decimalPad)
            }
            InsPrimaryButton(text: "Calculate", icon: "plus.forwardslash.minus", tag: "ins_calc_go") {
                errors = [:]
                do {
                    result = try store.commissionCalc(effectiveCode(partners), motor ? "motor" : "business", a, b)
                } catch let ex as InsuranceException {
                    errors = ex.errors
                    result = nil
                } catch {
                    errors = [:]
                    result = nil
                }
            }
            if let r = result { resultCard(r) }
        }
    }

    /// Kotlin initialises the selection to the first partner; mirror that lazily.
    private func effectiveCode(_ partners: [Partner]) -> String {
        if !code.isEmpty { return code }
        return partners.first?.code ?? ""
    }

    private func resultCard(_ r: CommCalc) -> some View {
        InsCard(accent: InsColors.green, tag: "ins_calc_result") {
            Text("\(r.partner.name) · \(CommissionEngine.typeLabel(r.partner.type))").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
            Text("Month-to-date premium \(moneyOf(r.currency, r.mtdBefore)) · volume bonus +\(r.slabBonusPct) pts")
                .font(AppFont.bodySmall).foregroundColor(InsColors.muted)
            ForEach(Array(r.components.enumerated()), id: \.offset) { _, c in
                InsRow(label: "\(c.label) (\(trimPct(c.baseRatePct))%\(c.slabPct > 0 ? " + \(trimPct(c.slabPct))" : ""))",
                       value: moneyOf(r.currency, c.amount))
            }
            PartnerDivider()
            InsRow(label: "Gross commission", value: moneyOf(r.currency, r.gross))
            InsRow(label: "TDS (\(trimPct(r.tdsPct))%)", value: "−" + moneyOf(r.currency, r.tds))
            InsRow(label: "Net to partner", value: moneyOf(r.currency, r.net), bold: true, color: InsColors.green)
            if let o = r.override {
                InsRow(label: "Override to \(o.partnerName) (\(trimPct(o.pct))%)", value: moneyOf(r.currency, o.net))
            }
        }
    }
}

// MARK: - Ledger

private struct PartnerLedgerRow: View {
    var e: LedgerEntry
    var partnerName: String?

    var body: some View {
        let negative: Bool = e.net < 0
        let accent: Color = negative ? InsColors.coral : (e.status == "paid" ? InsColors.green : InsColors.amber)
        InsCard(accent: accent) {
            HStack(spacing: 6) {
                Text(e.policyNumber).font(AppFont.titleSmall).foregroundColor(InsColors.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                InsPill(text: e.kind, color: negative ? InsColors.coral : InsColors.blue)
                InsStatus(status: e.status)
            }
            Text("\(partnerName ?? e.partnerCode) · \(e.product) · \(fmtDate(e.createdAt))")
                .font(AppFont.bodySmall).foregroundColor(InsColors.muted)
            InsRow(label: "Gross / TDS", value: "\(moneyOf(e.currency, e.gross)) / \(moneyOf(e.currency, e.tds))")
            InsRow(label: "Net", value: moneyOf(e.currency, e.net), bold: true, color: negative ? InsColors.coral : nil)
        }
    }
}

private struct PartnerLedgerPanel: View {
    @ObservedObject var store: InsuranceStore
    @State private var filter: Int = 0

    var body: some View {
        let entries: [LedgerEntry] = store.ledger().filter { e in
            filter == 0 || (filter == 1 && e.status == "accrued") || (filter == 2 && e.status == "paid")
        }
        return VStack(alignment: .leading, spacing: 12) {
            SegmentedTabs(options: ["All", "Accrued", "Paid"], selected: $filter)
            if entries.isEmpty {
                EmptyState(systemName: "creditcard.fill", title: "Nothing here", message: "No ledger entries match this filter.")
            }
            ForEach(Array(entries.enumerated()), id: \.offset) { _, e in
                PartnerLedgerRow(e: e, partnerName: store.partner(e.partnerCode)?.name)
            }
        }
    }
}

// MARK: - Payouts

private struct PartnerPayoutsPanel: View {
    @ObservedObject var store: InsuranceStore
    @State private var notice: String?
    @State private var error: String?

    var body: some View {
        let payouts: [Payout] = store.payouts()
        return VStack(alignment: .leading, spacing: 12) {
            Text("Pays every partner’s accrued commission with a positive balance. Negative balances (after clawbacks) carry forward.")
                .font(AppFont.bodySmall).foregroundColor(InsColors.muted)
            SuccessBanner(message: notice)
            ErrorBanner(message: error, title: "Nothing to pay")
            InsPrimaryButton(text: "Run payout for all partners", icon: "creditcard.fill", tag: "ins_payout_all") {
                notice = nil
                error = nil
                do {
                    let made: [Payout] = try store.runPayout(nil)
                    notice = "Paid \(made.count) payout\(partnerPlural(made.count, "", "s"))."
                } catch {
                    self.error = errMsg(error)
                }
            }
            if payouts.isEmpty {
                EmptyState(systemName: "creditcard.fill", title: "No payouts yet", message: "Payout history will appear here.")
            }
            ForEach(Array(payouts.enumerated()), id: \.offset) { _, p in
                InsCard(accent: InsColors.green) {
                    HStack {
                        Text(p.id).font(AppFont.titleSmall).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(moneyOf(p.currency, p.net)).font(AppFont.labelLarge).foregroundColor(InsColors.green)
                    }
                    Text("\(p.partnerName) · \(p.entries) \(partnerPlural(p.entries, "entry", "entries")) · \(fmtDate(p.paidAt))")
                        .font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                    Text("Gross \(moneyOf(p.currency, p.gross)) · TDS \(moneyOf(p.currency, p.tds))")
                        .font(AppFont.bodySmall).foregroundColor(InsColors.ink)
                }
            }
        }
    }
}

// MARK: - Partner form

struct PartnerFormScreen: View {
    @ObservedObject var store: InsuranceStore
    var code: String?
    var onBack: () -> Void
    var onSaved: () -> Void

    @State private var f: PartnerFormData
    @State private var errors: [String: String] = [:]
    @State private var serverError: String?

    init(store: InsuranceStore, code: String?, onBack: @escaping () -> Void, onSaved: @escaping () -> Void) {
        self.store = store
        self.code = code
        self.onBack = onBack
        self.onSaved = onSaved
        var initial = PartnerFormData()
        if let c = code, let p = store.partner(c) {
            initial = PartnerFormData(name: p.name, type: p.type, email: p.email, parentCode: p.parentCode ?? "", tdsPct: trimPct(p.tdsPct))
        }
        _f = State(initialValue: initial)
    }

    var body: some View {
        let existing: Partner? = code.flatMap { store.partner($0) }
        let title: String = code == nil ? "Add partner" : "Edit \(existing?.code ?? "")"
        let typeOptions: [(String, String)] = CommissionEngine.TYPES.entries.map { ($0.key, $0.value.first) }
        let parents: [Partner] = store.partners().filter { $0.parentCode == nil }
        var parentOptions: [(String, String)] = [("", "None")]
        for p in parents { parentOptions.append((p.code, "\(p.code) · \(p.name)")) }
        let parentLabel: String = parents.first(where: { $0.code == f.parentCode }).map { "\($0.code) · \($0.name)" } ?? "None"

        return SubScreen(title: title, onBack: onBack) {
            InsPage {
                InsField(label: "Partner / business name", text: $f.name, error: errors["name"], tag: "ins_pf_name")
                if code == nil {
                    Selector(label: "Partner type", selectedLabel: CommissionEngine.TYPES[f.type]?.first ?? "Select…",
                             options: typeOptions, locator: "ins_pf_type") { key in f.type = key }
                    InsFieldError(message: errors["type"])
                } else {
                    InsRow(label: "Partner type", value: CommissionEngine.typeLabel(f.type))
                }
                InsField(label: "Email", text: $f.email, error: errors["email"], tag: "ins_pf_email", keyboard: .emailAddress)
                if code == nil {
                    Selector(label: "Parent partner (optional)", selectedLabel: parentLabel, options: parentOptions,
                             locator: "ins_pf_parent") { key in f.parentCode = key }
                    InsFieldError(message: errors["parentCode"])
                }
                InsField(label: "TDS (%)", text: $f.tdsPct, error: errors["tdsPct"], tag: "ins_pf_tds", keyboard: .decimalPad, hint: "0–30%")
                ErrorBanner(message: serverError)
                InsPrimaryButton(text: code == nil ? "Add partner" : "Save changes", icon: "checkmark", tag: "ins_pf_save") {
                    save()
                }
            }
        }
    }

    private func save() {
        errors = [:]
        serverError = nil
        do {
            if let c = code { try store.updatePartner(c, f) } else { try store.createPartner(f) }
            onSaved()
        } catch let ex as InsuranceException {
            errors = ex.errors
            serverError = ex.errors.isEmpty ? ex.message : nil
        } catch {
            serverError = errMsg(error)
        }
    }
}

// MARK: - Partner detail

struct PartnerDetailScreen: View {
    @ObservedObject var store: InsuranceStore
    var code: String
    var onBack: () -> Void
    var onEdit: () -> Void

    @State private var error: String?
    @State private var notice: String?
    @State private var confirmDelete = false

    var body: some View {
        if let p = store.partner(code) {
            content(p)
        } else {
            Color.clear.onAppear { onBack() }
        }
    }

    private func content(_ p: Partner) -> some View {
        let cs: CommissionState = store.commissionState()
        let entries: [LedgerEntry] = store.ledger(p.code)
        let totals = CommissionEngine.byCurrency(entries)
        let payouts: [Payout] = store.payouts(p.code)

        return SubScreen(title: p.code, onBack: onBack) {
            InsPage {
                InsHero {
                    HStack {
                        Text(p.name).font(AppFont.titleLarge).foregroundColor(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: p.status)
                    }
                    Text(CommissionEngine.typeLabel(p.type)).font(AppFont.bodyMedium).foregroundColor(Color.white.opacity(0.85))
                }
                InsCard {
                    InsRow(label: "Email", value: p.email)
                    InsRow(label: "TDS", value: "\(trimPct(p.tdsPct))%")
                    if let parent = p.parentCode { InsRow(label: "Parent", value: store.partner(parent)?.name ?? parent) }
                    InsRow(label: "Onboarded", value: fmtDate(p.onboardedAt))
                    if let rates = cs.rules[p.type] {
                        ForEach(Array(CommissionEngine.LINES.entries.enumerated()), id: \.offset) { _, le in
                            InsRow(label: "\(le.value) rate", value: "\(trimPct(rates[le.key] ?? 0.0))%")
                        }
                    }
                    ForEach(partnerCurrencies, id: \.self) { c in
                        let m = CommissionEngine.mtd(cs, p.code, c)
                        if m.first > 0 {
                            InsRow(label: "\(curName(c)) this month", value: "\(moneyOf(c, m.first)) · +\(m.second) pts bonus")
                        }
                    }
                }
                SuccessBanner(message: notice)
                ErrorBanner(message: error)
                InsSecondaryButton(text: "Edit partner", icon: "pencil", tag: "ins_pd_edit", action: onEdit)
                InsSecondaryButton(text: p.status == "active" ? "Suspend partner" : "Reactivate partner", icon: "flask", tag: "ins_pd_status") {
                    error = nil
                    do { try store.setPartnerStatus(p.code, p.status == "active" ? "suspended" : "active") } catch { self.error = errMsg(error) }
                }
                InsPrimaryButton(text: "Pay out accrued commission", icon: "creditcard.fill", tag: "ins_pd_payout") {
                    error = nil
                    notice = nil
                    do {
                        let made: [Payout] = try store.runPayout(p.code)
                        notice = "Paid \(made.map { moneyOf($0.currency, $0.net) }.joined(separator: " + "))."
                    } catch {
                        self.error = errMsg(error)
                    }
                }

                ForEach(Array(totals.entries.enumerated()), id: \.offset) { _, e in
                    TotalsCard(currency: e.key, t: e.value)
                }
                if !payouts.isEmpty {
                    InsCard {
                        Text("Payouts").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                        ForEach(Array(payouts.enumerated()), id: \.offset) { _, po in
                            InsRow(label: "\(po.id) · \(fmtDate(po.paidAt))", value: moneyOf(po.currency, po.net))
                        }
                    }
                }
                InsSectionTitle(text: "Statement (\(entries.count))")
                if entries.isEmpty {
                    Text("No commission entries yet.").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }
                ForEach(Array(entries.enumerated()), id: \.offset) { _, e in
                    PartnerLedgerRow(e: e, partnerName: nil)
                }
                InsDangerButton(text: "Delete partner", tag: "ins_pd_delete") { confirmDelete = true }
            }
        }
        .insConfirm(isPresented: $confirmDelete, title: "Delete partner?",
                    text: "\(p.name) will be removed. Partners with commission history can’t be deleted – suspend them instead.",
                    confirmLabel: "Delete") {
            confirmDelete = false
            do { try store.deletePartner(p.code); onBack() } catch { self.error = errMsg(error) }
        }
    }
}
