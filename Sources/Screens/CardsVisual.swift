import SwiftUI

// Shared helpers + the card face for the Cards feature (port of Android ui/CardsScreen.kt helpers).

struct CardMerchant: Hashable {
    var key: String
    var nameKey: String
    var international: Bool = false
}

enum CardsKit {
    static let spendCategories: Set<String> = ["shopping", "dining", "travel", "transport", "entertainment", "health", "groceries", "utilities", "fees"]
    static let maxLocalCards: Int = 5
    static let maxMonthlyLimit: Int64 = 1_000_000 * 100

    static let merchants: [CardMerchant] = [
        CardMerchant(key: "coffee", nameKey: "merch_coffee"),
        CardMerchant(key: "supermarket", nameKey: "merch_supermarket"),
        CardMerchant(key: "online", nameKey: "merch_online"),
        CardMerchant(key: "airline", nameKey: "merch_airline"),
        CardMerchant(key: "overseas", nameKey: "merch_overseas", international: true),
        CardMerchant(key: "atm", nameKey: "merch_atm"),
    ]

    /// "12,5" / "12.5" -> minor units; nil when not a positive number.
    static func parseMinor(_ text: String) -> Int64? {
        let cleaned = text.trimmed.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value > 0 else { return nil }
        return Int64((value * 100).rounded())
    }

    /// Minor units -> editable text ("1000" / "12.5").
    static func limitText(_ minor: Int64) -> String {
        if minor % 100 == 0 { return String(minor / 100) }
        return String(Double(minor) / 100.0)
    }

    static func last4(_ card: BankCard) -> String {
        let digits: String = String(card.maskedPan.filter { $0.isNumber })
        return String(digits.suffix(4))
    }

    static func cardName(_ card: BankCard) -> String {
        return "\(cardTypeLabel(card.type)) •••• \(last4(card))"
    }

    static func notify(_ titleKey: String, _ body: String) {
        addInbox("card", tr(titleKey), body)
    }

    /// Local cards keep their own status; server cards get a local override (blocked / cancelled / ...).
    static func setStatus(_ store: CardStore, _ card: BankCard, _ status: String) {
        if var local = store.localCards().first(where: { $0.id == card.id }) {
            local.status = status
            store.updateLocalCard(local)
        } else {
            var s = store.settings(cardId: card.id)
            s.statusOverride = status
            store.saveSettings(s)
        }
    }

    static func startOfDay() -> Date {
        return TimeKit.calendar.startOfDay(for: Date())
    }

    static func startOfMonth() -> Date {
        let cal = TimeKit.calendar
        let comps = cal.dateComponents([.year, .month], from: Date())
        return cal.date(from: comps) ?? cal.startOfDay(for: Date())
    }

    static func declineLabel(_ code: String) -> String {
        switch code {
        case "not_active": return tr("decline_not_active")
        case "online_off": return tr("decline_online")
        case "contactless_off": return tr("decline_contactless")
        case "atm_off": return tr("decline_atm")
        case "international_off": return tr("decline_international")
        case "daily_limit": return tr("decline_daily")
        case "monthly_limit": return tr("decline_monthly")
        default: return code
        }
    }

    static func channelLabel(_ channel: String) -> String {
        switch channel {
        case "contactless": return tr("channel_contactless")
        case "online": return tr("channel_online")
        case "atm": return tr("channel_atm")
        default: return tr("channel_pos")
        }
    }

    static func controlLabel(_ key: String) -> String {
        switch key {
        case "online": return tr("ctl_online")
        case "contactless": return tr("ctl_contactless")
        case "atm": return tr("ctl_atm")
        default: return tr("ctl_international")
        }
    }

    static func eventLabel(_ code: String, _ arg: String) -> String {
        switch code {
        case "created": return tr("ev_created")
        case "activated": return tr("ev_activated")
        case "frozen": return tr("ev_frozen")
        case "unfrozen": return tr("ev_unfrozen")
        case "blocked": return tr("ev_blocked")
        case "cancelled": return tr("ev_cancelled")
        case "replaced": return tr("ev_replaced")
        case "replacement": return tr("ev_replacement")
        case "pin_set": return tr("ev_pin")
        case "limits": return tr("ev_limits")
        case "control":
            let parts: [String] = arg.components(separatedBy: ":")
            let key: String = parts.first ?? ""
            let on: Bool = parts.count > 1 && parts[1] == "1"
            return tr(on ? "ev_control_on" : "ev_control_off", controlLabel(key))
        default: return code
        }
    }

    /// "Just now" / "5 min ago" / "3 h ago" / medium date.
    static func relativeTime(_ iso: String) -> String {
        guard let at = TimeKit.parseInstant(iso) else { return "" }
        let minutes: Int = Int(Date().timeIntervalSince(at) / 60)
        if minutes < 1 { return tr("time_just_now") }
        if minutes < 60 { return tr("time_min_ago", minutes) }
        if minutes < 60 * 24 { return tr("time_hours_ago", minutes / 60) }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        f.locale = Locale(identifier: Localizer.shared.language)
        return f.string(from: at)
    }

    static func newLocalId() -> String {
        return "lcrd_\(Int64(Date().timeIntervalSince1970 * 1000))"
    }
}

private func cardFaceGradient(_ card: BankCard, _ index: Int) -> LinearGradient {
    let colors: [Color]
    if card.status.lowercased() != "active" {
        colors = [Color(hex: 0x4B5563), Color(hex: 0x1F2937)]
    } else if card.type.lowercased() == "credit" {
        colors = [Color(hex: 0x1B1035), Color(hex: 0x4C2A9A), Brand.violet]
    } else if index % 2 == 1 {
        colors = [Color(hex: 0x053B3A), Color(hex: 0x0C7C73), Brand.teal]
    } else {
        colors = [Brand.navy, Brand.navyMid, Brand.royal]
    }
    return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// The card face. `details` (full PAN + CVV) is shown only after the user reveals them.
struct BankCardVisual: View {
    let card: BankCard
    let brand: String
    let index: Int
    var details: (pan: String, cvv: String)? = nil

    private var overlayText: String? {
        switch card.status.lowercased() {
        case "frozen": return tr("card_frozen")
        case "inactive": return tr("card_not_activated")
        case "blocked": return tr("card_blocked")
        case "cancelled": return tr("card_cancelled")
        default: return nil
        }
    }

    private var panText: String {
        if let d = details { return CardStore.formatPan(d.pan) }
        return card.maskedPan
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous).fill(cardFaceGradient(card, index))
            Canvas { ctx, size in
                let c = CGPoint(x: size.width * 0.92, y: size.height * 0.10)
                for i in 1...4 {
                    let r = size.width * (0.12 + CGFloat(i) * 0.11)
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                               with: .color(Color.white.opacity(0.08)), lineWidth: 1.5)
                }
                let r2 = size.width * 0.28
                ctx.fill(Path(ellipseIn: CGRect(x: -r2, y: size.height - r2, width: r2 * 2, height: r2 * 2)),
                         with: .color(Color.white.opacity(0.06)))
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))

            VStack(alignment: .leading) {
                HStack {
                    Text(tr("app_name").uppercased())
                        .font(.system(size: 12, weight: .bold))
                        .tracking(1.5)
                        .foregroundColor(.white)
                    Spacer()
                    StatusPill(status: card.status)
                        .background(Capsule().fill(Color.white))
                }
                Spacer()
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(LinearGradient(colors: [Color(hex: 0xFFE08A), Color(hex: 0xD9A441)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 44, height: 32)
                    Image(systemName: "wave.3.right")
                        .font(.system(size: 22))
                        .foregroundColor(Color.white.opacity(0.85))
                }
                Spacer()
                Text(panText)
                    .font(.system(size: 21, weight: .medium, design: .monospaced))
                    .tracking(2)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityIdentifier("card_pan_\(card.id)")
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("card_holder")).font(AppFont.labelSmall).foregroundColor(Color.white.opacity(0.6))
                        Text(card.holderName.uppercased()).font(AppFont.labelLarge).foregroundColor(.white).lineLimit(1)
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("card_expires")).font(AppFont.labelSmall).foregroundColor(Color.white.opacity(0.6))
                        Text(card.expiry).font(AppFont.labelLarge).foregroundColor(.white)
                    }
                    .padding(.trailing, 12)
                    if let d = details {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CVV").font(AppFont.labelSmall).foregroundColor(Color.white.opacity(0.6))
                            Text(d.cvv).font(AppFont.labelLarge).foregroundColor(.white)
                                .accessibilityIdentifier("card_cvv_\(card.id)")
                        }
                        .padding(.trailing, 12)
                    }
                    brandMark
                }
                .padding(.top, 10)
            }
            .padding(22)

            if let text = overlayText {
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(hex: 0x111827).opacity(0.40))
                VStack(spacing: 8) {
                    Circle().fill(Color.white.opacity(0.18)).frame(width: 56, height: 56)
                        .overlay(Image(systemName: card.status.lowercased() == "cancelled" ? "nosign" : "lock.fill")
                            .font(.system(size: 26)).foregroundColor(.white))
                    Text(text).font(AppFont.titleSmall).foregroundColor(.white)
                }
            }
        }
        .aspectRatio(1.586, contentMode: .fit)
        .shadow(color: Brand.navy.opacity(0.35), radius: 12, y: 6)
    }

    @ViewBuilder
    private var brandMark: some View {
        if brand == "visa" {
            Text("VISA")
                .font(.system(size: 20, weight: .heavy))
                .italic()
                .foregroundColor(.white)
        } else {
            ZStack(alignment: .leading) {
                Circle().fill(Color(hex: 0xEB5757).opacity(0.95)).frame(width: 30, height: 30)
                Circle().fill(Brand.amber.opacity(0.9)).frame(width: 30, height: 30).offset(x: 16)
            }
            .frame(width: 46, height: 30)
        }
    }
}
