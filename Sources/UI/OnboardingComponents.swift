import SwiftUI
import UIKit
import ImageIO

// Port of Android ui/OnboardingComponents.kt: signature pad, attachment rows, date field, check/review rows.

// MARK: - Signature

private let signatureInk = Color(hex: 0x0B1F3A)

/// Free-hand signature pad. State is hoisted (bindings) so the drawing survives moving between wizard steps.
struct SignaturePad: View {
    @Binding var strokes: [[CGPoint]]
    @Binding var size: CGSize

    @State private var current: [CGPoint] = []

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white)
            GeometryReader { geo in
                Canvas { context, _ in
                    let style = StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                    let all: [[CGPoint]] = strokes + [current]
                    for stroke in all where stroke.count > 1 {
                        var path = Path()
                        path.move(to: stroke[0])
                        for point in stroke.dropFirst() { path.addLine(to: point) }
                        context.stroke(path, with: .color(signatureInk), style: style)
                    }
                }
                .contentShape(Rectangle())
                // High priority so the surrounding form does not scroll while signing.
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            current.append(value.location)
                        }
                        .onEnded { _ in
                            if current.count > 2 { strokes.append(current) }
                            current = []
                        }
                )
                .onAppear { size = geo.size }
                .onChange(of: geo.size) { newSize in size = newSize }
            }
            if strokes.isEmpty && current.isEmpty {
                Text(tr("ob_sign_here"))
                    .font(AppFont.bodyMedium)
                    .foregroundColor(Color.gray.opacity(0.7))
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.outline, lineWidth: 1))
    }
}

/// Renders the strokes onto a white bitmap the same size as the pad and returns PNG bytes.
func renderSignature(strokes: [[CGPoint]], size: CGSize) -> Data {
    let width: CGFloat = max(size.width, 1)
    let height: CGFloat = max(size.height, 1)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
    let image: UIImage = renderer.image { rendererContext in
        UIColor.white.setFill()
        rendererContext.fill(CGRect(x: 0, y: 0, width: width, height: height))
        UIColor(red: 11.0 / 255.0, green: 31.0 / 255.0, blue: 58.0 / 255.0, alpha: 1).setStroke()
        for stroke in strokes where stroke.count > 1 {
            let path = UIBezierPath()
            path.lineWidth = 3
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: stroke[0])
            for point in stroke.dropFirst() { path.addLine(to: point) }
            path.stroke()
        }
    }
    return image.pngData() ?? Data()
}

// MARK: - Attachments

/// Decodes a downsampled thumbnail off the main thread.
func loadThumbnail(url: URL?, mime: String?, maxPixel: Int = 320) async -> UIImage? {
    guard let url = url, let mime = mime, mime.hasPrefix("image/") else { return nil }
    return await Task.detached(priority: .userInitiated) { () -> UIImage? in
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }.value
}

/// Thumbnail of a staged/stored image file, with an optional placeholder icon while there is none.
struct ThumbnailView: View {
    var url: URL?
    var mime: String?
    var version: Int64 = 0
    var fill: Bool = true
    var placeholderIcon: String? = nil

    @State private var image: UIImage?

    private var taskKey: String { "\(url?.path ?? "")|\(mime ?? "")|\(version)" }

    var body: some View {
        ZStack {
            if let image = image {
                if fill {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else if let placeholderIcon = placeholderIcon {
                Image(systemName: placeholderIcon).foregroundColor(Theme.onSurfaceVariant).font(.system(size: 22))
            }
        }
        .task(id: taskKey) {
            image = await loadThumbnail(url: url, mime: mime)
        }
    }
}

/// Small outlined action used in attachment rows.
struct OnboardingChipButton: View {
    var text: String
    var icon: String? = nil
    var locator: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = icon { Image(systemName: icon).font(.system(size: 13)) }
                Text(text).font(AppFont.labelMedium)
            }
            .foregroundColor(Theme.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .overlay(Capsule().stroke(Theme.outline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(locator ?? text)
    }
}

/// Minimal wrapping layout (Android `FlowRow`).
struct OnboardingFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth: CGFloat = proposal.width ?? CGFloat.infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = bounds.minX
        var y: CGFloat = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: s.width, height: s.height))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

/// One KYC attachment: thumbnail, status line and Upload / Take photo / Remove actions.
struct AttachmentRow: View {
    var label: String
    var hint: String
    var required: Bool
    var stored: StoredFile?
    var fileURL: URL?
    var kind: String = ""
    var onPick: () -> Void
    var onCamera: () -> Void
    var onRemove: () -> Void

    private var statusText: String {
        if let stored = stored { return tr("kyc_uploaded_file", stored.filename) }
        if required { return tr("kyc_required") + " · " + hint }
        return tr("kyc_optional") + " · " + hint
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surfaceHigh)
                ThumbnailView(url: fileURL, mime: stored?.mime, version: stored?.sizeBytes ?? 0, fill: true,
                              placeholderIcon: stored != nil ? "doc.text.fill" : "camera.fill")
            }
            .frame(width: 76, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityLabel(label)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(label).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                    if stored != nil {
                        Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.mint).font(.system(size: 16))
                    }
                }
                Text(statusText).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
                OnboardingFlowLayout(spacing: 8) {
                    OnboardingChipButton(text: stored == nil ? tr("upload") : tr("replace"), icon: "square.and.arrow.up",
                                         locator: "attach_pick_\(kind)", action: onPick)
                    OnboardingChipButton(text: tr("kyc_take_photo"), icon: "camera",
                                         locator: "attach_camera_\(kind)", action: onCamera)
                    if stored != nil {
                        OnboardingChipButton(text: tr("remove"), locator: "attach_remove_\(kind)", action: onRemove)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Camera

/// Camera capture (Android `TakePicture`). Calls `onImage(nil)` when cancelled.
struct OnboardingCameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage?) -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onImage: (UIImage?) -> Void
        init(onImage: @escaping (UIImage?) -> Void) { self.onImage = onImage }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            onImage(image)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onImage(nil)
        }
    }
}

// MARK: - Form helpers

/// Read-only field that opens a calendar sheet. `value` and the result are ISO yyyy-MM-dd.
struct DateField: View {
    var label: String
    var value: String
    var onValueChange: (String) -> Void
    var range: ClosedRange<Date>
    var initial: Date
    var locator: String? = nil

    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
            Button {
                open = true
            } label: {
                HStack(spacing: 8) {
                    Text(value.isEmpty ? tr("ob_select") : value)
                        .font(AppFont.bodyLarge)
                        .foregroundColor(value.isEmpty ? Theme.onSurfaceVariant : Theme.onSurface)
                    Spacer(minLength: 0)
                    Image(systemName: "calendar").foregroundColor(Theme.onSurfaceVariant)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceLow))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.outline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(locator ?? "date_\(label)")
        }
        .sheet(isPresented: $open) {
            DatePickerSheet(
                start: TimeKit.parseDay(value) ?? initial,
                range: range,
                onCancel: { open = false },
                onConfirm: { date in
                    onValueChange(TimeKit.day(date))
                    open = false
                }
            )
        }
    }
}

private struct DatePickerSheet: View {
    var start: Date
    var range: ClosedRange<Date>
    var onCancel: () -> Void
    var onConfirm: (Date) -> Void

    @State private var selected: Date = Date()

    var body: some View {
        VStack(spacing: 12) {
            DatePicker("", selection: $selected, in: range, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .accessibilityIdentifier("date_picker")
            HStack {
                Button(tr("cancel"), action: onCancel)
                    .accessibilityIdentifier("date_cancel")
                Spacer()
                Button(tr("ok")) { onConfirm(selected) }
                    .font(AppFont.labelLarge)
                    .accessibilityIdentifier("date_ok")
            }
            .padding(.horizontal, 20)
            Spacer(minLength: 0)
        }
        .padding(.top, 16)
        .onAppear {
            let clamped: Date = min(max(start, range.lowerBound), range.upperBound)
            selected = clamped
        }
    }
}

/// Checkbox with a text label; the whole row toggles.
struct CheckRow: View {
    var checked: Bool
    var onChange: (Bool) -> Void
    var text: String
    var locator: String? = nil

    var body: some View {
        Button {
            onChange(!checked)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22))
                    .foregroundColor(checked ? Theme.primary : Theme.onSurfaceVariant)
                Text(text)
                    .font(AppFont.bodyMedium)
                    .foregroundColor(Theme.onSurface)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityValue(checked ? "1" : "0")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(locator ?? "check_\(text)")
    }
}

/// Label above a value; blank values render as an em dash.
struct ReviewLine: View {
    var label: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
            Text(value.isBlank ? "—" : value).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
