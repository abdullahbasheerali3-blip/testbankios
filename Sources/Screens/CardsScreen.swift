import SwiftUI

// Cards tab: list -> card detail -> add card (port of Android ui/CardsScreen.kt).

struct CardsPayload {
    var cards: [BankCard]
    var accounts: [Account]
}

struct CardsScreen: View {
    var body: some View {
        Loadable(key: "cards", load: {
            await apiCall { () async throws -> CardsPayload in
                let cards: CardPage = try await ApiClient.shared.cards()
                let accounts: AccountPage = try await ApiClient.shared.accounts(page: 1, pageSize: 100)
                return CardsPayload(cards: cards.items, accounts: accounts.items)
            }
        }) { (payload: CardsPayload) in
            CardsContent(initial: payload.cards, accounts: payload.accounts)
        }
        .background(Theme.background)
    }
}

private enum CardsRoute: Equatable {
    case list
    case add
    case card(String)
}

struct CardsContent: View {
    let accounts: [Account]
    @State private var apiCards: [BankCard]
    @State private var actionError: String? = nil
    @State private var version: Int = 0
    @State private var route: CardsRoute = .list

    init(initial: [BankCard], accounts: [Account]) {
        _apiCards = State(initialValue: initial)
        self.accounts = accounts
    }

    private var store: CardStore { Services.shared.cards }
    private var holder: String { apiCards.first?.holderName ?? "" }

    /// Server cards + cards created on this device. Local cards are shared storage, so only show those tied to
    /// one of the signed-in user's accounts.
    private var cards: [BankCard] {
        let merged: [BankCard] = store.merged(api: apiCards, holderFallback: holder)
        return merged.filter { c in
            !store.isLocal(cardId: c.id) || accounts.contains(where: { $0.id == c.accountId })
        }
    }

    var body: some View {
        switch route {
        case .list:
            listView
        case .add:
            SubScreen(title: tr("card_add_title"), onBack: { route = .list }) {
                AddCardView(
                    accounts: accounts,
                    defaultHolder: holder,
                    existingLocal: store.localCards().count,
                    onCreated: { (id: String) in
                        version += 1
                        route = .card(id)
                    }
                )
            }
        case .card(let id):
            detailView(id)
        }
    }

    // MARK: detail route

    @ViewBuilder
    private func detailView(_ id: String) -> some View {
        if let card = cards.first(where: { $0.id == id }) {
            SubScreen(title: CardsKit.cardName(card), onBack: { route = .list }) {
                CardDetailView(
                    card: card,
                    accounts: accounts,
                    version: version,
                    error: actionError,
                    onChanged: { version += 1 },
                    onToggleFreeze: { toggleFreeze(card) },
                    onOpen: { (newId: String) in route = .card(newId) },
                    onGone: { route = .list }
                )
                .id(card.id)
            }
        } else {
            Color.clear.onAppear { route = .list }
        }
    }

    // MARK: list route

    @ViewBuilder
    private var listView: some View {
        let _ = version
        let shown: [BankCard] = cards
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    ScreenHeader(title: tr("title_cards"), subtitle: tr("subtitle_cards"))
                    ErrorBanner(message: actionError)
                    SecondaryButton(text: tr("card_add"), icon: "plus") { route = .add }
                        .testTag(Chaos.locator("card_add"))
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, card in
                    VStack(spacing: 12) {
                        BankCardVisual(card: card, brand: store.brand(of: card), index: index)
                            .contentShape(Rectangle())
                            .onTapGesture { route = .card(card.id) }
                        cardActionRow(card)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func cardActionRow(_ card: BankCard) -> some View {
        let status: String = card.status.lowercased()
        let settings: CardSettings = store.settings(cardId: card.id)
        let currency: String = accounts.first(where: { $0.id == card.accountId })?.currency ?? "EUR"
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(cardTypeLabel(card.type)).font(AppFont.titleMedium).foregroundColor(Theme.onSurface)
                Text(tr("linked_account", card.accountId)).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
                Text(tr("card_limits_short", formatMinor(settings.dailyLimitMinor, currency)))
                    .font(AppFont.labelSmall).foregroundColor(Theme.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            if status == "active" {
                SecondaryButton(text: tr("freeze"), icon: "snowflake", fullWidth: false) { toggleFreeze(card) }
                    .frame(height: 44)
                    .testTag(Chaos.locator("card_freeze_\(card.id)"))
            } else if status == "frozen" {
                PrimaryButton(text: tr("unfreeze"), icon: "lock.open.fill", fullWidth: false) { toggleFreeze(card) }
                    .frame(height: 44)
                    .testTag(Chaos.locator("card_unfreeze_\(card.id)"))
            } else {
                SecondaryButton(text: tr("card_manage"), fullWidth: false) { route = .card(card.id) }
                    .frame(height: 44)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }

    // MARK: freeze / unfreeze

    private func toggleFreeze(_ card: BankCard) {
        Task { @MainActor in
            await requestApproval {
                Task { @MainActor in
                    actionError = nil
                    let freezing: Bool = card.status.lowercased() == "active"
                    let titleKey: String = freezing ? "nf_card_frozen_title" : "nf_card_unfrozen_title"
                    let bodyKey: String = freezing ? "nf_card_frozen_body" : "nf_card_unfrozen_body"
                    let event: String = freezing ? "frozen" : "unfrozen"
                    let cardId: String = card.id
                    if store.isLocal(cardId: cardId) {
                        CardsKit.setStatus(store, card, freezing ? "frozen" : "active")
                        store.logEvent(cardId: cardId, code: event)
                        CardsKit.notify(titleKey, tr(bodyKey, CardsKit.cardName(card)))
                        version += 1
                    } else {
                        let result = await apiCall { () async throws -> BankCard in
                            if freezing { return try await ApiClient.shared.freezeCard(id: cardId) }
                            return try await ApiClient.shared.unfreezeCard(id: cardId)
                        }
                        switch result {
                        case .success(let updated):
                            apiCards = apiCards.map { $0.id == updated.id ? updated : $0 }
                            store.logEvent(cardId: cardId, code: event)
                            CardsKit.notify(titleKey, tr(bodyKey, CardsKit.cardName(card)))
                            version += 1
                        case .failure(let e):
                            actionError = e.message
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Add card

struct AddCardView: View {
    let accounts: [Account]
    let defaultHolder: String
    let existingLocal: Int
    var onCreated: (String) -> Void

    @State private var holder: String
    @State private var accountId: String
    @State private var type: Int = 0   // 0 debit, 1 credit
    @State private var form: Int = 0   // 0 physical, 1 virtual
    @State private var brand: Int = 0  // 0 visa, 1 mastercard
    @State private var daily: String = "1000"
    @State private var monthly: String = "5000"
    @State private var accepted: Bool = false
    @State private var error: String? = nil

    init(accounts: [Account], defaultHolder: String, existingLocal: Int, onCreated: @escaping (String) -> Void) {
        self.accounts = accounts
        self.defaultHolder = defaultHolder
        self.existingLocal = existingLocal
        self.onCreated = onCreated
        _holder = State(initialValue: defaultHolder)
        _accountId = State(initialValue: accounts.first?.id ?? "")
    }

    private var currency: String { accounts.first(where: { $0.id == accountId })?.currency ?? "EUR" }

    private func accountLabel(_ a: Account) -> String { "\(a.name) · \(maskIban(a.iban))" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: tr("card_add_title"), subtitle: tr("card_add_subtitle"))

                SectionCard(title: tr("card_details"), icon: "creditcard") {
                    AppTextField(label: tr("card_holder_name"), text: $holder,
                                 locator: Chaos.locator("card_new_holder"), capitalization: .words)
                        .onChange(of: holder) { _ in error = nil }
                    Selector(
                        label: tr("card_link_account"),
                        selectedLabel: accounts.first(where: { $0.id == accountId }).map { accountLabel($0) } ?? tr("select_account"),
                        options: accounts.map { ($0.id, accountLabel($0)) },
                        locator: Chaos.locator("card_new_account"),
                        onSelected: { (id: String) in accountId = id; error = nil }
                    )
                    Text(tr("card_type")).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
                    SegmentedTabs(options: [tr("card_debit"), tr("card_credit")], selected: $type)
                    Text(tr("card_form")).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
                    SegmentedTabs(options: [tr("card_physical"), tr("card_virtual")], selected: $form)
                    Text(tr("card_network")).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
                    SegmentedTabs(options: ["Visa", "Mastercard"], selected: $brand)
                }

                SectionCard(title: tr("card_limits"), icon: "banknote") {
                    AppTextField(label: "\(tr("card_daily_limit")) (\(currency))", text: $daily,
                                 locator: Chaos.locator("card_new_daily"), keyboard: .decimalPad)
                        .onChange(of: daily) { _ in error = nil }
                    AppTextField(label: "\(tr("card_monthly_limit")) (\(currency))", text: $monthly,
                                 locator: Chaos.locator("card_new_monthly"), keyboard: .decimalPad)
                        .onChange(of: monthly) { _ in error = nil }
                }

                Button {
                    accepted.toggle()
                    error = nil
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: accepted ? "checkmark.square.fill" : "square")
                            .font(.system(size: 22))
                            .foregroundColor(accepted ? Theme.primary : Theme.onSurfaceVariant)
                        Text(tr("card_terms")).font(AppFont.bodyMedium).foregroundColor(Theme.onSurface)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(Chaos.locator("card_terms"))

                ErrorBanner(message: error, title: tr("card_add_failed"))
                PrimaryButton(text: tr("card_create"), icon: "plus") { create() }
                    .testTag(Chaos.locator("card_create"))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
    }

    private func create() {
        let name: String = holder.trimmed.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        let d: Int64? = CardsKit.parseMinor(daily)
        let m: Int64? = CardsKit.parseMinor(monthly)

        if !fullMatch(name, "\\p{L}[\\p{L} .'-]{1,24}\\p{L}\\.?") {
            error = tr("card_err_name"); return
        }
        if accountId.isBlank {
            error = tr("card_err_account"); return
        }
        guard let dailyMinor = d, let monthlyMinor = m else {
            error = tr("card_limit_invalid"); return
        }
        if dailyMinor > monthlyMinor {
            error = tr("card_limit_daily_gt_monthly"); return
        }
        if monthlyMinor > CardsKit.maxMonthlyLimit {
            error = tr("card_limit_too_high"); return
        }
        if existingLocal >= CardsKit.maxLocalCards {
            error = tr("card_err_max", CardsKit.maxLocalCards); return
        }
        if !accepted {
            error = tr("card_err_terms"); return
        }
        error = nil

        let chosenAccount: String = accountId
        let brandKey: String = brand == 0 ? "visa" : "mastercard"
        let virtual: Bool = form == 1
        let cardType: String = type == 0 ? "debit" : "credit"
        let created: (String) -> Void = onCreated

        Task { @MainActor in
            await requestApproval {
                let store: CardStore = Services.shared.cards
                let id: String = CardsKit.newLocalId()
                let card = LocalCard(
                    id: id, accountId: chosenAccount, holderName: name.uppercased(), brand: brandKey,
                    type: cardType, form: virtual ? "virtual" : "physical",
                    pan: CardStore.generatePan(brand: brandKey), cvv: CardStore.generateCvv(), expiry: CardStore.newExpiry(),
                    status: virtual ? "active" : "inactive", createdAt: TimeKit.nowInstant()
                )
                var settings = CardSettings(cardId: id)
                settings.dailyLimitMinor = dailyMinor
                settings.monthlyLimitMinor = monthlyMinor
                store.addLocalCard(card, settings: settings)
                store.logEvent(cardId: id, code: "created")
                if virtual { store.logEvent(cardId: id, code: "activated") }
                let label: String = "\(cardTypeLabel(card.type)) •••• \(String(card.pan.suffix(4)))"
                CardsKit.notify("nf_card_created_title",
                                tr(virtual ? "nf_card_created_virtual" : "nf_card_created_physical", label))
                created(id)
            }
        }
    }
}
