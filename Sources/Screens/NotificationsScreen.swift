import SwiftUI

// Port of Android ui/NotificationsScreen.kt: the in-app notification inbox.
// `addInbox(_:_:_:)` lives in Core/NotificationStore.swift.

/// "just now" / "5 min ago" / "3 h ago" / medium date (Android `relativeTime`).
func relativeTime(_ iso: String) -> String {
    guard let at = TimeKit.parseInstant(iso) else { return "" }
    let minutes = Int(Date().timeIntervalSince(at) / 60.0)
    if minutes < 1 { return tr("time_just_now") }
    if minutes < 60 { return tr("time_min_ago", minutes) }
    if minutes < 60 * 24 { return tr("time_hours_ago", minutes / 60) }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: Localizer.shared.language)
    formatter.timeZone = TimeZone.autoupdatingCurrent
    formatter.dateStyle = .medium
    formatter.timeStyle = .none
    return formatter.string(from: at)
}

struct NotificationsScreen: View {
    @ObservedObject var store: NotificationStore

    init(store: NotificationStore = Services.shared.notifications) {
        self.store = store
    }

    var body: some View {
        // Reading `version` ties this view to store changes (it is @Published).
        let _ = store.version
        let items: [AppNotification] = store.list()
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ScreenHeader(title: tr("title_notifications"), subtitle: tr("subtitle_notifications"))
                if !items.isEmpty {
                    HStack(spacing: 4) {
                        Spacer(minLength: 0)
                        Button(tr("notif_mark_all")) { store.markAllRead() }
                            .font(AppFont.labelLarge)
                            .disabled(!items.contains(where: { !$0.read }))
                            .accessibilityIdentifier("notif_mark_all")
                        Button(tr("notif_clear")) { store.clear() }
                            .font(AppFont.labelLarge)
                            .padding(.leading, 12)
                            .accessibilityIdentifier("notif_clear")
                    }
                }
                if items.isEmpty {
                    EmptyState(systemName: "bell.slash", title: tr("notif_empty"), message: tr("notif_empty_hint"))
                }
                ForEach(items) { n in
                    NotificationRow(n: n) { store.markRead(id: n.id) }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
    }
}

private struct NotificationRow: View {
    var n: AppNotification
    var onTap: () -> Void

    private var style: (String, Color) {
        switch n.type {
        case "payment": return ("creditcard.and.123", Brand.royal)
        case "card": return ("creditcard.fill", Brand.violet)
        case "security": return ("shield.fill", Brand.rose)
        default: return ("person.crop.circle.fill", Brand.teal)
        }
    }

    var body: some View {
        let s = style
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 14) {
                IconBadge(systemName: s.0, tint: s.1, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(n.title).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !n.read {
                            Circle().fill(Theme.primary).frame(width: 9, height: 9)
                        }
                    }
                    Text(n.body).font(AppFont.bodyMedium).foregroundColor(Theme.onSurfaceVariant)
                        .multilineTextAlignment(.leading)
                    Text(relativeTime(n.at)).font(AppFont.labelSmall).foregroundColor(Theme.onSurfaceVariant)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(n.read ? Theme.surface : Theme.primaryContainer.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("notification_\(n.id)")
    }
}
