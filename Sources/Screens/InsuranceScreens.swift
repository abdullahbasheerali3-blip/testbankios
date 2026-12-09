import SwiftUI

// Business insurance flows: quote form/detail, application, payment, policy detail.
// Port of the matching composables in Android InsuranceScreens.kt.

// MARK: - Shared price bits

struct InsPriceBreakdown: View {
    var p: PriceResult

    var body: some View {
        InsCard {
            Text("Price breakdown").font(AppFont.titleMedium).fontWeight(.bold).foregroundColor(InsColors.ink)
            ForEach(Array(p.lines.enumerated()), id: \.offset) { pair in
                InsRow(label: pair.element.label, value: gbp(pair.element.annual))
            }
            Divider()
            InsRow(label: "Subtotal", value: gbp(p.subtotal))
            if p.multiDiscount > 0 {
                InsRow(label: "Multi-cover discount (\(p.multiCoverDiscountPct)%)", value: "−" + gbp(p.multiDiscount), color: InsColors.green)
            }
            if p.ncdDiscount > 0 {
                InsRow(label: "No-claims discount (\(p.ncdPct)%)", value: "−" + gbp(p.ncdDiscount), color: InsColors.green)
            }
            if p.loading > 0 {
                InsRow(label: "Claims loading (\(p.claimsLoadingPct)%)", value: "+" + gbp(p.loading))
            }
            if let promo = p.promo {
                InsRow(label: "\(promo.label) (\(promo.code), \(promo.pct)%)", value: "−" + gbp(promo.amount), color: InsColors.green)
            }
            InsRow(label: "Insurance premium tax (\(p.iptRate)%)", value: gbp(p.ipt))
            InsRow(label: "Admin fee", value: gbp(p.adminFee))
            Divider()
            InsRow(label: "Total for the year", value: gbp(p.annual), bold: true)
            InsRow(label: "Or monthly (12 ×)", value: gbp(p.monthly), bold: true)
        }
    }
}

/// Generates a PDF on-device and opens the share sheet.
func insRunDoc(onError: (String) -> Void, _ block: () throws -> URL) {
    do {
        let url: URL = try block()
        insSharePdf(url)
    } catch {
        let detail: String = (error as? UserFacingError)?.message ?? error.localizedDescription
        onError("Couldn’t create the document: \(detail.isEmpty ? "unknown error" : detail)")
    }
}

func insOptions<V>(_ map: OrderedMap<String, V>, label: (V) -> String) -> [(String, String)] {
    map.entries.map { (entry: (key: String, value: V)) -> (String, String) in (entry.key, label(entry.value)) }
}

// MARK: - Business quote form

struct InsQuoteFormScreen: View {
    @ObservedObject var store: InsuranceStore
    var ref: String?
    var onBack: () -> Void
    var onSaved: (String) -> Void

    @State private var f: QuoteFormData
    @State private var submitted: Bool = false
    @State private var serverError: String? = nil

    init(store: InsuranceStore, ref: String?, onBack: @escaping () -> Void, onSaved: @escaping (String) -> Void) {
        self.store = store
        self.ref = ref
        self.onBack = onBack
        self.onSaved = onSaved
        var initial = QuoteFormData()
        if let r = ref, let q = store.quote(r) {
            initial = InsuranceEngine.formOf(q.input, name: q.name, email: q.email)
            initial.partnerCode = q.partnerCode ?? ""
        }
        _f = State(initialValue: initial)
    }

    private var parsed: ParsedQuote { InsuranceEngine.parse(f) }

    private var errors: [String: String] {
        let contact: [String: String] = InsuranceEngine.validateContact(name: f.name, email: f.email)
        return parsed.errors.merging(contact) { _, new in new }
    }

    private func e(_ key: String) -> String? { submitted ? errors[key] : nil }

    private func needs(_ field: String) -> Bool {
        f.covers.contains(where: { (code: String) -> Bool in InsuranceEngine.COVER[code]?.sumField == field })
    }

    private var coverGroups: [(String, [InsuranceEngine.CoverDef])] {
        var order: [String] = []
        var groups: [String: [InsuranceEngine.CoverDef]] = [:]
        for d in InsuranceEngine.COVER.values {
            let g: String = d.groupLabel
            if groups[g] == nil { order.append(g); groups[g] = [] }
            groups[g]?.append(d)
        }
        return order.map { (g: String) -> (String, [InsuranceEngine.CoverDef]) in (g, groups[g] ?? []) }
    }

    private func toggleCover(_ code: String) {
        if f.covers.contains(code) { f.covers.remove(code) } else { f.covers.insert(code) }
    }

    private var partnerHint: String {
        if let p = store.partner(f.partnerCode), p.status == "active" { return "Arranged by \(p.name)" }
        return "Quoting through an agent or broker? e.g. AGT001"
    }

    private func save() {
        submitted = true
        serverError = nil
        do {
            let saved: InsQuote
            if let r = ref { saved = try store.updateQuote(r, f) } else { saved = try store.createQuote(f) }
            onSaved(saved.reference)
        } catch {
            serverError = errMsg(error)
        }
    }

    var body: some View {
        let title: String = ref == nil ? "Business quote" : "Edit quote \(ref ?? "")"
        SubScreen(title: title, onBack: onBack) {
            InsPage {
                InsSectionTitle(text: "About you")
                InsField(label: "Full name", text: $f.name, error: e("name"), tag: "ins_q_name")
                InsField(label: "Email", text: $f.email, error: e("email"), tag: "ins_q_email", keyboard: .emailAddress)

                InsSectionTitle(text: "Your business")
                Selector(label: "Industry", selectedLabel: InsuranceEngine.INDUSTRY[f.industry]?.label ?? "Select…",
                         options: insOptions(InsuranceEngine.INDUSTRY, label: { $0.label }), locator: "ins_q_industry") { f.industry = $0 }
                InsFieldError(message: e("industry"))
                InsField(label: "Annual turnover (£)", text: $f.turnover, error: e("turnover"), tag: "ins_q_turnover", keyboard: .numberPad)
                InsField(label: "Number of employees", text: $f.employees, error: e("employees"), tag: "ins_q_employees", keyboard: .numberPad)
                Selector(label: "Where are you based?", selectedLabel: InsuranceEngine.REGION[f.region]?.label ?? "Select…",
                         options: insOptions(InsuranceEngine.REGION, label: { $0.label }), locator: "ins_q_region") { f.region = $0 }
                Selector(label: "Premises security", selectedLabel: InsuranceEngine.SECURITY[f.security]?.label ?? "Select…",
                         options: insOptions(InsuranceEngine.SECURITY, label: { $0.label }), locator: "ins_q_security") { f.security = $0 }
                Selector(label: "Years claim-free", selectedLabel: "\(f.ncdYears) year\(f.ncdYears == "1" ? "" : "s")",
                         options: InsuranceEngine.NCD.sorted(by: { $0.key < $1.key }).map { (pair: (key: Int, value: Int)) -> (String, String) in
                             (String(pair.key), "\(pair.key) year\(pair.key == 1 ? "" : "s") (\(pair.value)% discount)")
                         }, locator: "ins_q_ncd") { f.ncdYears = $0 }

                InsSectionTitle(text: "Cover level")
                ForEach(InsuranceEngine.LEVEL.entries, id: \.key) { entry in
                    InsChoiceCard(title: entry.value.label, subtitle: entry.value.desc, selected: f.level == entry.key,
                                  tag: "ins_level_\(entry.key)") { f.level = entry.key }
                }

                InsSectionTitle(text: "What do you need to cover?")
                ForEach(coverGroups, id: \.0) { group in
                    Text(group.0).font(AppFont.labelLarge).foregroundColor(InsColors.accent).padding(.top, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(group.1, id: \.code) { d in
                        let checked: Bool = f.covers.contains(d.code)
                        Button { toggleCover(d.code) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: checked ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 22))
                                    .foregroundColor(checked ? InsColors.accent : InsColors.muted)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(d.label).font(AppFont.bodyLarge).foregroundColor(InsColors.ink)
                                    Text("from \(gbp(d.base)) base" + (d.minStaff > 0 ? " · needs \(d.minStaff)+ staff" : ""))
                                        .font(AppFont.labelSmall).foregroundColor(InsColors.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ins_cover_\(d.code)")
                    }
                }
                InsFieldError(message: e("covers"))
                if needs("sumInsured") {
                    InsField(label: "Value of property / equipment / goods (£)", text: $f.sumInsured, error: e("sumInsured"), tag: "ins_q_sum", keyboard: .numberPad, hint: "Blank = £50,000")
                }
                if needs("buildingValue") {
                    InsField(label: "Buildings rebuild value (£)", text: $f.buildingValue, error: e("buildingValue"), tag: "ins_q_building", keyboard: .numberPad, hint: "Blank = £250,000")
                }
                if needs("assetValue") {
                    InsField(label: "Machinery / portable asset value (£)", text: $f.assetValue, error: e("assetValue"), tag: "ins_q_asset", keyboard: .numberPad, hint: "Blank = £100,000")
                }
                if f.covers.contains("fleet") {
                    InsField(label: "Vehicles in fleet", text: $f.fleetSize, error: e("fleetSize"), tag: "ins_q_fleet", keyboard: .numberPad, hint: "1–50 · blank = 1")
                }

                InsSectionTitle(text: "Cover options")
                Selector(label: "Cover limit", selectedLabel: limitLabel(Int(f.limit) ?? 2),
                         options: InsuranceEngine.LIMIT_FACTOR.keys.map { (String($0), limitLabel($0)) }, locator: "ins_q_limit") { f.limit = $0 }
                Selector(label: "Excess", selectedLabel: "£\(f.excess)",
                         options: InsuranceEngine.EXCESS_FACTOR.keys.map { (String($0), "£\($0)") }, locator: "ins_q_excess") { f.excess = $0 }
                InsField(label: "Promo code (optional)", text: $f.promo, error: e("promo"), tag: "ins_q_promo", hint: "Try WELCOME10 or EXPLEO15")
                InsField(label: "Partner code (optional)", text: $f.partnerCode, error: e("partnerCode"), tag: "ins_q_partner", hint: partnerHint)

                if parsed.errors.isEmpty {
                    let price: PriceResult = InsuranceEngine.calculate(parsed.input)
                    InsHero(tag: "ins_q_estimate") {
                        Text("Your estimate").font(AppFont.labelMedium).foregroundColor(Color.white.opacity(0.75))
                        Text(gbp(price.annual) + " / year").font(AppFont.headlineSmall).foregroundColor(.white)
                        Text("or \(gbp(price.monthly)) a month · \(price.levelLabel) cover · incl. tax & fees")
                            .font(AppFont.bodySmall).foregroundColor(Color.white.opacity(0.85))
                    }
                } else {
                    Text("Complete the form to see your price.").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }

                ErrorBanner(message: serverError)
                InsPrimaryButton(text: ref == nil ? "Save quote" : "Save changes", icon: "checkmark", tag: "ins_q_save", action: save)
            }
        }
    }
}

// MARK: - Business quote detail

struct InsQuoteDetailScreen: View {
    @ObservedObject var store: InsuranceStore
    var ref: String
    var onBack: () -> Void
    var onEdit: () -> Void
    var onApply: () -> Void
    var onPay: () -> Void
    var onOpenPolicy: (String) -> Void

    @State private var error: String? = nil
    @State private var confirmDelete: Bool = false

    var body: some View {
        if let q = store.quote(ref) {
            detail(q)
        } else {
            Color.clear.onAppear { onBack() }
        }
    }

    @ViewBuilder
    private func detail(_ q: InsQuote) -> some View {
        let price: PriceResult = store.priceOf(q)
        let partnerName: String? = store.partner(q.partnerCode ?? "")?.name
        SubScreen(title: "Quote \(q.reference)", onBack: onBack) {
            InsPage {
                InsHero {
                    HStack {
                        Text("Total for the year").font(AppFont.labelMedium).foregroundColor(Color.white.opacity(0.75))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: q.status)
                    }
                    Text(gbp(price.annual)).font(AppFont.headlineLarge).foregroundColor(.white)
                    Text("or \(gbp(price.monthly)) a month").font(AppFont.bodyMedium).foregroundColor(Color.white.opacity(0.85))
                }
                InsCard {
                    InsRow(label: "Prepared for", value: q.name)
                    InsRow(label: "Email", value: q.email)
                    if let partnerName = partnerName { InsRow(label: "Arranged by", value: partnerName) }
                    InsRow(label: q.status == "expired" ? "Expired on" : "Valid until", value: fmtDate(q.validUntil))
                    InsRow(label: "Business", value: InsuranceEngine.INDUSTRY[q.input.industry]?.label ?? "")
                    InsRow(label: "Region", value: InsuranceEngine.REGION[q.input.region]?.label ?? "")
                    InsRow(label: "Turnover · employees", value: "\(gbp0(q.input.turnover)) · \(q.input.employees)")
                    InsRow(label: "Cover level", value: price.levelLabel)
                    if price.limitApplies { InsRow(label: "Cover limit", value: limitLabel(q.input.limit)) }
                    InsRow(label: "Excess", value: "£\(q.input.excess)")
                    Text(insCovers(q.input.covers)).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }

                if let a = q.application {
                    InsCard(accent: insColor(q.status), tag: "ins_q_decision") {
                        HStack {
                            Text("Application").font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            InsPill(text: a.decision, color: insColor(q.status))
                        }
                        Text(a.reason).font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                        InsRow(label: "Trading name", value: a.tradingName)
                        InsRow(label: "Cover starts", value: fmtDate(a.startDate))
                        if let refRef = q.referralReference { InsRow(label: "Referral reference", value: refRef) }
                    }
                }

                ErrorBanner(message: error)
                statusActions(q)
                InsSecondaryButton(text: "Download quote (PDF)", icon: "doc.richtext", tag: "ins_q_pdf") {
                    error = nil
                    insRunDoc(onError: { error = $0 }) { InsuranceDocs.businessQuote(q, price, partnerName) }
                }

                if q.status == "quoted" && price.limitApplies {
                    InsCard {
                        Text("Compare cover limits").font(AppFont.titleMedium).fontWeight(.bold).foregroundColor(InsColors.ink)
                        ForEach(price.options, id: \.limit) { o in
                            let current: Bool = o.limit == q.input.limit
                            HStack {
                                Text(limitLabel(o.limit) + (current ? "  (current)" : ""))
                                    .font(AppFont.bodyMedium).fontWeight(current ? .bold : .regular).foregroundColor(InsColors.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(gbp(o.annual))/yr").font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                                Button("Switch") {
                                    error = nil
                                    do { _ = try store.amendQuote(ref, o.limit, q.input.excess) } catch { self.error = errMsg(error) }
                                }
                                .font(AppFont.labelLarge)
                                .foregroundColor(current ? InsColors.muted : InsColors.accent)
                                .disabled(current)
                                .accessibilityIdentifier("ins_q_limit_\(o.limit)")
                            }
                        }
                    }
                }

                InsPriceBreakdown(p: price)
                if q.status != "purchased" {
                    InsDangerButton(text: "Delete quote", tag: "ins_q_delete") { confirmDelete = true }
                }
            }
        }
        .insConfirm(isPresented: $confirmDelete, title: "Delete quote?", text: "Quote \(q.reference) will be removed from this device.", confirmLabel: "Delete") {
            confirmDelete = false
            do { try store.deleteQuote(ref); onBack() } catch { self.error = errMsg(error) }
        }
    }

    @ViewBuilder
    private func statusActions(_ q: InsQuote) -> some View {
        switch q.status {
        case "quoted":
            InsPrimaryButton(text: "Apply for cover", icon: "checkmark.shield", tag: "ins_q_apply", action: onApply)
            InsSecondaryButton(text: "Edit quote", icon: "pencil", tag: "ins_q_edit", action: onEdit)
        case "accepted":
            InsPrimaryButton(text: "Pay & get covered", icon: "creditcard", tag: "ins_q_pay", action: onPay)
            InsSecondaryButton(text: "Update application", icon: "pencil", tag: "ins_q_apply", action: onApply)
        case "declined":
            InsSecondaryButton(text: "Update application", icon: "pencil", tag: "ins_q_apply", action: onApply)
        case "referred":
            Text("Your application is with an underwriter. In this demo you can simulate their approval:")
                .font(AppFont.bodySmall).foregroundColor(InsColors.muted)
            InsSecondaryButton(text: "Simulate underwriter approval", icon: "testtube.2", tag: "ins_q_approve") {
                error = nil
                do { _ = try store.approveReferral(ref) } catch { self.error = errMsg(error) }
            }
        case "purchased":
            if let number = q.policyNumber {
                InsPrimaryButton(text: "View policy \(number)", icon: "checkmark.shield", tag: "ins_q_view_policy") { onOpenPolicy(number) }
            }
        default:
            EmptyView()
        }
    }
}

// MARK: - Apply

struct InsApplyScreen: View {
    @ObservedObject var store: InsuranceStore
    var ref: String
    var onBack: () -> Void
    var onDone: () -> Void

    @State private var f: ApplyFormData
    @State private var errors: [String: String] = [:]
    @State private var serverError: String? = nil

    init(store: InsuranceStore, ref: String, onBack: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.store = store
        self.ref = ref
        self.onBack = onBack
        self.onDone = onDone
        var initial = ApplyFormData()
        if let a = store.quote(ref)?.application {
            let today: String = TimeKit.today()
            initial = ApplyFormData(
                tradingName: a.tradingName, addressLine1: a.addressLine1, city: a.city, postcode: a.postcode, phone: a.phone,
                tradingSince: String(a.tradingSince), startDate: a.startDate > today ? a.startDate : today,
                claimsCount: String(a.claimsCount), claimsValue: String(KMath.toLong(a.claimsValue)),
                adverseHistory: a.adverseHistory, declaration: false
            )
        }
        _f = State(initialValue: initial)
    }

    private func submit() {
        serverError = nil
        errors = [:]
        do {
            _ = try store.applyForCover(ref, f)
            onDone()
        } catch let ex as InsuranceException {
            errors = ex.errors
            serverError = ex.errors.isEmpty ? ex.message : nil
        } catch {
            serverError = errMsg(error)
        }
    }

    var body: some View {
        let q: InsQuote? = store.quote(ref)
        let summary: String = "Quote \(ref) · " + (q.map { gbp(store.priceOf($0).annual) } ?? "") + " / year"
        SubScreen(title: "Apply for cover", onBack: onBack) {
            InsPage {
                Text(summary).font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                InsField(label: "Trading name", text: $f.tradingName, error: errors["tradingName"], tag: "ins_a_trading")
                InsField(label: "Address line 1", text: $f.addressLine1, error: errors["addressLine1"], tag: "ins_a_address")
                InsField(label: "Town / city", text: $f.city, error: errors["city"], tag: "ins_a_city")
                InsField(label: "Postcode", text: $f.postcode, error: errors["postcode"], tag: "ins_a_postcode")
                InsField(label: "Phone", text: $f.phone, error: errors["phone"], tag: "ins_a_phone", keyboard: .phonePad)
                InsField(label: "Year you started trading", text: $f.tradingSince, error: errors["tradingSince"], tag: "ins_a_since", keyboard: .numberPad)
                InsField(label: "Cover start date", text: $f.startDate, error: errors["startDate"], tag: "ins_a_start", hint: "YYYY-MM-DD, within the next 60 days")
                InsSectionTitle(text: "Claims history (last 5 years)")
                InsField(label: "Number of claims", text: $f.claimsCount, error: errors["claimsCount"], tag: "ins_a_claims", keyboard: .numberPad)
                InsField(label: "Total value of claims (£)", text: $f.claimsValue, error: errors["claimsValue"], tag: "ins_a_claims_value", keyboard: .numberPad)
                HStack {
                    Text("Any bankruptcy, CCJ or fraud history?").font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Toggle("", isOn: $f.adverseHistory)
                        .labelsHidden()
                        .tint(InsColors.accent)
                        .accessibilityIdentifier("ins_a_adverse")
                }
                Button { f.declaration.toggle() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: f.declaration ? "checkmark.square.fill" : "square")
                            .font(.system(size: 22))
                            .foregroundColor(f.declaration ? InsColors.accent : InsColors.muted)
                        Text("I confirm the information above is true and complete.").font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ins_a_declaration")
                InsFieldError(message: errors["declaration"])
                ErrorBanner(message: serverError)
                InsPrimaryButton(text: "Submit application", icon: "checkmark", tag: "ins_a_submit", action: submit)
            }
        }
    }
}

// MARK: - Pay

struct InsPayScreen: View {
    @ObservedObject var store: InsuranceStore
    var ref: String
    var onBack: () -> Void
    var onPaid: (String) -> Void

    @State private var f: PayFormData = PayFormData()
    @State private var errors: [String: String] = [:]
    @State private var serverError: String? = nil

    private var frequencyIndex: Binding<Int> {
        Binding<Int>(
            get: { f.frequency == "annual" ? 0 : 1 },
            set: { (i: Int) in f.frequency = i == 0 ? "annual" : "monthly" }
        )
    }

    private func submit() {
        serverError = nil
        errors = [:]
        do {
            let policy: InsPolicy = try store.pay(ref, f)
            onPaid(policy.policyNumber)
        } catch let ex as InsuranceException {
            errors = ex.errors
            serverError = ex.errors.isEmpty ? ex.message : nil
        } catch {
            serverError = errMsg(error)
        }
    }

    var body: some View {
        let price: PriceResult? = store.quote(ref).map { store.priceOf($0) }
        SubScreen(title: "Payment", onBack: onBack) {
            InsPage {
                if let price = price {
                    SegmentedTabs(options: ["Annual \(gbp(price.annual))", "Monthly \(gbp(price.monthly))"], selected: frequencyIndex)
                    if f.frequency == "annual" {
                        Text("Pay once and save \(gbp(price.saving)) versus monthly.").font(AppFont.bodySmall).foregroundColor(InsColors.green)
                    }
                }
                InsField(label: "Name on card", text: $f.cardName, error: errors["cardName"], tag: "ins_p_name")
                InsField(label: "Card number", text: $f.cardNumber, error: errors["cardNumber"], tag: "ins_p_number", keyboard: .numberPad, hint: "Test: 4242 4242 4242 4242")
                InsField(label: "Expiry (MM/YY)", text: $f.expiry, error: errors["expiry"], tag: "ins_p_expiry")
                InsField(label: "CVC", text: $f.cvc, error: errors["cvc"], tag: "ins_p_cvc", keyboard: .numberPad, secure: true)
                ErrorBanner(message: serverError, title: "Payment failed")
                InsPrimaryButton(text: "Pay now", icon: "creditcard", tag: "ins_p_submit", action: submit)
                Text("Simulated payment — nothing is charged and no card data is stored.").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
            }
        }
    }
}

// MARK: - Business policy detail

struct InsPolicyDetailScreen: View {
    @ObservedObject var store: InsuranceStore
    var number: String
    var onBack: () -> Void
    var onClaim: () -> Void
    var onOpenClaim: (String) -> Void

    @State private var editing: Bool = false
    @State private var editName: String = ""
    @State private var editAddress: String = ""
    @State private var editErrors: [String: String] = [:]
    @State private var docs: Bool = false
    @State private var confirmCancel: Bool = false
    @State private var confirmDelete: Bool = false
    @State private var error: String? = nil

    var body: some View {
        if let p = store.policy(number) {
            detail(p)
        } else {
            Color.clear.onAppear { onBack() }
        }
    }

    private func pick(_ p: InsPolicy, _ price: PriceResult, _ state: String, _ kind: String) {
        docs = false
        error = nil
        insRunDoc(onError: { error = $0 }) { InsuranceDocs.businessPolicy(p, price, state, kind) }
    }

    private func saveEdit() {
        do {
            _ = try store.updatePolicyDetails(number, editName, editAddress)
            editing = false
        } catch let ex as InsuranceException {
            editErrors = ex.errors
        } catch {
            self.error = errMsg(error)
            editing = false
        }
    }

    @ViewBuilder
    private func detail(_ p: InsPolicy) -> some View {
        let state: String = store.policyState(p)
        let price: PriceResult = store.priceOf(p)
        let claims: [InsClaim] = store.claimsFor(p.policyNumber)
        SubScreen(title: "Policy \(p.policyNumber)", onBack: onBack) {
            InsPage {
                InsHero {
                    HStack {
                        Text(p.tradingName).font(AppFont.titleLarge).foregroundColor(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: state)
                    }
                    Text("\(fmtDate(p.startDate)) – \(fmtDate(p.endDate))").font(AppFont.bodyMedium).foregroundColor(Color.white.opacity(0.85))
                }
                if let r = p.refund {
                    InsBanner(
                        text: "Cancelled. Refund of \(gbp(r.amount)) " + (r.freeLook ? "(free-look period, no fee)." : "(pro-rata, less \(gbp(r.fee)) fee)."),
                        color: InsColors.coral, icon: "info.circle.fill"
                    )
                }
                InsCard {
                    InsRow(label: "Policyholder", value: p.name)
                    InsRow(label: "Email", value: p.email)
                    InsRow(label: "Address", value: p.address)
                    InsRow(label: "Paid", value: "\(gbp(p.amountPaid)) (\(p.paymentFrequency))")
                    InsRow(label: "Card", value: "•••• \(p.cardLast4)")
                    InsRow(label: "Cover level", value: price.levelLabel)
                    if price.limitApplies { InsRow(label: "Cover limit", value: limitLabel(p.input.limit)) }
                    InsRow(label: "Excess", value: "£\(p.input.excess)")
                    if let partner = store.partner(p.partnerCode ?? "") { InsRow(label: "Arranged by", value: partner.name) }
                    Text(insCovers(p.input.covers)).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }
                ErrorBanner(message: error)

                if state == "active" || state == "upcoming" {
                    InsPrimaryButton(text: "Make a claim", icon: "exclamationmark.triangle", tag: "ins_pol_claim", action: onClaim)
                }
                InsSecondaryButton(text: "Documents (PDF)", icon: "doc.richtext", tag: "ins_pol_docs") { docs = true }
                InsSecondaryButton(text: "Edit business details", icon: "pencil", tag: "ins_pol_edit") {
                    editName = p.tradingName
                    editAddress = p.address
                    editErrors = [:]
                    editing = true
                }

                InsCard {
                    Text("Claims (\(claims.count))").font(AppFont.titleMedium).fontWeight(.bold).foregroundColor(InsColors.ink)
                    if claims.isEmpty {
                        Text("No claims on this policy.").font(AppFont.bodySmall).foregroundColor(InsColors.ink)
                    }
                    ForEach(claims, id: \.reference) { c in
                        Button { onOpenClaim(c.reference) } label: {
                            HStack {
                                Text("\(c.reference) · \(InsuranceEngine.coverLabel(c.type))").font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                InsStatus(status: c.status)
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ins_pol_claim_\(c.reference)")
                    }
                }
                InsPriceBreakdown(p: price)
                if !p.cancelled && state != "expired" {
                    InsSecondaryButton(text: "Cancel policy", icon: "info.circle", tag: "ins_pol_cancel") { confirmCancel = true }
                }
                InsDangerButton(text: "Delete policy", tag: "ins_pol_delete") { confirmDelete = true }
            }
        }
        .insDocsDialog(isPresented: $docs) { kind in pick(p, price, state, kind) }
        .insDialog(isPresented: $editing, title: "Edit business details") {
            InsField(label: "Trading name", text: $editName, error: editErrors["tradingName"], tag: "ins_pol_edit_name")
            InsField(label: "Address", text: $editAddress, error: editErrors["address"], tag: "ins_pol_edit_address", minLines: 2)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { editing = false }
                    .font(AppFont.labelLarge).foregroundColor(InsColors.accent)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .accessibilityIdentifier("ins_pol_edit_cancel")
                Button("Save", action: saveEdit)
                    .font(AppFont.labelLarge).foregroundColor(InsColors.accent)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .accessibilityIdentifier("ins_pol_edit_save")
            }
        }
        .insConfirm(
            isPresented: $confirmCancel, title: "Cancel policy?",
            text: "Within 15 days of issue (or before the start date) you get a full refund. After that the refund is pro-rata for the unused period, less a £25 fee. Any partner commission is reversed.",
            confirmLabel: "Cancel policy"
        ) {
            confirmCancel = false
            do { _ = try store.cancelPolicy(number) } catch { self.error = errMsg(error) }
        }
        .insConfirm(
            isPresented: $confirmDelete, title: "Delete policy?",
            text: "This removes \(p.policyNumber) and its \(claims.count) claim(s) from this device. The quote becomes available to buy again.",
            confirmLabel: "Delete"
        ) {
            confirmDelete = false
            store.deletePolicy(number)
            onBack()
        }
    }
}
