import SwiftUI
import PhotosUI
import UIKit

// Port of Android ui/ChequesScreen.kt: cheque deposit, chequebook order, stop payment and history.
// Data lives in `Services.shared.serviceStore` (on-device); accounts come from `ApiClient`.

private let stopReasons: [String] = ["lost", "stolen", "damaged", "dispute", "other"]

private func chqDigits(_ s: String, max: Int) -> String {
    String(s.filter { $0 >= "0" && $0 <= "9" }.prefix(max))
}

private func chqDecimal(_ s: String) -> String {
    s.filter { ($0 >= "0" && $0 <= "9") || $0 == "." }
}

private func chqReasonLabel(_ key: String) -> String {
    switch key {
    case "lost": return tr("chq_r_lost")
    case "stolen": return tr("chq_r_stolen")
    case "damaged": return tr("chq_r_damaged")
    case "dispute": return tr("chq_r_dispute")
    default: return tr("chq_r_other")
    }
}

struct ChequesScreen: View {
    var body: some View {
        Loadable(
            key: "cheque-accounts",
            load: { () async -> Result<[Account], AppError> in
                return await apiCall { () async throws -> [Account] in
                    try await ApiClient.shared.accounts(page: 1, pageSize: 100).items
                }
            }
        ) { (accounts: [Account]) in
            if accounts.isEmpty {
                EmptyState(systemName: "doc.text", title: tr("chq_no_accounts"), message: "")
            } else {
                ChequesContent(accounts: accounts)
            }
        }
    }
}

private struct ChequesContent: View {
    var accounts: [Account]

    private let store: ServiceStore = Services.shared.serviceStore

    @State private var tab = 0
    @State private var items: [ChequeItem] = []
    @State private var error: String?
    @State private var notice: String?

    // deposit form
    @State private var depAccount: String
    @State private var number = ""
    @State private var drawer = ""
    @State private var bank = ""
    @State private var amount = ""
    @State private var chequeDate = ""
    @State private var draftId: String
    @State private var front: StoredFile?
    @State private var back: StoredFile?
    @State private var pendingSide: String?
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?

    // chequebook form
    @State private var bookAccount: String
    @State private var leaves = "25"
    @State private var address: String

    // stop form
    @State private var stopAccount: String
    @State private var stopNumber = ""
    @State private var reason = "lost"

    init(accounts: [Account]) {
        self.accounts = accounts
        let first: String = accounts.first?.id ?? ""
        _depAccount = State(initialValue: first)
        _bookAccount = State(initialValue: first)
        _stopAccount = State(initialValue: first)
        _draftId = State(initialValue: Services.shared.serviceStore.newChequeId())
        var initialAddress = ""
        if let p = Services.shared.localAccounts.activeUser()?.profile, !p.street.isBlank {
            initialAddress = "\(p.street), \(p.postcode) \(p.city)"
        }
        _address = State(initialValue: initialAddress)
    }

    // MARK: helpers

    private var accountOptions: [(String, String)] {
        accounts.map { ($0.id, $0.name + " · " + maskIban($0.iban)) }
    }

    private func accountLabel(_ id: String) -> String {
        accountOptions.first(where: { $0.0 == id })?.1 ?? tr("ob_select")
    }

    private func accountName(_ id: String) -> String {
        accounts.first(where: { $0.id == id })?.name ?? ""
    }

    private func clearMessages() {
        error = nil
        notice = nil
    }

    // MARK: body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScreenHeader(title: tr("chq_title"), subtitle: tr("chq_subtitle"))
                SegmentedTabs(
                    options: [tr("chq_tab_deposit"), tr("chq_tab_book"), tr("chq_tab_stop"), tr("chq_tab_history")],
                    selected: Binding(get: { tab }, set: { tab = $0; clearMessages() })
                )
                ErrorBanner(message: error)
                SuccessBanner(message: notice)

                if tab == 0 {
                    depositForm
                } else if tab == 1 {
                    bookForm
                } else if tab == 2 {
                    stopForm
                } else {
                    historyList
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
        // Cheques clear and chequebooks ship over time; keep the list fresh while the screen is open.
        .task {
            items = store.settle()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if Task.isCancelled { break }
                items = store.settle()
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { (item: PhotosPickerItem?) in
            guard let item = item else { return }
            handlePhoto(item)
        }
        .fullScreenCover(isPresented: $showCamera) {
            ChequeCameraPicker { (image: UIImage?) in
                handleCamera(image)
            }
            .ignoresSafeArea()
        }
    }

    // MARK: deposit

    private var depositForm: some View {
        let frontFile: URL? = store.chequeImage(chequeId: draftId, side: "front")
        let backFile: URL? = store.chequeImage(chequeId: draftId, side: "back")
        let today: Date = TimeKit.calendar.startOfDay(for: Date())
        let earliest: Date = TimeKit.calendar.date(byAdding: .month, value: -6, to: today) ?? today
        return VStack(alignment: .leading, spacing: 12) {
            if !Services.shared.localAccounts.hasActiveUser() {
                Text(tr("chq_demo_note")).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            }
            Selector(label: tr("account"), selectedLabel: accountLabel(depAccount), options: accountOptions,
                     locator: "chq_deposit_account", onSelected: { depAccount = $0 })
            AppTextField(label: tr("chq_number"), text: $number, locator: "chq_number", keyboard: .numberPad)
                .onChange(of: number) { (v: String) in
                    let f = chqDigits(v, max: 8)
                    if f != v { number = f }
                }
            AppTextField(label: tr("chq_drawer"), text: $drawer, locator: "chq_drawer")
            AppTextField(label: tr("chq_bank"), text: $bank, locator: "chq_bank")
            AppTextField(label: tr("chq_amount"), text: $amount, locator: "chq_amount", keyboard: .decimalPad)
                .onChange(of: amount) { (v: String) in
                    let f = chqDecimal(v)
                    if f != v { amount = f }
                }
            ChequeDateField(label: tr("chq_date"), value: $chequeDate, earliest: earliest, latest: today)
            ChequeAttachmentRow(
                label: tr("chq_front"), hint: tr("chq_hint_img"), required: true,
                stored: front, fileURL: frontFile,
                onPick: { pendingSide = "front"; showPhotoPicker = true },
                onCamera: { capture("front") },
                onRemove: { store.removeChequeImage(chequeId: draftId, side: "front"); front = nil }
            )
            ChequeAttachmentRow(
                label: tr("chq_back"), hint: tr("chq_hint_img"), required: true,
                stored: back, fileURL: backFile,
                onPick: { pendingSide = "back"; showPhotoPicker = true },
                onCamera: { capture("back") },
                onRemove: { store.removeChequeImage(chequeId: draftId, side: "back"); back = nil }
            )
            PrimaryButton(text: tr("chq_deposit_btn"), icon: "banknote") { deposit() }
                .accessibilityIdentifier("chq_deposit_btn")
        }
    }

    private func attach(side: String, data: Data, filename: String, mime: String) {
        error = nil
        do {
            let file: StoredFile = try store.attachChequeImage(chequeId: draftId, side: side, data: data, filename: filename, mime: mime)
            if side == "front" { front = file } else { back = file }
        } catch {
            self.error = errorMessage(error)
        }
    }

    private func handlePhoto(_ item: PhotosPickerItem) {
        let side: String? = pendingSide
        pendingSide = nil
        photoItem = nil
        guard let side = side else { return }
        error = nil
        Task { @MainActor in
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    error = tr("kyc_file_read_error")
                    return
                }
                attach(side: side, data: data, filename: "cheque-\(side).jpg", mime: "image/jpeg")
            } catch {
                self.error = tr("kyc_file_read_error")
            }
        }
    }

    private func capture(_ side: String) {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            pendingSide = side
            showCamera = true
        } else {
            error = tr("kyc_camera_unavailable")
        }
    }

    private func handleCamera(_ image: UIImage?) {
        let side: String? = pendingSide
        pendingSide = nil
        guard let side = side, let image = image, let data = image.jpegData(compressionQuality: 0.85) else { return }
        attach(side: side, data: data, filename: "cheque-\(side).jpg", mime: "image/jpeg")
    }

    private func deposit() {
        clearMessages()
        let minor: Int64 = Int64(((Double(amount) ?? 0.0) * 100.0).rounded())
        let cal = TimeKit.calendar
        let today: Date = cal.startOfDay(for: Date())
        let earliest: Date = cal.date(byAdding: .month, value: -6, to: today) ?? today
        let date: Date? = TimeKit.parseDay(chequeDate)
        let trimmedNumber: String = number.trimmed
        var msg: String? = nil
        if !fullMatch(trimmedNumber, "\\d{6,8}") {
            msg = tr("chq_err_number")
        } else if drawer.isBlank || bank.isBlank {
            msg = tr("chq_err_fields")
        } else if minor <= 0 || minor > 100_000_000 {
            msg = tr("chq_err_amount")
        } else if date == nil || date! > today || date! < earliest {
            msg = tr("chq_err_date")
        } else if front == nil || back == nil {
            msg = tr("chq_err_images")
        } else if items.contains(where: { $0.kind == "deposit" && $0.number == trimmedNumber }) {
            msg = tr("chq_err_dup")
        }
        if let m = msg {
            error = m
            return
        }
        guard let account = accounts.first(where: { $0.id == depAccount }) else { return }
        let id: String = draftId
        var files: [StoredFile] = []
        if let f = front { files.append(f) }
        if let b = back { files.append(b) }
        let item = ChequeItem(
            id: id, kind: "deposit", accountId: account.id, createdAt: TimeKit.nowInstant(), status: "clearing",
            number: trimmedNumber, party: drawer.trimmed, bank: bank.trimmed, chequeDate: chequeDate,
            amountMinor: minor, currency: account.currency, files: files
        )
        Task { @MainActor in
            await requestApproval {
                store.addCheque(item)
                addInbox("account", tr("chq_title"), tr("chq_deposit_ok", trimmedNumber))
                notice = tr("chq_deposit_ok", trimmedNumber)
                number = ""
                drawer = ""
                bank = ""
                amount = ""
                chequeDate = ""
                front = nil
                back = nil
                draftId = store.newChequeId()
                items = store.settle()
                tab = 3
            }
        }
    }

    // MARK: chequebook

    private var bookForm: some View {
        let leafCount: Int = Int(leaves) ?? 25
        return VStack(alignment: .leading, spacing: 12) {
            Selector(label: tr("account"), selectedLabel: accountLabel(bookAccount), options: accountOptions,
                     locator: "chq_book_account", onSelected: { bookAccount = $0 })
            Selector(
                label: tr("chq_leaves"), selectedLabel: tr("chq_leaves_n", leafCount),
                options: ["25", "50"].map { (v: String) -> (String, String) in (v, tr("chq_leaves_n", Int(v) ?? 25)) },
                locator: "chq_leaves", onSelected: { leaves = $0 }
            )
            addressField
            PrimaryButton(text: tr("chq_order_btn"), icon: "book.fill") { order() }
                .accessibilityIdentifier("chq_order_btn")
        }
    }

    private var addressField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("chq_address")).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
            TextField("", text: $address, axis: .vertical)
                .lineLimit(2...4)
                .font(AppFont.bodyLarge)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceLow))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.outline, lineWidth: 1))
                .accessibilityIdentifier("chq_address")
        }
    }

    private func order() {
        clearMessages()
        if address.isBlank {
            error = tr("chq_err_address")
            return
        }
        store.addCheque(ChequeItem(
            id: store.newChequeId(), kind: "chequebook", accountId: bookAccount, createdAt: TimeKit.nowInstant(),
            status: "requested", leaves: Int(leaves) ?? 25, address: address.trimmed
        ))
        notice = tr("chq_order_ok")
        items = store.settle()
        tab = 3
    }

    // MARK: stop payment

    private var stopForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("chq_stop_note")).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            Selector(label: tr("account"), selectedLabel: accountLabel(stopAccount), options: accountOptions,
                     locator: "chq_stop_account", onSelected: { stopAccount = $0 })
            AppTextField(label: tr("chq_number"), text: $stopNumber, locator: "chq_stop_number", keyboard: .numberPad)
                .onChange(of: stopNumber) { (v: String) in
                    let f = chqDigits(v, max: 8)
                    if f != v { stopNumber = f }
                }
            Selector(
                label: tr("chq_reason"), selectedLabel: chqReasonLabel(reason),
                options: stopReasons.map { (r: String) -> (String, String) in (r, chqReasonLabel(r)) },
                locator: "chq_reason", onSelected: { reason = $0 }
            )
            PrimaryButton(text: tr("chq_stop_btn"), icon: "nosign") { stop() }
                .accessibilityIdentifier("chq_stop_btn")
        }
    }

    private func stop() {
        clearMessages()
        let n: String = stopNumber.trimmed
        if !fullMatch(n, "\\d{6,8}") {
            error = tr("chq_err_number")
        } else if items.contains(where: { $0.kind == "stop" && $0.number == n }) {
            error = tr("chq_err_dup")
        } else {
            let accountId: String = stopAccount
            let why: String = reason
            Task { @MainActor in
                await requestApproval {
                    store.addCheque(ChequeItem(
                        id: store.newChequeId(), kind: "stop", accountId: accountId, createdAt: TimeKit.nowInstant(),
                        status: "stopped", number: n, reason: why
                    ))
                    notice = tr("chq_stop_ok", n)
                    stopNumber = ""
                    items = store.settle()
                    tab = 3
                }
            }
        }
    }

    // MARK: history

    private var historyList: some View {
        VStack(alignment: .leading, spacing: 12) {
            if items.isEmpty {
                EmptyState(systemName: "doc.text", title: tr("chq_history_empty"), message: tr("chq_history_hint"))
            }
            ForEach(items) { item in
                ChequeCard(item: item, accountName: accountName(item.accountId))
            }
        }
    }
}

// MARK: - History card

private struct ChequeCard: View {
    var item: ChequeItem
    var accountName: String

    private var style: (String, String, String) {
        switch item.kind {
        case "deposit":
            return ("banknote", tr("chq_item_deposit", item.number), formatMinor(item.amountMinor, item.currency) + " · " + item.party)
        case "chequebook":
            return ("book.fill", tr("chq_item_book", item.leaves), item.address)
        default:
            return ("nosign", tr("chq_item_stop", item.number), chqReasonLabel(item.reason))
        }
    }

    private var statusText: String {
        switch item.status {
        case "clearing": return tr("chq_st_clearing")
        case "cleared": return tr("chq_st_cleared")
        case "requested": return tr("chq_st_requested")
        case "dispatched": return tr("chq_st_dispatched")
        case "delivered": return tr("chq_st_delivered")
        default: return tr("chq_st_stopped")
        }
    }

    var body: some View {
        let s = style
        HStack(spacing: 14) {
            IconBadge(systemName: s.0, tint: item.kind == "stop" ? Brand.rose : Brand.royal)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.1).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                Text(s.2).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
                Text(accountName + " · " + String(item.createdAt.prefix(10)))
                    .font(AppFont.labelSmall).foregroundColor(Theme.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            Text(statusText)
                .font(AppFont.labelLarge)
                .foregroundColor(item.status == "stopped" ? Theme.error : Brand.mint)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cheque_\(item.id)")
    }
}

// MARK: - Image attachment row (Android AttachmentRow)

private struct ChequeAttachmentRow: View {
    var label: String
    var hint: String
    var required: Bool
    var stored: StoredFile?
    var fileURL: URL?
    var onPick: () -> Void
    var onCamera: () -> Void
    var onRemove: () -> Void

    private var thumbnail: UIImage? {
        guard stored != nil, let url = fileURL else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    private var infoText: String {
        if let s = stored { return tr("kyc_uploaded_file", s.filename) }
        return (required ? tr("kyc_required") : tr("kyc_optional")) + " · " + hint
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.surfaceHigh)
                .frame(width: 76, height: 76)
                .overlay(thumbContent)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(label).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                    if stored != nil {
                        Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.mint).font(.system(size: 16))
                    }
                }
                Text(infoText).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        actionButton(stored == nil ? tr("upload") : tr("replace"), icon: "square.and.arrow.up", id: "\(label)_upload", action: onPick)
                        actionButton(tr("kyc_take_photo"), icon: "camera", id: "\(label)_camera", action: onCamera)
                        if stored != nil {
                            Button(tr("remove"), action: onRemove)
                                .font(AppFont.labelLarge)
                                .accessibilityIdentifier("\(label)_remove")
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var thumbContent: some View {
        if let image = thumbnail {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Image(systemName: stored != nil ? "doc.text" : "camera")
                .font(.system(size: 22))
                .foregroundColor(Theme.onSurfaceVariant)
        }
    }

    private func actionButton(_ text: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13))
                Text(text).font(AppFont.labelLarge)
            }
            .foregroundColor(Theme.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.primary.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

// MARK: - Date field (Android DateField): read-only field that opens a date picker, value is yyyy-MM-dd

private struct ChequeDateField: View {
    var label: String
    @Binding var value: String
    var earliest: Date
    var latest: Date

    @State private var open = false
    @State private var picked = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
            Button {
                picked = TimeKit.parseDay(value) ?? latest
                open = true
            } label: {
                HStack {
                    Text(value.isEmpty ? " " : value).font(AppFont.bodyLarge).foregroundColor(Theme.onSurface)
                    Spacer(minLength: 0)
                    Image(systemName: "calendar").foregroundColor(Theme.onSurfaceVariant)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceLow))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.outline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chq_date")
        }
        .sheet(isPresented: $open) {
            VStack(spacing: 12) {
                DatePicker("", selection: $picked, in: earliest...latest, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                HStack {
                    Spacer(minLength: 0)
                    Button(tr("cancel")) { open = false }
                        .font(AppFont.labelLarge)
                    Button(tr("ok")) {
                        value = TimeKit.day(picked)
                        open = false
                    }
                    .font(AppFont.labelLarge)
                    .padding(.leading, 16)
                    .accessibilityIdentifier("chq_date_ok")
                }
            }
            .padding(20)
            .background(Theme.surface.ignoresSafeArea())
            .presentationDetents([.medium, .large])
        }
    }
}

// MARK: - Camera

private struct ChequeCameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: ChequeCameraPicker

        init(parent: ChequeCameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            parent.onImage(image)
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onImage(nil)
            parent.dismiss()
        }
    }
}
