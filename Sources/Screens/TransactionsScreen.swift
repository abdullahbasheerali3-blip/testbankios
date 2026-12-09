import SwiftUI

// Port of Android ui/TransactionsScreen.kt: searchable / filterable transaction list across all accounts.

private struct TxnGroup: Identifiable {
    var date: Date
    var items: [Transaction]
    var id: Date { date }
}

private struct TxnData {
    var accounts: [Account]
    var items: [Transaction]
}

private let knownCategories: [String] = [
    "salary", "transfer-in", "transfer-out", "refund", "interest", "groceries", "dining", "shopping",
    "travel", "transport", "entertainment", "health", "rent", "utilities", "fees",
]

func categoryLabel(_ category: String) -> String {
    switch category {
    case "salary": return tr("cat_salary")
    case "transfer-in": return tr("cat_transfer_in")
    case "transfer-out": return tr("cat_transfer_out")
    case "refund": return tr("cat_refund")
    case "interest": return tr("cat_interest")
    case "groceries": return tr("cat_groceries")
    case "dining": return tr("cat_dining")
    case "shopping": return tr("cat_shopping")
    case "travel": return tr("cat_travel")
    case "transport": return tr("cat_transport")
    case "entertainment": return tr("cat_entertainment")
    case "health": return tr("cat_health")
    case "rent": return tr("cat_rent")
    case "utilities": return tr("cat_utilities")
    case "fees": return tr("cat_fees")
    case "": return tr("cat_other")
    default: return capitalizedFirst(category.replacingOccurrences(of: "-", with: " "))
    }
}

private func categoryStyle(_ category: String) -> (String, Color) {
    switch category {
    case "salary": return ("briefcase.fill", Brand.mint)
    case "transfer-in": return ("arrow.down", Brand.mint)
    case "transfer-out": return ("arrow.up", Brand.royal)
    case "refund": return ("arrow.uturn.backward", Brand.teal)
    case "interest": return ("chart.line.uptrend.xyaxis", Brand.mint)
    case "groceries": return ("cart.fill", Color(hex: 0x2E9E5B))
    case "dining": return ("fork.knife", Color(hex: 0xE8743B))
    case "shopping": return ("bag.fill", Brand.violet)
    case "travel": return ("airplane", Color(hex: 0x0EA5E9))
    case "transport": return ("car.fill", Color(hex: 0x64748B))
    case "entertainment": return ("film", Color(hex: 0xD946EF))
    case "health": return ("cross.case.fill", Brand.rose)
    case "rent": return ("house.fill", Brand.amber)
    case "utilities": return ("bolt.fill", Color(hex: 0xEAB308))
    case "fees": return ("doc.text.fill", Color(hex: 0x94A3B8))
    default: return ("square.grid.2x2.fill", Color(hex: 0x64748B))
    }
}

private func appLocale() -> Locale { Locale(identifier: Localizer.shared.language) }

/// Booked day at local midnight.
private func bookedDate(_ t: Transaction) -> Date {
    let cal = TimeKit.calendar
    if let d = TimeKit.parseInstant(t.bookedAt) { return cal.startOfDay(for: d) }
    if let d = TimeKit.parseDay(String(t.bookedAt.prefix(10))) { return cal.startOfDay(for: d) }
    return cal.startOfDay(for: Date())
}

private func bookedTime(_ t: Transaction) -> String {
    guard let d = TimeKit.parseInstant(t.bookedAt) else { return "" }
    let f = DateFormatter()
    f.locale = appLocale()
    f.timeZone = TimeZone.autoupdatingCurrent
    f.dateFormat = "HH:mm"
    return f.string(from: d)
}

private func dayLabel(_ date: Date) -> String {
    let cal = TimeKit.calendar
    let today = cal.startOfDay(for: Date())
    if date == today { return tr("today") }
    if let y = cal.date(byAdding: .day, value: -1, to: today), date == y { return tr("yesterday") }
    let f = DateFormatter()
    f.locale = appLocale()
    f.timeZone = TimeZone.autoupdatingCurrent
    f.dateStyle = .medium
    f.timeStyle = .none
    return f.string(from: date)
}

private func signedAmount(_ t: Transaction) -> String {
    let magnitude: Int64 = t.amountMinor < 0 ? -t.amountMinor : t.amountMinor
    return (t.amountMinor > 0 ? "+" : "−") + formatMinor(magnitude, t.currency)
}

struct TransactionsScreen: View {
    var body: some View {
        Loadable(
            key: "transactions",
            load: { () async -> Result<TxnData, AppError> in
                return await apiCall { () async throws -> TxnData in
                    let accounts: [Account] = try await ApiClient.shared.accounts(page: 1, pageSize: 100).items
                    var all: [Transaction] = []
                    for account in accounts {
                        let first = try await ApiClient.shared.transactions(accountId: account.id, page: 1, pageSize: 200)
                        var list: [Transaction] = first.items
                        var page = 1
                        while list.count < first.totalCount && page < 5 && first.pageSize > 0 {
                            page += 1
                            let next = try await ApiClient.shared.transactions(accountId: account.id, page: page, pageSize: 200)
                            list.append(contentsOf: next.items)
                        }
                        all.append(contentsOf: list)
                    }
                    return TxnData(accounts: accounts, items: all.sorted { $0.bookedAt > $1.bookedAt })
                }
            }
        ) { (data: TxnData) in
            TransactionsContent(data: data)
        }
    }
}

private struct TransactionsContent: View {
    var data: TxnData

    @State private var query = ""
    @State private var kind = 0 // 0 all, 1 income, 2 spending
    @State private var period = 3 // 0=7d 1=30d 2=90d 3=all
    @State private var accountId = "all"
    @State private var category = "all"
    @State private var visibleCount = 40
    @State private var selected: Transaction? = nil

    private var accountNames: [String: String] {
        var m: [String: String] = [:]
        for a in data.accounts { m[a.id] = a.name }
        return m
    }

    private var categoriesPresent: [String] {
        var result: [String] = []
        let extra: [String] = data.items.map { $0.category }.filter { !$0.isBlank }
        for c in knownCategories + extra {
            if !result.contains(c) && data.items.contains(where: { $0.category == c }) { result.append(c) }
        }
        return result
    }

    private var filtered: [Transaction] {
        let cal = TimeKit.calendar
        let today = cal.startOfDay(for: Date())
        let q = query.trimmed
        return data.items.filter { t -> Bool in
            let matchesQuery: Bool = q.isEmpty || [t.counterparty, t.reference, categoryLabel(t.category), t.category]
                .contains(where: { $0.localizedCaseInsensitiveContains(q) })
            let matchesKind: Bool
            switch kind {
            case 1: matchesKind = t.amountMinor > 0
            case 2: matchesKind = t.amountMinor < 0
            default: matchesKind = true
            }
            let matchesAccount: Bool = accountId == "all" || t.accountId == accountId
            let matchesCategory: Bool = category == "all" || t.category == category
            var matchesPeriod = true
            if period < 3 {
                let days: Int = period == 0 ? 7 : (period == 1 ? 30 : 90)
                if let from = cal.date(byAdding: .day, value: -days, to: today) {
                    matchesPeriod = bookedDate(t) >= from
                }
            }
            return matchesQuery && matchesKind && matchesAccount && matchesCategory && matchesPeriod
        }
    }

    private func resetPaging() { visibleCount = 40 }

    /// Group by booked day, preserving the (already newest-first) order.
    private func groupByDay(_ list: [Transaction]) -> [TxnGroup] {
        var result: [TxnGroup] = []
        for t in list {
            let d = bookedDate(t)
            if let i = result.firstIndex(where: { $0.date == d }) {
                result[i].items.append(t)
            } else {
                result.append(TxnGroup(date: d, items: [t]))
            }
        }
        return result
    }

    var body: some View {
        let all: [Transaction] = filtered
        let shown: [Transaction] = Array(all.prefix(visibleCount))
        let names: [String: String] = accountNames

        let groupList: [TxnGroup] = groupByDay(shown)

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ScreenHeader(title: tr("title_transactions"), subtitle: tr("subtitle_transactions"))

                AppTextField(label: tr("txn_search"), text: $query, locator: Chaos.locator("txn_search"), capitalization: .never)
                    .onChange(of: query) { _ in resetPaging() }
                if !query.isEmpty {
                    HStack {
                        Spacer(minLength: 0)
                        Button(tr("clear")) { query = "" }.font(AppFont.labelLarge)
                    }
                }

                SegmentedTabs(options: [tr("filter_all"), tr("txn_income"), tr("txn_spending")],
                              selected: Binding(get: { kind }, set: { kind = $0; resetPaging() }))
                SegmentedTabs(options: [tr("period_7d"), tr("period_30d"), tr("period_90d"), tr("period_all")],
                              selected: Binding(get: { period }, set: { period = $0; resetPaging() }))

                Selector(
                    label: tr("account"),
                    selectedLabel: accountId == "all" ? tr("all_accounts") : (names[accountId] ?? ""),
                    options: [("all", tr("all_accounts"))] + data.accounts.map { ($0.id, $0.name) },
                    onSelected: { accountId = $0; resetPaging() }
                )
                Selector(
                    label: tr("txn_category"),
                    selectedLabel: category == "all" ? tr("txn_all_categories") : categoryLabel(category),
                    options: [("all", tr("txn_all_categories"))] + categoriesPresent.map { ($0, categoryLabel($0)) },
                    onSelected: { category = $0; resetPaging() }
                )

                summaryCard(all)

                if all.isEmpty {
                    EmptyState(systemName: "magnifyingglass", title: tr("txn_none"), message: tr("txn_none_hint"))
                }

                ForEach(groupList) { group in
                    let list: [Transaction] = group.items
                    Text(dayLabel(group.date))
                        .font(AppFont.labelLarge)
                        .foregroundColor(Theme.onSurfaceVariant)
                        .padding(.top, 4)
                        .padding(.leading, 4)
                    VStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, t in
                            if index > 0 {
                                Divider().background(Theme.outlineVariant).padding(.leading, 70)
                            }
                            transactionRow(t, accountName: names[t.accountId] ?? "")
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))
                }

                if all.count > shown.count {
                    SecondaryButton(text: tr("txn_load_more", all.count - shown.count)) { visibleCount += 40 }
                        .accessibilityIdentifier("txn_load_more")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
        .sheet(item: $selected) { t in
            TransactionDetailSheet(t: t, accountName: names[t.accountId] ?? "") { selected = nil }
        }
    }

    private func summaryCard(_ list: [Transaction]) -> some View {
        var currencies: [String] = []
        for t in list where !currencies.contains(t.currency) { currencies.append(t.currency) }
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("txn_results", list.count))
                .font(AppFont.labelMedium)
                .foregroundColor(Theme.onSurfaceVariant)
            ForEach(currencies, id: \.self) { currency in
                let ofCurrency: [Transaction] = list.filter { $0.currency == currency }
                let income: Int64 = ofCurrency.filter { $0.amountMinor > 0 }.reduce(Int64(0)) { $0 + $1.amountMinor }
                let spending: Int64 = ofCurrency.filter { $0.amountMinor < 0 }.reduce(Int64(0)) { $0 - $1.amountMinor }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("txn_income")).font(AppFont.labelSmall).foregroundColor(Theme.onSurfaceVariant)
                        Text("+" + formatMinor(income, currency)).font(AppFont.titleSmall).foregroundColor(Brand.mint)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(tr("txn_spending")).font(AppFont.labelSmall).foregroundColor(Theme.onSurfaceVariant)
                        Text("−" + formatMinor(spending, currency)).font(AppFont.titleSmall).foregroundColor(Theme.error)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))
    }

    private func transactionRow(_ t: Transaction, accountName: String) -> some View {
        let style = categoryStyle(t.category)
        let income = t.amountMinor > 0
        let title: String = t.counterparty.isBlank ? categoryLabel(t.category) : t.counterparty
        let subtitle: String = [categoryLabel(t.category), accountName, bookedTime(t)]
            .filter { !$0.isBlank }
            .joined(separator: " · ")
        return Button {
            selected = t
        } label: {
            HStack(spacing: 14) {
                IconBadge(systemName: style.0, tint: style.1, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.titleSmall).foregroundColor(Theme.onSurface).lineLimit(1)
                    Text(subtitle).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(signedAmount(t))
                    .font(AppFont.titleSmall)
                    .foregroundColor(income ? Brand.mint : Theme.onSurface)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(Chaos.locator("txn_row_\(t.id)"))
    }
}

private struct TransactionDetailSheet: View {
    var t: Transaction
    var accountName: String
    var onClose: () -> Void

    var body: some View {
        let title: String = t.counterparty.isBlank ? categoryLabel(t.category) : t.counterparty
        let booked: String = (dayLabel(bookedDate(t)) + " " + bookedTime(t)).trimmed
        return VStack(alignment: .leading, spacing: 12) {
            Text(title).font(AppFont.titleLarge).foregroundColor(Theme.onSurface)
            DetailLine(label: tr("amount"), value: signedAmount(t))
            DetailLine(label: tr("txn_category"), value: categoryLabel(t.category))
            DetailLine(label: tr("account"), value: accountName)
            DetailLine(label: tr("txn_booked"), value: booked)
            if !t.reference.isBlank { DetailLine(label: tr("reference"), value: t.reference) }
            DetailLine(label: tr("txn_balance_after"), value: formatMinor(t.balanceAfterMinor, t.currency))
            DetailLine(label: tr("txn_id"), value: t.id)
            Spacer(minLength: 0)
            HStack {
                Spacer(minLength: 0)
                Button(tr("close"), action: onClose).font(AppFont.labelLarge)
                    .accessibilityIdentifier("txn_detail_close")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}

/// Label / value row (Android `DetailLine`).
struct DetailLine: View {
    var label: String
    var value: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label).font(AppFont.bodyMedium).foregroundColor(Theme.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
