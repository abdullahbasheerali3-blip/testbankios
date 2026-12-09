import SwiftUI

// Card detail: reveal, spend, lifecycle, controls, limits, purchase simulator, history (port of Android CardDetail).

enum CardDialog: Equatable {
    case activate, pin, lost, cancel, replace
}

struct CardDetailView: View {
    let card: BankCard
    let accounts: [Account]
    /// Bumped by the parent after every store mutation so this view re-reads the stores.
    let version: Int
    let error: String?
    var onChanged: () -> Void
    var onToggleFreeze: () -> Void
    var onOpen: (String) -> Void
    var onGone: () -> Void

    @State private var revealed = false
    @State private var apiToday: Int64 = 0
    @State private var apiMonth: Int64 = 0
    @State private var message: String? = nil
    @State private var dialog: CardDialog? = nil

    private var store: CardStore { Services.shared.cards }
    private var status: String { card.status.lowercased() }
    private var currency: String { accounts.first(where: { $0.id == card.accountId })?.currency ?? "EUR" }
    private var isLocal: Bool { store.isLocal(cardId: card.id) }

    var body: some View {
        let settings: CardSettings = store.settings(cardId: card.id)
        let spentToday: Int64 = apiToday + store.spent(cardId: card.id, from: CardsKit.startOfDay())
        let spentMonth: Int64 = apiMonth + store.spent(cardId: card.id, from: CardsKit.startOfMonth())
        let _ = version

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ErrorBanner(message: error)
                BankCardVisual(card: card, brand: store.brand(of: card), index: 0, details: revealed ? store.details(card) : nil)

                if status != "cancelled" {
                    SecondaryButton(
                        text: revealed ? tr("card_hide_details") : tr("card_show_details"),
                        icon: revealed ? "eye.slash" : "eye"
                    ) {
                        if revealed {
                            revealed = false
                        } else {
                            Task { @MainActor in
                                await requestApproval { revealed = true }
                            }
                        }
                    }
                    .testTag(Chaos.locator("card_reveal"))
                }
                SuccessBanner(message: message)

                SectionCard(title: tr("card_spending"), icon: "banknote") {
                    CardSpendBar(label: tr("card_spent_today"), spent: spentToday, limit: settings.dailyLimitMinor, currency: currency)
                    CardSpendBar(label: tr("card_spent_month"), spent: spentMonth, limit: settings.monthlyLimitMinor, currency: currency)
                }

                lifecycleSection(settings)

                if status != "cancelled" {
                    controlsSection(settings)
                    CardLimitsSection(
                        card: card,
                        currency: currency,
                        dailyMinor: settings.dailyLimitMinor,
                        monthlyMinor: settings.monthlyLimitMinor,
                        onSaved: {
                            message = tr("card_limits_saved")
                            onChanged()
                        }
                    )
                    .id("\(card.id)-\(settings.dailyLimitMinor)-\(settings.monthlyLimitMinor)")
                    CardPurchaseSimulator(
                        card: card,
                        status: status,
                        currency: currency,
                        spentToday: spentToday,
                        spentMonth: spentMonth,
                        onChanged: onChanged
                    )
                }

                historySection(settings)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
        .task(id: revealed) {
            // Auto-hide the revealed details after a short time.
            if revealed {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                if !Task.isCancelled { revealed = false }
            }
        }
        .task(id: card.id) { await loadApiSpend() }
        .sheet(isPresented: Binding(
            get: { dialog == .activate || dialog == .pin },
            set: { if !$0 && (dialog == .activate || dialog == .pin) { dialog = nil } }
        )) {
            pinSheet(settings)
        }
        .alert(alertTitle, isPresented: Binding(
            get: { dialog == .lost || dialog == .cancel || dialog == .replace },
            set: { if !$0 && (dialog == .lost || dialog == .cancel || dialog == .replace) { dialog = nil } }
        )) {
            alertActions
        } message: {
            Text(alertBody)
        }
    }

    // MARK: spend that already happened on the linked account (server data)

    private func loadApiSpend() async {
        if isLocal { return }
        let result = await apiCall { try await ApiClient.shared.transactions(accountId: card.accountId, page: 1, pageSize: 200) }
        guard case .success(let page) = result else { return }
        let dayStart: Date = CardsKit.startOfDay()
        let monthStart: Date = CardsKit.startOfMonth()
        let spend: [Transaction] = page.items.filter { $0.amountMinor < 0 && CardsKit.spendCategories.contains($0.category) }
        func at(_ t: Transaction) -> Date { TimeKit.parseInstant(t.bookedAt) ?? Date(timeIntervalSince1970: 0) }
        apiToday = spend.filter { at($0) >= dayStart }.reduce(Int64(0)) { $0 - $1.amountMinor }
        apiMonth = spend.filter { at($0) >= monthStart }.reduce(Int64(0)) { $0 - $1.amountMinor }
    }

    // MARK: lifecycle

    @ViewBuilder
    private func lifecycleSection(_ settings: CardSettings) -> some View {
        SectionCard(title: tr("card_lifecycle"), icon: "creditcard") {
            if status == "inactive" {
                SecondaryButton(text: tr("card_activate"), icon: "shield.fill") { dialog = .activate }
                    .testTag(Chaos.locator("card_activate"))
            } else if status == "active" {
                SecondaryButton(text: tr("freeze"), icon: "snowflake") { onToggleFreeze() }
            } else if status == "frozen" {
                PrimaryButton(text: tr("unfreeze"), icon: "lock.open.fill") { onToggleFreeze() }
            }
            if status == "active" || status == "frozen" {
                SecondaryButton(text: settings.pinHash == nil ? tr("card_set_pin") : tr("card_change_pin"), icon: "key.fill") { dialog = .pin }
                SecondaryButton(text: tr("card_replace"), icon: "arrow.clockwise") { dialog = .replace }
            }
            if status == "active" || status == "frozen" || status == "inactive" {
                SecondaryButton(text: tr("card_report_lost"), icon: "exclamationmark.triangle") { dialog = .lost }
                    .testTag(Chaos.locator("card_report_lost"))
            }
            if status == "blocked" {
                PrimaryButton(text: tr("card_order_replacement"), icon: "arrow.clockwise") { dialog = .replace }
            }
            if status != "cancelled" {
                SecondaryButton(text: tr("card_cancel"), icon: "nosign") { dialog = .cancel }
                    .testTag(Chaos.locator("card_cancel"))
            } else if isLocal {
                SecondaryButton(text: tr("card_remove"), icon: "trash") {
                    store.removeLocalCard(id: card.id)
                    onChanged()
                    onGone()
                }
            }
        }
    }

    // MARK: controls

    @ViewBuilder
    private func controlsSection(_ settings: CardSettings) -> some View {
        SectionCard(title: tr("card_controls"), icon: "shield.fill") {
            controlRow(key: "online", icon: "cart", value: settings.online,
                       label: tr("ctl_online"), desc: tr("ctl_online_desc")) { (s: inout CardSettings, on: Bool) in s.online = on }
            divider
            controlRow(key: "contactless", icon: "wifi", value: settings.contactless,
                       label: tr("ctl_contactless"), desc: tr("ctl_contactless_desc")) { (s: inout CardSettings, on: Bool) in s.contactless = on }
            divider
            controlRow(key: "atm", icon: "banknote", value: settings.atm,
                       label: tr("ctl_atm"), desc: tr("ctl_atm_desc")) { (s: inout CardSettings, on: Bool) in s.atm = on }
            divider
            controlRow(key: "international", icon: "globe", value: settings.international,
                       label: tr("ctl_international"), desc: tr("ctl_international_desc")) { (s: inout CardSettings, on: Bool) in s.international = on }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.outlineVariant).frame(height: 1)
    }

    private func controlRow(key: String, icon: String, value: Bool, label: String, desc: String,
                            apply: @escaping (inout CardSettings, Bool) -> Void) -> some View {
        let binding = Binding<Bool>(
            get: { value },
            set: { on in
                var s: CardSettings = store.settings(cardId: card.id)
                apply(&s, on)
                store.saveSettings(s)
                store.logEvent(cardId: card.id, code: "control", arg: "\(key):\(on ? 1 : 0)")
                CardsKit.notify("nf_card_control_title",
                                tr(on ? "nf_card_control_on" : "nf_card_control_off", CardsKit.controlLabel(key), CardsKit.cardName(card)))
                onChanged()
            }
        )
        return HStack(spacing: 12) {
            IconBadge(systemName: icon, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                Text(desc).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: binding)
                .labelsHidden()
                .accessibilityIdentifier(Chaos.locator("card_ctl_\(key)"))
        }
    }

    // MARK: history

    @ViewBuilder
    private func historySection(_ settings: CardSettings) -> some View {
        let purchases: [CardPurchase] = Array(store.purchases(cardId: card.id).prefix(6))
        let events: [CardEvent] = Array(settings.events.prefix(6))
        if !purchases.isEmpty || !events.isEmpty {
            SectionCard(title: tr("card_history"), icon: "clock.arrow.circlepath") {
                ForEach(purchases) { p in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.merchant).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                            Text(purchaseSubtitle(p)).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
                        }
                        Spacer(minLength: 8)
                        Text(formatMinor(p.amountMinor, p.currency))
                            .font(AppFont.titleSmall)
                            .foregroundColor(p.approved ? Theme.onSurface : Theme.error)
                    }
                }
                if !purchases.isEmpty && !events.isEmpty { divider }
                ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                    HStack {
                        Text(CardsKit.eventLabel(e.code, e.arg)).font(AppFont.bodyMedium).foregroundColor(Theme.onSurface)
                        Spacer(minLength: 8)
                        Text(CardsKit.relativeTime(e.at)).font(AppFont.labelSmall).foregroundColor(Theme.onSurfaceVariant)
                    }
                }
            }
        }
    }

    private func purchaseSubtitle(_ p: CardPurchase) -> String {
        var text: String = CardsKit.channelLabel(p.channel) + " · " + CardsKit.relativeTime(p.at)
        if !p.approved { text += " · " + CardsKit.declineLabel(p.reason) }
        return text
    }

    // MARK: dialogs

    private var alertTitle: String {
        if dialog == .lost { return tr("card_lost_title") }
        if dialog == .cancel { return tr("card_cancel_title") }
        if dialog == .replace { return tr("card_replace_title") }
        return ""
    }

    private var alertBody: String {
        if dialog == .lost { return tr("card_lost_body") }
        if dialog == .cancel { return tr("card_cancel_body") }
        if dialog == .replace { return tr("card_replace_body") }
        return ""
    }

    @ViewBuilder
    private var alertActions: some View {
        if dialog == .lost {
            Button(tr("card_report_lost"), role: .destructive) { confirm(.lost) }
        } else if dialog == .cancel {
            Button(tr("card_cancel"), role: .destructive) { confirm(.cancel) }
        } else if dialog == .replace {
            Button(tr("card_replace")) { confirm(.replace) }
        }
        Button(tr("cancel"), role: .cancel) {}
    }

    /// Runs the confirmed action behind the configured approval method (none / biometric / device / MPIN).
    private func confirm(_ which: CardDialog) {
        dialog = nil
        Task { @MainActor in
            if Services.shared.settings.approvalMethod != "none" {
                // let the alert finish dismissing before an MPIN prompt is presented
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            await requestApproval { apply(which) }
        }
    }

    private func apply(_ which: CardDialog) {
        let name: String = CardsKit.cardName(card)
        switch which {
        case .lost:
            CardsKit.setStatus(store, card, "blocked")
            store.logEvent(cardId: card.id, code: "blocked")
            addInbox("security", tr("nf_card_blocked_title"), tr("nf_card_blocked_body", name))
            onChanged()
        case .cancel:
            CardsKit.setStatus(store, card, "cancelled")
            store.logEvent(cardId: card.id, code: "cancelled")
            CardsKit.notify("nf_card_cancelled_title", tr("nf_card_cancelled_body", name))
            onChanged()
        case .replace:
            replaceCard(cancelOld: status != "blocked")
        default:
            break
        }
    }

    private func replaceCard(cancelOld: Bool) {
        let old: BankCard = card
        let oldSettings: CardSettings = store.settings(cardId: old.id)
        let id: String = CardsKit.newLocalId()
        let brand: String = store.brand(of: old)
        let newCard = LocalCard(
            id: id, accountId: old.accountId, holderName: old.holderName, brand: brand, type: old.type,
            form: "physical", pan: CardStore.generatePan(brand: brand), cvv: CardStore.generateCvv(), expiry: CardStore.newExpiry(),
            status: "inactive", createdAt: TimeKit.nowInstant(), replacesId: old.id
        )
        var newSettings: CardSettings = oldSettings
        newSettings.cardId = id
        newSettings.statusOverride = nil
        newSettings.pinHash = nil
        newSettings.events = []
        store.addLocalCard(newCard, settings: newSettings)
        store.logEvent(cardId: id, code: "created")
        store.logEvent(cardId: id, code: "replacement")
        if cancelOld {
            CardsKit.setStatus(store, old, "cancelled")
            store.logEvent(cardId: old.id, code: "replaced")
        }
        CardsKit.notify("nf_card_replaced_title", tr("nf_card_replaced_body", CardsKit.cardName(old)))
        onChanged()
        onOpen(id)
    }

    // MARK: PIN (activate / set / change)

    private func pinSheet(_ settings: CardSettings) -> some View {
        let activating: Bool = dialog == .activate
        let title: String = activating ? tr("card_activate") : (settings.pinHash == nil ? tr("card_set_pin") : tr("card_change_pin"))
        return CardPinSheet(
            title: title,
            askLast4: activating,
            askCurrent: !activating && settings.pinHash != nil,
            onDismiss: { dialog = nil },
            onSubmit: { (last4Digits: String, current: String, pin: String, confirm: String) -> String? in
                submitPin(activating: activating, last4Digits: last4Digits, current: current, pin: pin, confirm: confirm)
            }
        )
    }

    /// Returns an error message, or nil on success (the sheet then closes).
    private func submitPin(activating: Bool, last4Digits: String, current: String, pin: String, confirm: String) -> String? {
        let s: CardSettings = store.settings(cardId: card.id)
        if activating && last4Digits != CardsKit.last4(card) { return tr("pin_last4_wrong") }
        if !activating, let hash = s.pinHash, store.hashPin(current, cardId: card.id) != hash { return tr("pin_current_wrong") }
        if pin.count != 4 { return tr("pin_invalid") }
        if pin != confirm { return tr("pin_mismatch") }

        var updated: CardSettings = s
        updated.pinHash = store.hashPin(pin, cardId: card.id)
        store.saveSettings(updated)
        store.logEvent(cardId: card.id, code: "pin_set")
        let name: String = CardsKit.cardName(card)
        if activating {
            CardsKit.setStatus(store, card, "active")
            store.logEvent(cardId: card.id, code: "activated")
            CardsKit.notify("nf_card_activated_title", tr("nf_card_activated_body", name))
            message = tr("card_activated")
        } else {
            CardsKit.notify("nf_card_pin_title", tr("nf_card_pin_body", name))
            message = tr("card_pin_saved")
        }
        dialog = nil
        onChanged()
        return nil
    }
}

// MARK: - Spend bar

struct CardSpendBar: View {
    let label: String
    let spent: Int64
    let limit: Int64
    let currency: String

    var body: some View {
        let ratio: Double = limit <= 0 ? 0 : min(max(Double(spent) / Double(limit), 0), 1)
        let color: Color = spent >= limit ? Theme.error : (ratio >= 0.8 ? Brand.amber : Theme.primary)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(AppFont.labelLarge).foregroundColor(Theme.onSurface)
                Spacer(minLength: 8)
                Text("\(formatMinor(spent, currency)) / \(formatMinor(limit, currency))")
                    .font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surfaceHigh)
                    Capsule().fill(color).frame(width: geo.size.width * CGFloat(ratio))
                }
            }
            .frame(height: 10)
            Text(tr("card_remaining", formatMinor(max(limit - spent, 0), currency)))
                .font(AppFont.labelSmall).foregroundColor(Theme.onSurfaceVariant)
        }
    }
}

// MARK: - Limits

struct CardLimitsSection: View {
    let card: BankCard
    let currency: String
    var onSaved: () -> Void

    @State private var daily: String
    @State private var monthly: String
    @State private var limitError: String? = nil

    init(card: BankCard, currency: String, dailyMinor: Int64, monthlyMinor: Int64, onSaved: @escaping () -> Void) {
        self.card = card
        self.currency = currency
        self.onSaved = onSaved
        _daily = State(initialValue: CardsKit.limitText(dailyMinor))
        _monthly = State(initialValue: CardsKit.limitText(monthlyMinor))
    }

    var body: some View {
        SectionCard(title: tr("card_limits"), icon: "banknote") {
            AppTextField(label: "\(tr("card_daily_limit")) (\(currency))", text: $daily,
                         locator: Chaos.locator("card_limit_daily"), keyboard: .decimalPad)
                .onChange(of: daily) { _ in limitError = nil }
            AppTextField(label: "\(tr("card_monthly_limit")) (\(currency))", text: $monthly,
                         locator: Chaos.locator("card_limit_monthly"), keyboard: .decimalPad)
                .onChange(of: monthly) { _ in limitError = nil }
            ErrorBanner(message: limitError, title: tr("card_limit_invalid_title"))
            PrimaryButton(text: tr("card_save_limits")) { save() }
                .testTag(Chaos.locator("card_limit_save"))
        }
    }

    private func save() {
        let d: Int64? = CardsKit.parseMinor(daily)
        let m: Int64? = CardsKit.parseMinor(monthly)
        guard let dailyMinor = d, let monthlyMinor = m else {
            limitError = tr("card_limit_invalid")
            return
        }
        if dailyMinor > monthlyMinor {
            limitError = tr("card_limit_daily_gt_monthly")
            return
        }
        if monthlyMinor > CardsKit.maxMonthlyLimit {
            limitError = tr("card_limit_too_high")
            return
        }
        limitError = nil
        let cardRef: BankCard = card
        let saved: () -> Void = onSaved
        Task { @MainActor in
            await requestApproval {
                let store: CardStore = Services.shared.cards
                var s: CardSettings = store.settings(cardId: cardRef.id)
                s.dailyLimitMinor = dailyMinor
                s.monthlyLimitMinor = monthlyMinor
                store.saveSettings(s)
                store.logEvent(cardId: cardRef.id, code: "limits")
                CardsKit.notify("nf_card_limits_title", tr("nf_card_limits_body", CardsKit.cardName(cardRef)))
                saved()
            }
        }
    }
}

// MARK: - Purchase simulator

private struct SimResult {
    var ok: Bool
    var text: String
}

struct CardPurchaseSimulator: View {
    let card: BankCard
    let status: String
    let currency: String
    let spentToday: Int64
    let spentMonth: Int64
    var onChanged: () -> Void

    @State private var merchantKey: String = "coffee"
    @State private var channel: String = "pos"
    @State private var amount: String = "25"
    @State private var result: SimResult? = nil
    @State private var amountError: String? = nil

    private var merchant: CardMerchant {
        CardsKit.merchants.first(where: { $0.key == merchantKey }) ?? CardsKit.merchants[0]
    }

    var body: some View {
        SectionCard(title: tr("card_simulate"), icon: "cart") {
            Text(tr("card_simulate_desc")).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            Selector(
                label: tr("card_merchant"),
                selectedLabel: tr(merchant.nameKey),
                options: CardsKit.merchants.map { ($0.key, tr($0.nameKey)) },
                locator: Chaos.locator("card_sim_merchant"),
                onSelected: { merchantKey = $0 }
            )
            Selector(
                label: tr("card_channel"),
                selectedLabel: CardsKit.channelLabel(channel),
                options: ["pos", "contactless", "online", "atm"].map { ($0, CardsKit.channelLabel($0)) },
                locator: Chaos.locator("card_sim_channel"),
                onSelected: { channel = $0 }
            )
            AppTextField(label: "\(tr("amount")) (\(currency))", text: $amount,
                         locator: Chaos.locator("card_sim_amount"), keyboard: .decimalPad)
                .onChange(of: amount) { _ in amountError = nil }
            ErrorBanner(message: amountError, title: tr("card_limit_invalid_title"))
            if let r = result {
                if r.ok {
                    SuccessBanner(message: r.text)
                } else {
                    ErrorBanner(message: r.text, title: tr("card_declined"))
                }
            }
            PrimaryButton(text: tr("card_simulate_pay")) { pay() }
                .testTag(Chaos.locator("card_sim_pay"))
        }
    }

    private func pay() {
        guard let minor = CardsKit.parseMinor(amount) else {
            amountError = tr("card_limit_invalid")
            return
        }
        let m: CardMerchant = merchant
        let store: CardStore = Services.shared.cards
        let settings: CardSettings = store.settings(cardId: card.id)

        var decline: String? = nil
        if status != "active" {
            decline = "not_active"
        } else if channel == "online" && !settings.online {
            decline = "online_off"
        } else if channel == "contactless" && !settings.contactless {
            decline = "contactless_off"
        } else if channel == "atm" && !settings.atm {
            decline = "atm_off"
        } else if m.international && !settings.international {
            decline = "international_off"
        } else if spentToday + minor > settings.dailyLimitMinor {
            decline = "daily_limit"
        } else if spentMonth + minor > settings.monthlyLimitMinor {
            decline = "monthly_limit"
        }

        let merchantName: String = tr(m.nameKey)
        let purchase = CardPurchase(
            id: "pur_\(TimeKit.nanoTime())", cardId: card.id, at: TimeKit.nowInstant(), merchant: merchantName,
            amountMinor: minor, currency: currency, channel: channel, approved: decline == nil, reason: decline ?? ""
        )
        store.addPurchase(purchase)

        let amountText: String = formatMinor(minor, currency)
        if let reason = decline {
            let label: String = CardsKit.declineLabel(reason)
            result = SimResult(ok: false, text: label)
            addInbox("card", tr("nf_purchase_declined_title"), tr("nf_purchase_declined_body", amountText, merchantName, label))
        } else {
            result = SimResult(ok: true, text: tr("card_approved_msg", amountText, merchantName))
            addInbox("card", tr("nf_purchase_ok_title"), tr("nf_purchase_ok_body", amountText, merchantName, CardsKit.cardName(card)))
        }
        onChanged()
    }
}

// MARK: - PIN sheet

struct CardPinSheet: View {
    let title: String
    let askLast4: Bool
    let askCurrent: Bool
    var onDismiss: () -> Void
    /// (last4, current, pin, confirm) -> error message, or nil when accepted.
    var onSubmit: (String, String, String, String) -> String?

    @State private var last4: String = ""
    @State private var current: String = ""
    @State private var pin: String = ""
    @State private var confirm: String = ""
    @State private var error: String? = nil

    /// Only up to 4 digits are accepted; any edit clears the error.
    private func digits(_ source: Binding<String>) -> Binding<String> {
        Binding<String>(
            get: { source.wrappedValue },
            set: { newValue in
                if newValue.count <= 4 && newValue.allSatisfy({ $0.isNumber }) {
                    source.wrappedValue = newValue
                    error = nil
                }
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(AppFont.titleLarge).foregroundColor(Theme.onSurface)
                if askLast4 {
                    Text(tr("pin_activate_hint")).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
                    AppTextField(label: tr("pin_last4"), text: digits($last4),
                                 locator: Chaos.locator("card_pin_last4"), keyboard: .numberPad)
                }
                if askCurrent {
                    AppTextField(label: tr("pin_current"), text: digits($current),
                                 locator: Chaos.locator("card_pin_current"), secure: true, keyboard: .numberPad)
                }
                AppTextField(label: tr("pin_new"), text: digits($pin),
                             locator: Chaos.locator("card_pin_new"), secure: true, keyboard: .numberPad)
                AppTextField(label: tr("confirm_mpin"), text: digits($confirm),
                             locator: Chaos.locator("card_pin_confirm"), secure: true, keyboard: .numberPad)
                if let e = error {
                    Text(e).font(AppFont.bodySmall).foregroundColor(Theme.error)
                        .accessibilityIdentifier("card_pin_error")
                }
                HStack(spacing: 12) {
                    SecondaryButton(text: tr("cancel")) { onDismiss() }
                        .testTag("card_pin_cancel")
                    PrimaryButton(text: tr("save")) {
                        error = onSubmit(last4, current, pin, confirm)
                    }
                    .testTag("card_pin_save")
                }
                .padding(.top, 4)
            }
            .padding(20)
        }
        .background(Theme.background.ignoresSafeArea())
    }
}
