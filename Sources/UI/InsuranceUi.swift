import SwiftUI
import UIKit

// =====================================================================================
// Shared building blocks + colour system for the Insurance area (Android InsuranceUi.kt).
// Palette: deep purple + magenta (Expleo Insurance web app).
// =====================================================================================

enum InsColors {
    static let deep = Color(hex: 0x26104A)
    static let deepMid = Color(hex: 0x3E1A7A)
    static let accent = Color(hex: 0xE6007E)
    static let accentDark = Color(hex: 0xB0006A)
    static let tint = Color(hex: 0xF4E8FA)
    static let canvas = Color(hex: 0xF8F4FC)
    static let amber = Color(hex: 0xF5B73B)
    static let coral = Color(hex: 0xE5484D)
    static let blue = Color(hex: 0x5A3BD6)
    static let violet = Color(hex: 0x8E4DDB)
    static let ink = Color(hex: 0x1B1233)
    static let muted = Color(hex: 0x6C6485)
    static let line = Color(hex: 0xE2DCF0)
    static let green = Color(hex: 0x0A7A47)
    static let surfaceVariant = Color(hex: 0xEDE6F5)
    static let error = Color(hex: 0xD93A4A)
    static let errorContainer = Color(hex: 0xFDE8EA)
    static let onErrorContainer = Color(hex: 0x7A1320)
}

// MARK: - Formatting

private func insNumber(_ value: Double, decimals: Int, localeId: String) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: localeId)
    f.numberStyle = .decimal
    f.usesGroupingSeparator = true
    f.minimumFractionDigits = decimals
    f.maximumFractionDigits = decimals
    return f.string(from: NSNumber(value: value)) ?? String(format: "%.\(decimals)f", value)
}

func gbp(_ n: Double) -> String { InsuranceStore.gbp(n) }

func gbp0(_ n: Double) -> String { InsuranceStore.gbp0(n) }

func inr(_ n: Double) -> String { InsuranceStore.inr(n) }

func inr<T: BinaryInteger>(_ n: T) -> String { inr(Double(n)) }

func moneyOf(_ currency: String, _ n: Double) -> String {
    let sign: String = n < 0 ? "-" : ""
    let body: String = insNumber(abs(n), decimals: 2, localeId: "en_GB")
    return currency == "INR" ? "\(sign)₹\(body)" : "\(sign)£\(body)"
}

func limitLabel(_ l: Int) -> String { "£\(l)m" }

func errMsg(_ error: Error) -> String {
    if let e = error as? InsuranceException {
        let m: String = e.message
        return m.isEmpty ? "Something went wrong." : m
    }
    return "Something went wrong."
}

private let insDayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.calendar = Calendar(identifier: .gregorian)
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd"
    return f
}()

private let insDateOutFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.calendar = Calendar(identifier: .gregorian)
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "d MMM yyyy"
    return f
}()

private let insDateTimeOutFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.calendar = Calendar(identifier: .gregorian)
    f.timeZone = TimeZone.current
    f.dateFormat = "d MMM, HH:mm"
    return f
}()

/// "2026-03-04" -> "4 Mar 2026"; blank -> "–"; unparsable -> the input.
func fmtDate(_ iso: String?) -> String {
    guard let iso = iso, !iso.trimmingCharacters(in: .whitespaces).isEmpty else { return "–" }
    let head: String = String(iso.prefix(10))
    if let d = insDayFormatter.date(from: head) { return insDateOutFormatter.string(from: d) }
    return iso
}

/// ISO-8601 instant -> "4 Mar, 14:05"; unparsable -> the input.
func fmtDateTime(_ iso: String) -> String {
    if let d = TimeKit.parseInstant(iso) { return insDateTimeOutFormatter.string(from: d) }
    return iso
}

func insCapitalised(_ s: String) -> String {
    guard let first = s.first else { return s }
    return String(first).uppercased() + s.dropFirst()
}

func insColor(_ status: String) -> Color {
    switch status {
    case "quoted": return InsColors.blue
    case "accepted", "active", "approved", "settled", "purchased", "paid": return InsColors.green
    case "referred", "assessing", "received", "upcoming", "accrued", "suspended": return Color(hex: 0xB7791F)
    default: return InsColors.coral // declined, expired, cancelled
    }
}

// MARK: - Layout

/// Scrolling page with the insurance padding (Android InsPage).
struct InsPage<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(InsColors.canvas)
    }
}

/// Card with optional accent bar and tap action (Android InsCard).
struct InsCard<Content: View>: View {
    var accent: Color? = nil
    var tag: String? = nil
    var onClick: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    private var inner: some View {
        HStack(spacing: 0) {
            if let accent = accent {
                Rectangle().fill(accent).frame(width: 5)
            }
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(InsColors.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 3, y: 1)
    }

    var body: some View {
        if let onClick = onClick {
            Button(action: onClick) { inner }
                .buttonStyle(.plain)
                .accessibilityIdentifier(tag ?? "ins_card")
        } else if let tag = tag {
            inner.accessibilityIdentifier(tag)
        } else {
            inner
        }
    }
}

/// Gradient hero used at the top of the home screen and as a brand banner (Android InsHero).
struct InsHero<Content: View>: View {
    var tag: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let base = ZStack(alignment: .topLeading) {
            LinearGradient(colors: [InsColors.deep, InsColors.deepMid, InsColors.accentDark],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { ctx, size in
                let m: CGFloat = min(size.width, size.height)
                func circle(_ color: Color, _ radius: CGFloat, _ cx: CGFloat, _ cy: CGFloat) {
                    let rect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(color))
                }
                circle(Color.white.opacity(0.06), m * 0.55, size.width * 0.95, size.height * 0.05)
                circle(Color.white.opacity(0.05), m * 0.40, size.width * 0.75, size.height * 1.0)
                circle(InsColors.amber.opacity(0.18), m * 0.18, size.width * 0.12, size.height * 0.95)
            }
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(shape)
        if let tag = tag {
            base.accessibilityIdentifier(tag)
        } else {
            base
        }
    }
}

struct InsProductTile: View {
    var icon: String
    var title: String
    var subtitle: String
    var color: Color
    var tag: String
    var onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            VStack(alignment: .leading, spacing: 10) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(color.opacity(0.14))
                    .frame(width: 46, height: 46)
                    .overlay(Image(systemName: icon).font(.system(size: 22)).foregroundColor(color))
                Text(title).font(AppFont.titleSmall).fontWeight(.bold).foregroundColor(InsColors.ink)
                    .multilineTextAlignment(.leading)
                Text(subtitle).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(InsColors.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.05), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(tag)
    }
}

struct InsPill: View {
    var text: String
    var color: Color

    var body: some View {
        Text(insCapitalised(text))
            .font(AppFont.labelSmall)
            .foregroundColor(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.13)))
    }
}

struct InsStatus: View {
    var status: String

    var body: some View {
        InsPill(text: status, color: insColor(status))
    }
}

struct InsRow: View {
    var label: String
    var value: String
    var bold: Bool = false
    var color: Color? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(AppFont.bodyMedium)
                .foregroundColor(Theme.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .font(AppFont.bodyMedium)
                .fontWeight(bold ? .bold : .medium)
                .foregroundColor(color ?? InsColors.ink)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}

struct InsSectionTitle: View {
    var text: String

    var body: some View {
        Text(text)
            .font(AppFont.titleMedium)
            .fontWeight(.bold)
            .foregroundColor(InsColors.deep)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InsFieldError: View {
    var message: String?

    var body: some View {
        if let message = message {
            Text(message).font(AppFont.bodySmall).foregroundColor(InsColors.error)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Outlined field with label, error/hint text and a test tag (Android InsField).
struct InsField: View {
    var label: String
    @Binding var text: String
    var error: String?
    var tag: String
    var keyboard: UIKeyboardType = .default
    var minLines: Int = 1
    var hint: String? = nil
    var secure: Bool = false

    private var capitalization: TextInputAutocapitalization {
        keyboard == .emailAddress ? TextInputAutocapitalization.never : TextInputAutocapitalization.sentences
    }

    var body: some View {
        let message: String? = error ?? hint
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(AppFont.labelMedium).foregroundColor(error != nil ? InsColors.error : InsColors.muted)
            Group {
                if secure {
                    SecureField("", text: $text)
                        .keyboardType(keyboard)
                } else if minLines > 1 {
                    TextField("", text: $text, axis: .vertical)
                        .lineLimit(minLines...(minLines + 4))
                        .keyboardType(keyboard)
                } else {
                    TextField("", text: $text)
                        .keyboardType(keyboard)
                }
            }
            .font(AppFont.bodyLarge)
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled(keyboard != .default)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(error != nil ? InsColors.error : InsColors.line, lineWidth: error != nil ? 2 : 1))
            .accessibilityIdentifier(tag)
            if let message = message {
                Text(message).font(AppFont.bodySmall)
                    .foregroundColor(error != nil ? InsColors.error : InsColors.muted)
            }
        }
    }
}

// MARK: - Buttons (insurance accent colour)

struct InsPrimaryButton: View {
    var text: String
    var icon: String? = nil
    var enabled: Bool = true
    var fullWidth: Bool = true
    var tag: String? = nil
    var action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            HStack(spacing: 8) {
                if let icon = icon { Image(systemName: icon) }
                Text(text).font(AppFont.labelLarge)
            }
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: 54)
            .padding(.horizontal, fullWidth ? 0 : 24)
            .foregroundColor(.white)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(enabled ? InsColors.accent : InsColors.accent.opacity(0.4)))
        }
        .disabled(!enabled)
        if let tag = tag {
            button.accessibilityIdentifier(tag)
        } else {
            button
        }
    }
}

struct InsSecondaryButton: View {
    var text: String
    var icon: String? = nil
    var enabled: Bool = true
    var fullWidth: Bool = true
    var tag: String? = nil
    var action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            HStack(spacing: 8) {
                if let icon = icon { Image(systemName: icon) }
                Text(text).font(AppFont.labelLarge)
            }
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: 54)
            .padding(.horizontal, fullWidth ? 0 : 24)
            .foregroundColor(enabled ? InsColors.accent : InsColors.muted)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(enabled ? InsColors.accent.opacity(0.5) : InsColors.line, lineWidth: 1.5))
        }
        .disabled(!enabled)
        if let tag = tag {
            button.accessibilityIdentifier(tag)
        } else {
            button
        }
    }
}

struct InsDangerButton: View {
    var text: String
    var tag: String
    var action: () -> Void

    var body: some View {
        InsSecondaryButton(text: text, icon: "trash", tag: tag, action: action)
    }
}

// MARK: - Choice card, stepper, banner

/// Tappable choice card used for plans / cover levels (Android InsChoiceCard).
struct InsChoiceCard: View {
    var title: String
    var subtitle: String
    var trailing: String? = nil
    var selected: Bool
    var tag: String
    var onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 20))
                    .foregroundColor(selected ? InsColors.accent : InsColors.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.titleSmall).fontWeight(.bold).foregroundColor(InsColors.ink)
                    Text(subtitle).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let trailing = trailing {
                    Text(trailing).font(AppFont.labelLarge).fontWeight(.bold).foregroundColor(InsColors.deep)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(selected ? InsColors.tint : Color.white))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(selected ? InsColors.accent : InsColors.line, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(tag)
    }
}

/// Step indicator for multi-step flows (Android InsStepper).
struct InsStepper: View {
    var steps: [String]
    var current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { pair in
                let i: Int = pair.offset
                let active: Bool = i == current
                let reached: Bool = i <= current
                VStack(spacing: 4) {
                    Capsule().fill(reached ? InsColors.accent : InsColors.line).frame(height: 5)
                    Text(pair.element)
                        .font(AppFont.labelSmall)
                        .fontWeight(active ? .bold : .regular)
                        .foregroundColor(active ? InsColors.deep : InsColors.muted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct InsBanner: View {
    var text: String
    var color: Color = InsColors.accent
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let icon = icon {
                Image(systemName: icon).font(.system(size: 18)).foregroundColor(color)
            }
            Text(text).font(AppFont.bodySmall).foregroundColor(InsColors.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(color.opacity(0.12)))
    }
}

// MARK: - Dialogs (custom overlay so every control carries a stable accessibility id)

/// Centered dialog presented over the current screen.
struct InsDialogModifier<DialogContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    var title: String
    @ViewBuilder var dialogContent: () -> DialogContent

    func body(content: Content) -> some View {
        content.overlay(
            Group {
                if isPresented {
                    ZStack {
                        Color.black.opacity(0.4)
                            .ignoresSafeArea()
                            .onTapGesture { isPresented = false }
                        VStack(alignment: .leading, spacing: 14) {
                            Text(title).font(AppFont.titleLarge).foregroundColor(InsColors.ink)
                            ScrollView {
                                VStack(alignment: .leading, spacing: 10) {
                                    dialogContent()
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 420)
                        }
                        .padding(22)
                        .frame(maxWidth: 420)
                        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white))
                        .padding(24)
                    }
                    .accessibilityElement(children: .contain)
                }
            }
        )
    }
}

extension View {
    func insDialog<D: View>(isPresented: Binding<Bool>, title: String, @ViewBuilder content: @escaping () -> D) -> some View {
        modifier(InsDialogModifier(isPresented: isPresented, title: title, dialogContent: content))
    }

    /// Confirmation dialog: Cancel + a red confirm button tagged `ins_confirm_yes` (Android InsConfirm).
    func insConfirm(isPresented: Binding<Bool>, title: String, text: String, confirmLabel: String, onConfirm: @escaping () -> Void) -> some View {
        insDialog(isPresented: isPresented, title: title) {
            Text(text).font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { isPresented.wrappedValue = false }
                    .font(AppFont.labelLarge)
                    .foregroundColor(InsColors.accent)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .accessibilityIdentifier("ins_confirm_no")
                Button(confirmLabel) { onConfirm() }
                    .font(AppFont.labelLarge)
                    .foregroundColor(InsColors.coral)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .accessibilityIdentifier("ins_confirm_yes")
            }
        }
    }
}

/// Policy document picker dialog (Android InsDocsDialog). Presented by the caller via `.insDocsDialog`.
extension View {
    func insDocsDialog(isPresented: Binding<Bool>, onPick: @escaping (String) -> Void) -> some View {
        insDialog(isPresented: isPresented, title: "Policy documents") {
            ForEach(InsuranceDocs.KINDS, id: \.0) { entry in
                let kind: String = entry.0
                Button {
                    onPick(kind)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.richtext").foregroundColor(InsColors.coral)
                        Text(entry.1)
                            .font(AppFont.bodyLarge)
                            .fontWeight(kind == "pack" ? .bold : .regular)
                            .foregroundColor(InsColors.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ins_doc_\(kind)")
            }
            HStack {
                Spacer()
                Button("Close") { isPresented.wrappedValue = false }
                    .font(AppFont.labelLarge)
                    .foregroundColor(InsColors.accent)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .accessibilityIdentifier("ins_doc_close")
            }
        }
    }
}

// MARK: - Sharing generated PDFs

/// Opens the iOS share sheet for a generated file (Android sharePdf).
func insSharePdf(_ url: URL) {
    DispatchQueue.main.async {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window: UIWindow? = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
        guard var top: UIViewController = window?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        top.present(vc, animated: true)
    }
}
