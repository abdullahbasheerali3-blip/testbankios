import SwiftUI

// Port of Android ui/LocatorScreen.kt: sample ATM / branch locator (fictional locations, no network).

private enum SpotType { case atm, branch }

private struct Spot: Identifiable {
    var name: String
    var type: SpotType
    var city: String
    var address: String
    var lat: Double
    var lng: Double
    var phone: String?
    /// Opening hours as (open, close) hour of day; nil means 24/7.
    var hours: (Int, Int)?
    var services: [String]

    var id: String { name }
}

private let spots: [Spot] = [
    Spot(name: "Expleo Test Bank — Grafton Street", type: .branch, city: "Dublin", address: "42 Grafton Street, Dublin 2",
         lat: 53.3418, lng: -6.2602, phone: "+353 1 555 0142", hours: (9, 17),
         services: ["loc_svc_advisor", "loc_svc_forex", "loc_svc_wheelchair", "loc_svc_cash_deposit"]),
    Spot(name: "ATM — Dublin Airport T2", type: .atm, city: "Dublin", address: "Terminal 2 Arrivals, Dublin Airport",
         lat: 53.4264, lng: -6.2499, phone: nil, hours: nil,
         services: ["loc_svc_forex", "loc_svc_contactless"]),
    Spot(name: "ATM — Docklands", type: .atm, city: "Dublin", address: "Sir John Rogerson's Quay, Dublin 2",
         lat: 53.3459, lng: -6.2423, phone: nil, hours: nil,
         services: ["loc_svc_cash_deposit", "loc_svc_contactless"]),
    Spot(name: "Expleo Test Bank — Canary Wharf", type: .branch, city: "London", address: "1 Canada Square, London E14",
         lat: 51.5049, lng: -0.0195, phone: "+44 20 5550 0188", hours: (9, 18),
         services: ["loc_svc_advisor", "loc_svc_wheelchair", "loc_svc_cash_deposit"]),
    Spot(name: "ATM — King's Cross", type: .atm, city: "London", address: "Euston Road, London N1C",
         lat: 51.5308, lng: -0.1238, phone: nil, hours: nil,
         services: ["loc_svc_contactless", "loc_svc_wheelchair"]),
    Spot(name: "Expleo Test Bank — DIFC", type: .branch, city: "Dubai", address: "Gate Avenue, DIFC, Dubai",
         lat: 25.2138, lng: 55.2796, phone: "+971 4 555 0123", hours: (8, 16),
         services: ["loc_svc_advisor", "loc_svc_forex", "loc_svc_wheelchair"]),
    Spot(name: "ATM — Dubai Mall", type: .atm, city: "Dubai", address: "Lower Ground, The Dubai Mall",
         lat: 25.1985, lng: 55.2796, phone: nil, hours: nil,
         services: ["loc_svc_forex", "loc_svc_cash_deposit", "loc_svc_contactless"]),
    Spot(name: "Expleo Test Bank — Bandra Kurla", type: .branch, city: "Mumbai", address: "G Block, Bandra Kurla Complex, Mumbai",
         lat: 19.0669, lng: 72.8697, phone: "+91 22 5550 0177", hours: (10, 16),
         services: ["loc_svc_advisor", "loc_svc_cash_deposit", "loc_svc_wheelchair"]),
    Spot(name: "ATM — Churchgate Station", type: .atm, city: "Mumbai", address: "Churchgate Station Road, Mumbai",
         lat: 18.9322, lng: 72.8264, phone: nil, hours: nil,
         services: ["loc_svc_cash_deposit"]),
    Spot(name: "Expleo Test Bank — Olaya", type: .branch, city: "Riyadh", address: "Olaya Street, Riyadh",
         lat: 24.6937, lng: 46.6853, phone: "+966 11 555 0166", hours: (9, 15),
         services: ["loc_svc_advisor", "loc_svc_forex", "loc_svc_wheelchair"]),
]

private func isOpen(_ spot: Spot) -> Bool {
    guard let h = spot.hours else { return true }
    let hour = Calendar.current.component(.hour, from: Date())
    return hour >= h.0 && hour < h.1
}

private func openExternalURL(_ string: String) {
    guard let url = URL(string: string) else { return }
    UIApplication.shared.open(url, options: [:], completionHandler: nil)
}

struct LocatorScreen: View {
    @State private var query = ""
    @State private var filter: SpotType? = nil

    private var results: [Spot] {
        let q = query.trimmed
        return spots.filter { s -> Bool in
            let typeOk: Bool = (filter == nil) || (s.type == filter)
            let textOk: Bool = q.isEmpty || [s.name, s.city, s.address].contains(where: { $0.localizedCaseInsensitiveContains(q) })
            return typeOk && textOk
        }
    }

    var body: some View {
        let list: [Spot] = results
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ScreenHeader(title: tr("loc_title"), subtitle: tr("loc_subtitle"))
                AppTextField(label: tr("loc_search"), text: $query, locator: "loc_search")
                HStack(spacing: 8) {
                    filterChip(tr("loc_all"), selected: filter == nil, id: "loc_filter_all") { filter = nil }
                    filterChip(tr("loc_atm"), selected: filter == .atm, id: "loc_filter_atm") { filter = .atm }
                    filterChip(tr("loc_branch"), selected: filter == .branch, id: "loc_filter_branch") { filter = .branch }
                    Spacer(minLength: 0)
                }
                if list.isEmpty {
                    EmptyState(systemName: "magnifyingglass", title: tr("loc_none"), message: tr("loc_none_hint"))
                }
                ForEach(list) { spot in
                    spotCard(spot)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
    }

    private func filterChip(_ label: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(AppFont.labelLarge)
                .foregroundColor(selected ? Theme.onPrimaryContainer : Theme.onSurfaceVariant)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Capsule().fill(selected ? Theme.primaryContainer : Color.clear))
                .overlay(Capsule().stroke(selected ? Color.clear : Theme.outline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func spotCard(_ spot: Spot) -> some View {
        let open: Bool = isOpen(spot)
        let isAtm: Bool = spot.type == .atm
        let hoursText: String
        if let h = spot.hours {
            hoursText = String(format: "%02d:00–%02d:00", h.0, h.1)
        } else {
            hoursText = tr("loc_24h")
        }
        let statusText: String = (open ? tr("loc_open_now") : tr("loc_closed")) + " · " + hoursText
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                IconBadge(systemName: isAtm ? "banknote" : "building.columns.fill", tint: isAtm ? Brand.teal : Brand.royal)
                VStack(alignment: .leading, spacing: 2) {
                    Text(spot.name).font(AppFont.titleMedium).foregroundColor(Theme.onSurface)
                    Text(spot.address).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
                }
                Spacer(minLength: 0)
            }
            Text(statusText)
                .font(AppFont.labelLarge)
                .foregroundColor(open ? Brand.mint : Theme.error)
            if !spot.services.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(spot.services, id: \.self) { key in
                            Text(tr(key))
                                .font(AppFont.labelSmall)
                                .foregroundColor(Theme.onSurface)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .overlay(Capsule().stroke(Theme.outline, lineWidth: 1))
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                SecondaryButton(text: tr("loc_directions"), icon: "arrow.triangle.turn.up.right.diamond") {
                    let q = spot.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    openExternalURL("http://maps.apple.com/?ll=\(spot.lat),\(spot.lng)&q=\(q)")
                }
                if let phone = spot.phone {
                    SecondaryButton(text: tr("loc_call"), icon: "phone.fill") {
                        let digits = phone.filter { $0.isNumber || $0 == "+" }
                        openExternalURL("tel:" + digits)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }
}
