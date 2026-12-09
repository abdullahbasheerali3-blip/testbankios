import SwiftUI

enum AppTab: CaseIterable {
    case overview, payments, cards, borrow, more

    var labelKey: String {
        switch self {
        case .overview: return "nav_overview"
        case .payments: return "nav_pay"
        case .cards: return "nav_cards"
        case .borrow: return "nav_borrow"
        case .more: return "nav_more"
        }
    }
}

private func greeting() -> String {
    let hour = Calendar.current.component(.hour, from: Date())
    if hour < 12 { return tr("greet_morning") }
    if hour < 18 { return tr("greet_afternoon") }
    return tr("greet_evening")
}

/// One home for everything: swipeable accounts, quick actions and the key banking tools.
/// Every tool opens inside the dashboard, and back returns here (Android `DashboardScreen`).
struct DashboardScreen: View {
    var displayName: String
    var onOpenTab: (AppTab) -> Void = { _ in }
    var onOpenMore: (String) -> Void = { _ in }

    @State private var sub: String? = nil

    var body: some View {
        Group {
            switch sub {
            case "transfer":
                SubScreen(title: tr("dash_transfer"), onBack: { sub = nil }) { PaymentsHubScreen() }
            case "payee":
                SubScreen(title: tr("beneficiaries"), onBack: { sub = nil }) { BeneficiaryScreen(startWithForm: true) }
            case "cards":
                SubScreen(title: tr("nav_cards"), onBack: { sub = nil }) { CardsScreen() }
            case "cheques":
                SubScreen(title: tr("chq_title"), onBack: { sub = nil }) { ChequesScreen() }
            case "locator":
                SubScreen(title: tr("loc_title"), onBack: { sub = nil }) { LocatorScreen() }
            case "upi":
                SubScreen(title: tr("upi_title"), onBack: { sub = nil }) { UpiScreen() }
            case "statements":
                SubScreen(title: tr("title_statements"), onBack: { sub = nil }) { StatementsScreen() }
            case "activity":
                SubScreen(title: tr("title_transactions"), onBack: { sub = nil }) { TransactionsScreen() }
            default:
                DashboardHome(displayName: displayName, open: { key in sub = key })
            }
        }
        .background(Theme.background)
    }
}

private struct DashData {
    var summary: AccountSummary
    var accounts: [Account]
    var payees: [Beneficiary]
}

private struct DashboardHome: View {
    var displayName: String
    var open: (String) -> Void

    var body: some View {
        Loadable(key: "dashboard", load: {
            await apiCall { () async throws -> DashData in
                let summary: AccountSummary = try await ApiClient.shared.accountSummary()
                let accountPage: AccountPage = try await ApiClient.shared.accounts(page: 1, pageSize: 100)
                let payeePage: BeneficiaryPage = try await ApiClient.shared.beneficiaries(pageSize: 8)
                let payees: [Beneficiary] = payeePage.items.filter { $0.status.lowercased() == "active" }
                return DashData(summary: summary, accounts: accountPage.items, payees: payees)
            }
        }) { (data: DashData) in
            DashboardContent(displayName: displayName, data: data, open: open)
        }
        .background(Theme.background)
    }
}

private struct DashboardContent: View {
    var displayName: String
    var data: DashData
    var open: (String) -> Void

    @State private var hidden: Bool = false
    @State private var page: Int = 0

    private var selected: Account? {
        if page >= 0 && page < data.accounts.count { return data.accounts[page] }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                hero

                if !data.accounts.isEmpty {
                    VStack(spacing: 10) {
                        HStack {
                            Text(tr("your_accounts")).font(AppFont.titleLarge).foregroundColor(Theme.onSurface)
                            Spacer()
                            if data.accounts.count > 1 {
                                Text(tr("dash_swipe")).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
                            }
                        }
                        .padding(.horizontal, 20)

                        TabView(selection: $page) {
                            ForEach(0..<data.accounts.count, id: \.self) { (i: Int) in
                                DashAccountCard(account: data.accounts[i], hidden: hidden)
                                    .padding(.horizontal, 16)
                                    .tag(i)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                        .frame(height: 176)

                        if data.accounts.count > 1 {
                            PagerDots(count: data.accounts.count, current: page)
                        }
                    }
                }

                DashQuickActions(open: open)

                DashQuickTransfer(payees: data.payees, open: open)

                if let account = selected {
                    DashAccountPanel(account: account, holder: displayName, hidden: hidden, open: open)
                        .id(account.id)
                }
            }
            .padding(.bottom, 24)
        }
    }

    private var hero: some View {
        let balances: [Balance] = data.summary.balances
        return ZStack(alignment: .topLeading) {
            Brand.heroVertical
            SkylineStrip().frame(maxHeight: .infinity, alignment: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(greeting()),").font(AppFont.bodyLarge).foregroundColor(Color.white.opacity(0.75))
                Text(displayName.isEmpty ? tr("customer") : displayName)
                    .font(AppFont.headlineMedium).foregroundColor(.white)
                Spacer().frame(height: 22)
                HStack {
                    Text(tr("total_position")).font(AppFont.labelLarge).foregroundColor(Color.white.opacity(0.75))
                    Spacer()
                    Button {
                        hidden.toggle()
                    } label: {
                        Image(systemName: hidden ? "eye.slash" : "eye")
                            .foregroundColor(Color.white.opacity(0.85))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(hidden ? tr("show_balances") : tr("hide_balances"))
                    .accessibilityIdentifier("toggle_balances")
                }
                if let primary = balances.first {
                    Text(hidden ? "•••••• \(primary.currency)" : Chaos.displayAmount(primary.totalMinor, primary.currency))
                        .font(AppFont.displaySmall).foregroundColor(.white)
                        .accessibilityIdentifier("total_balance")
                    Text(primary.accounts == 1 ? tr("one_account") : tr("n_accounts", primary.accounts))
                        .font(AppFont.bodyMedium).foregroundColor(Color.white.opacity(0.7))
                }
                ForEach(Array(balances.dropFirst().enumerated()), id: \.offset) { _, balance in
                    HStack {
                        Text(tr("currency_accounts", balance.currency, balance.accounts))
                            .font(AppFont.bodyMedium).foregroundColor(Color.white.opacity(0.85))
                        Spacer()
                        Text(hidden ? "••••••" : Chaos.displayAmount(balance.totalMinor, balance.currency))
                            .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.12)))
                    .padding(.top, 10)
                    .padding(.trailing, 10)
                }
            }
            .padding(.leading, 22)
            .padding(.trailing, 12)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipShape(RoundedCornerBottom(radius: 32))
    }
}

private struct RoundedCornerBottom: Shape {
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.bottomLeft, .bottomRight],
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}

// MARK: - Account card + pager dots

private struct DashAccountCard: View {
    var account: Account
    var hidden: Bool

    var body: some View {
        let savings: Bool = account.type.lowercased().contains("sav")
        let colors: [Color] = savings ? [Brand.teal, Brand.royal] : [Brand.navy, Brand.royal]
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name).font(AppFont.titleMedium).foregroundColor(.white).lineLimit(1)
                    Text(accountTypeLabel(account.type)).font(AppFont.bodySmall).foregroundColor(Color.white.opacity(0.75))
                }
                Spacer(minLength: 8)
                Text(account.currency).font(AppFont.labelLarge).foregroundColor(Color.white.opacity(0.85))
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("dash_available")).font(AppFont.labelMedium).foregroundColor(Color.white.opacity(0.7))
                Text(hidden ? "••••••" : Chaos.displayAmount(account.balanceMinor, account.currency))
                    .font(AppFont.headlineMedium).foregroundColor(.white)
                Text(maskIban(account.iban)).font(AppFont.bodySmall).foregroundColor(Color.white.opacity(0.75))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 170)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("account_card_\(account.id)")
    }
}

private struct PagerDots: View {
    var count: Int
    var current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { (i: Int) in
                Circle()
                    .fill(i == current ? Theme.primary : Theme.outlineVariant)
                    .frame(width: i == current ? 9 : 7, height: i == current ? 9 : 7)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Quick actions

private struct DashAction {
    var key: String
    var icon: String
    var label: String
    var tint: Color
}

private struct DashQuickActions: View {
    var open: (String) -> Void

    private var actions: [DashAction] {
        [
            DashAction(key: "transfer", icon: "paperplane.fill", label: tr("dash_transfer"), tint: Brand.royal),
            DashAction(key: "payee", icon: "person.badge.plus", label: tr("dash_new_payee"), tint: Brand.violet),
            DashAction(key: "upi", icon: "qrcode", label: tr("dash_upi"), tint: Brand.teal),
            DashAction(key: "cheques", icon: "book.closed.fill", label: tr("dash_cheques"), tint: Brand.amber),
            DashAction(key: "cards", icon: "creditcard.fill", label: tr("nav_cards"), tint: Brand.rose),
            DashAction(key: "locator", icon: "mappin.and.ellipse", label: tr("dash_atm"), tint: Brand.mint),
            DashAction(key: "statements", icon: "doc.text.fill", label: tr("title_statements"), tint: Brand.royal),
            DashAction(key: "activity", icon: "receipt", label: tr("qa_activity"), tint: Brand.teal),
        ]
    }

    var body: some View {
        let all: [DashAction] = actions
        let firstRow: [DashAction] = Array(all.prefix(4))
        let secondRow: [DashAction] = Array(all.dropFirst(4))
        return VStack(spacing: 12) {
            row(firstRow)
            row(secondRow)
        }
        .padding(.horizontal, 16)
    }

    private func row(_ items: [DashAction]) -> some View {
        HStack(spacing: 10) {
            ForEach(items, id: \.key) { (a: DashAction) in
                Button {
                    open(a.key)
                } label: {
                    VStack(spacing: 8) {
                        IconBadge(systemName: a.icon, tint: a.tint, size: 44)
                        Text(a.label)
                            .font(AppFont.labelMedium)
                            .foregroundColor(Theme.onSurface)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .frame(minHeight: 30, alignment: .top)
                            .padding(.horizontal, 2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 2)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("quick_action_\(a.label)")
            }
        }
    }
}

private struct DashQuickTransfer: View {
    var payees: [Beneficiary]
    var open: (String) -> Void

    private func firstName(_ p: Beneficiary) -> String {
        let full: String = (p.nickname ?? p.name)
        if let idx = full.firstIndex(of: " ") { return String(full[full.startIndex..<idx]) }
        return full
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("dash_quick_transfer")).font(AppFont.titleLarge).foregroundColor(Theme.onSurface)
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    Button {
                        open("payee")
                    } label: {
                        VStack(spacing: 6) {
                            IconBadge(systemName: "person.badge.plus", tint: Brand.violet, size: 56)
                            Text(tr("dash_new")).font(AppFont.labelMedium).foregroundColor(Theme.onSurface).lineLimit(1)
                        }
                        .frame(width: 64)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dash_new")

                    ForEach(payees, id: \.id) { (p: Beneficiary) in
                        Button {
                            open("transfer")
                        } label: {
                            VStack(spacing: 6) {
                                Avatar(name: p.name.isEmpty ? "?" : p.name, size: 56)
                                Text(firstName(p)).font(AppFont.labelMedium).foregroundColor(Theme.onSurface).lineLimit(1)
                            }
                            .frame(width: 64)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dash_payee_\(p.id)")
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

// MARK: - Selected account panel

private func bicFor(_ iban: String) -> String {
    let prefix: String = String(iban.prefix(2)).uppercased()
    return "EXTB" + (prefix.isEmpty ? "XX" : prefix) + "2D"
}

private func groupIban(_ iban: String) -> String {
    let compact: String = iban.replacingOccurrences(of: " ", with: "")
    var groups: [String] = []
    var current: String = ""
    for ch in compact {
        current.append(ch)
        if current.count == 4 {
            groups.append(current)
            current = ""
        }
    }
    if !current.isEmpty { groups.append(current) }
    return groups.joined(separator: " ")
}

private struct DashAccountPanel: View {
    var account: Account
    var holder: String
    var hidden: Bool
    var open: (String) -> Void

    @State private var tab: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(account.name).font(AppFont.titleMedium).foregroundColor(Theme.onSurface)
            SegmentedTabs(options: [tr("dash_tab_details"), tr("dash_tab_activity"), tr("dash_tab_card")], selected: $tab)
            if tab == 0 {
                DashAccountDetails(account: account, holder: holder, hidden: hidden, open: open)
            } else if tab == 1 {
                DashAccountActivity(account: account, hidden: hidden, open: open)
            } else {
                DashCardLimits(account: account, holder: holder, open: open)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
        .padding(.horizontal, 16)
    }
}

private struct DashAccountDetails: View {
    var account: Account
    var holder: String
    var hidden: Bool
    var open: (String) -> Void

    @State private var copied: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DetailLine(label: tr("dash_holder"), value: holder.isEmpty ? tr("customer") : holder)
            DetailLine(label: tr("dash_type"), value: accountTypeLabel(account.type))
            DetailLine(label: tr("dash_status"), value: statusLabel(account.status))
            DetailLine(label: tr("dash_currency"), value: account.currency)
            DetailLine(label: tr("dash_available"),
                       value: hidden ? "••••••" : formatMinor(account.balanceMinor, account.currency))
            Divider()
            DetailLine(label: tr("dash_iban"), value: groupIban(account.iban))
            DetailLine(label: tr("dash_bic"), value: bicFor(account.iban))
            HStack(spacing: 8) {
                SecondaryButton(text: copied ? tr("dash_iban_copied") : tr("dash_copy_iban"), icon: "doc.on.doc") {
                    copyToClipboard(account.iban.replacingOccurrences(of: " ", with: ""))
                    copied = true
                }
                .accessibilityIdentifier("dash_copy_iban")
                SecondaryButton(text: tr("dash_share"), icon: "square.and.arrow.up") {
                    // The generated strings file keeps a literal backslash-n; turn it into a real newline.
                    let raw: String = tr("dash_share_text", account.name, groupIban(account.iban), bicFor(account.iban), holder)
                    shareText(raw.replacingOccurrences(of: "\\n", with: "\n"))
                }
                .accessibilityIdentifier("dash_share")
            }
            Button {
                open("statements")
            } label: {
                Text(tr("title_statements")).font(AppFont.labelLarge).foregroundColor(Theme.primary)
            }
            .accessibilityIdentifier("dash_open_statements")
        }
    }
}

private struct DashAccountActivity: View {
    var account: Account
    var hidden: Bool
    var open: (String) -> Void

    @State private var items: [Transaction]? = nil
    @State private var error: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ErrorBanner(message: error)
            if let list = items {
                if list.isEmpty && error == nil {
                    Text(tr("dash_no_activity")).font(AppFont.bodyMedium).foregroundColor(Theme.onSurfaceVariant)
                } else {
                    ForEach(Array(list.enumerated()), id: \.offset) { i, t in
                        if i > 0 { Divider() }
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.counterparty.isEmpty ? t.reference : t.counterparty)
                                    .font(AppFont.titleSmall).foregroundColor(Theme.onSurface).lineLimit(1)
                                Text(String(t.bookedAt.prefix(10)))
                                    .font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
                            }
                            Spacer(minLength: 8)
                            Text(hidden ? "••••" : formatMinor(t.amountMinor, t.currency))
                                .font(AppFont.titleSmall)
                                .foregroundColor(t.amountMinor >= 0 ? Brand.mint : Theme.onSurface)
                        }
                    }
                    Button {
                        open("activity")
                    } label: {
                        Text(tr("dash_view_all")).font(AppFont.labelLarge).foregroundColor(Theme.primary)
                    }
                    .accessibilityIdentifier("dash_view_all")
                }
            } else if error == nil {
                Text(tr("dash_loading")).font(AppFont.bodyMedium).foregroundColor(Theme.onSurfaceVariant)
            }
        }
        .task(id: account.id) {
            items = nil
            error = nil
            let result: Result<TransactionPage, AppError> = await apiCall { () async throws -> TransactionPage in
                try await ApiClient.shared.transactions(accountId: account.id, page: 1, pageSize: 5)
            }
            switch result {
            case .success(let page): items = page.items
            case .failure(let e): error = e.message
            }
        }
    }
}

// MARK: - Card limits

private let dailyMax: Double = 5_000
private let monthlyMax: Double = 25_000

private struct DashCardLimits: View {
    var account: Account
    var holder: String
    var open: (String) -> Void

    @State private var cards: [BankCard]? = nil
    @State private var error: String? = nil
    @State private var version: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ErrorBanner(message: error)
            if let list = cards {
                if list.isEmpty {
                    Text(tr("dash_no_card")).font(AppFont.bodyMedium).foregroundColor(Theme.onSurfaceVariant)
                    PrimaryButton(text: tr("dash_open_cards"), icon: "creditcard.fill") { open("cards") }
                        .accessibilityIdentifier("dash_open_cards")
                } else {
                    ForEach(Array(list.enumerated()), id: \.offset) { i, card in
                        if i > 0 { Divider() }
                        DashCardLimitEditor(card: card, currency: account.currency, onSaved: { version += 1 })
                            .id(card.id)
                    }
                    Button {
                        open("cards")
                    } label: {
                        Text(tr("dash_open_cards")).font(AppFont.labelLarge).foregroundColor(Theme.primary)
                    }
                    .accessibilityIdentifier("dash_open_cards")
                }
            } else if error == nil {
                Text(tr("dash_loading")).font(AppFont.bodyMedium).foregroundColor(Theme.onSurfaceVariant)
            }
        }
        .task(id: "\(account.id)#\(version)") {
            let result: Result<CardPage, AppError> = await apiCall { () async throws -> CardPage in
                try await ApiClient.shared.cards()
            }
            switch result {
            case .success(let page):
                let merged: [BankCard] = Services.shared.cards.merged(api: page.items, holderFallback: holder)
                cards = merged.filter { $0.accountId == account.id }
                error = nil
            case .failure(let e):
                error = e.message
            }
        }
    }
}

private struct DashCardLimitEditor: View {
    var card: BankCard
    var currency: String
    var onSaved: () -> Void

    @State private var daily: Double
    @State private var monthly: Double
    @State private var message: String? = nil
    @State private var failed: Bool = false

    init(card: BankCard, currency: String, onSaved: @escaping () -> Void) {
        self.card = card
        self.currency = currency
        self.onSaved = onSaved
        let s: CardSettings = Services.shared.cards.settings(cardId: card.id)
        _daily = State(initialValue: min(max(Double(s.dailyLimitMinor) / 100.0, 0), dailyMax))
        _monthly = State(initialValue: min(max(Double(s.monthlyLimitMinor) / 100.0, 0), monthlyMax))
    }

    private var last4: String {
        let digits: String = card.maskedPan.filter { $0.isNumber }
        return String(digits.suffix(4))
    }

    /// Whole currency units rounded down to a multiple of 50 (Android: `roundToLong() / 50 * 50`).
    private func steppedMajor(_ value: Double) -> Int64 {
        (Int64(value.rounded()) / 50) * 50
    }

    private var startOfToday: Date { Calendar.current.startOfDay(for: Date()) }

    var body: some View {
        let store: CardStore = Services.shared.cards
        let spent: Int64 = store.spent(cardId: card.id, from: startOfToday)
        let dailyBinding = Binding<Double>(get: { daily }, set: { (v: Double) in daily = v; message = nil })
        let monthlyBinding = Binding<Double>(get: { monthly }, set: { (v: Double) in monthly = v; message = nil })
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(cardTypeLabel(card.type)) •••• \(last4)")
                    .font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                Spacer()
                StatusPill(status: store.effectiveStatus(card))
            }
            Text(tr("dash_spent_today", formatMinor(spent, currency)))
                .font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            Text(tr("dash_daily_limit") + ": " + formatMinor(steppedMajor(daily) * 100, currency))
                .font(AppFont.labelLarge).foregroundColor(Theme.onSurface)
            Slider(value: dailyBinding, in: 0...dailyMax)
                .accessibilityIdentifier("dash_daily_slider_\(card.id)")
            Text(tr("dash_monthly_limit") + ": " + formatMinor(steppedMajor(monthly) * 100, currency))
                .font(AppFont.labelLarge).foregroundColor(Theme.onSurface)
            Slider(value: monthlyBinding, in: 0...monthlyMax)
                .accessibilityIdentifier("dash_monthly_slider_\(card.id)")
            if let text = message {
                Text(text).font(AppFont.bodySmall).foregroundColor(failed ? Theme.error : Brand.mint)
            }
            PrimaryButton(text: tr("dash_save_limits")) { save() }
                .accessibilityIdentifier("dash_save_limits")
        }
    }

    private func save() {
        let d: Int64 = steppedMajor(daily) * 100
        let m: Int64 = steppedMajor(monthly) * 100
        if d > m {
            failed = true
            message = tr("dash_limit_err")
            return
        }
        let cardId: String = card.id
        let digits: String = last4
        Task { @MainActor in
            await requestApproval {
                var s: CardSettings = Services.shared.cards.settings(cardId: cardId)
                s.dailyLimitMinor = d
                s.monthlyLimitMinor = m
                Services.shared.cards.saveSettings(s)
                failed = false
                message = tr("dash_limits_saved")
                addInbox("card", tr("nf_limits_title"), tr("nf_limits_body", digits))
                onSaved()
            }
        }
    }
}
