import SwiftUI
import UIKit

// Port of Android ui/UpiScreen.kt: on-device UPI (activate, pay, request, history, PIN reset).
// Only available to locally created accounts, like Android.

func copyToClipboard(_ text: String) {
    UIPasteboard.general.string = text
}

/// Present the system share sheet for plain text (Android `shareText`).
func shareText(_ text: String) {
    let scenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard let window = scenes.first?.windows.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first,
          let root = window.rootViewController else { return }
    var top: UIViewController = root
    while let presented = top.presentedViewController { top = presented }
    let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
    controller.popoverPresentationController?.sourceView = top.view
    top.present(controller, animated: true, completion: nil)
}

private func upiDigits(_ s: String, max: Int) -> String {
    let filtered = s.filter { $0 >= "0" && $0 <= "9" }
    return String(filtered.prefix(max))
}

private func upiDecimal(_ s: String) -> String {
    s.filter { ($0 >= "0" && $0 <= "9") || $0 == "." }
}

private func upiMinor(_ amount: String) -> Int64 {
    Int64(((Double(amount) ?? 0.0) * 100.0).rounded())
}

struct UpiScreen: View {
    var body: some View {
        if !Services.shared.localAccounts.hasActiveUser() {
            EmptyState(systemName: "qrcode", title: tr("upi_local_only"), message: tr("upi_local_only_hint"))
        } else {
            Loadable(
                key: "upi-accounts",
                load: { () async -> Result<[Account], AppError> in
                    return await apiCall { () async throws -> [Account] in
                        try await ApiClient.shared.accounts(page: 1, pageSize: 100).items
                    }
                }
            ) { (initial: [Account]) in
                if initial.isEmpty {
                    EmptyState(systemName: "qrcode", title: tr("chq_no_accounts"), message: "")
                } else {
                    UpiContent(initialAccounts: initial)
                }
            }
        }
    }
}

private struct UpiContent: View {
    private let store: ServiceStore = Services.shared.serviceStore

    @State private var accounts: [Account]
    @State private var profile: UpiProfile?
    @State private var txns: [UpiTxn]
    @State private var tab = 0
    @State private var error: String?
    @State private var notice: String?
    @State private var resetOpen = false

    init(initialAccounts: [Account]) {
        _accounts = State(initialValue: initialAccounts)
        _profile = State(initialValue: Services.shared.serviceStore.upiProfile())
        _txns = State(initialValue: Services.shared.serviceStore.upiTxns())
    }

    private func refresh() {
        profile = store.upiProfile()
        txns = store.upiTxns()
        Task { @MainActor in
            let result = await apiCall { () async throws -> [Account] in
                try await ApiClient.shared.accounts(page: 1, pageSize: 100).items
            }
            if case .success(let list) = result { accounts = list }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScreenHeader(title: tr("upi_title"), subtitle: tr("upi_subtitle"))
                ErrorBanner(message: error)
                SuccessBanner(message: notice)

                if let current = profile {
                    activeSection(current)
                } else {
                    UpiSetup(accounts: accounts, onDone: { error = nil; refresh() }, onError: { error = $0 })
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
        .sheet(isPresented: $resetOpen) {
            UpiResetPinSheet(
                onDismiss: { resetOpen = false },
                onSubmit: { (password: String, pin: String, confirm: String) -> String? in
                    do {
                        try store.resetPin(accountPassword: password, pin: pin, confirm: confirm)
                        resetOpen = false
                        notice = tr("upi_pin_updated")
                        refresh()
                        return nil
                    } catch {
                        return errorMessage(error)
                    }
                }
            )
        }
    }

    @ViewBuilder
    private func activeSection(_ current: UpiProfile) -> some View {
        let account: Account? = accounts.first(where: { $0.id == current.accountId })
        let balanceText: String = account.map { formatMinor($0.balanceMinor, $0.currency) } ?? ""
        let sentText: String = tr("upi_sent_today", formatMinor(store.sentToday(), account?.currency ?? ""))
        SectionCard(title: tr("upi_your_id"), icon: "qrcode") {
            Text(current.upiId).font(AppFont.headlineSmall).foregroundColor(Theme.onSurface)
                .accessibilityIdentifier("upi_id")
            Text((account?.name ?? "") + " · " + balanceText)
                .font(AppFont.bodyMedium).foregroundColor(Theme.onSurfaceVariant)
            Text(sentText).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            HStack(spacing: 8) {
                SecondaryButton(text: tr("upi_copy_id"), icon: "doc.on.doc") {
                    copyToClipboard(current.upiId)
                    notice = tr("upi_copied")
                }
                SecondaryButton(text: tr("upi_reset_pin")) { resetOpen = true }
            }
        }
        SegmentedTabs(
            options: [tr("upi_tab_pay"), tr("upi_tab_request"), tr("upi_tab_history")],
            selected: Binding(get: { tab }, set: { tab = $0; error = nil; notice = nil })
        )
        if tab == 0 {
            UpiPay(store: store, account: account, txns: txns, onDone: { (msg: String) in
                notice = msg
                error = nil
                refresh()
            })
        } else if tab == 1 {
            UpiRequest(store: store, profile: current, account: account, onError: { error = $0 }, onDone: { refresh() })
        } else {
            UpiHistory(txns: txns, onPaid: { (id: String) in
                do {
                    try store.markRequestPaid(id: id)
                } catch {
                    self.error = errorMessage(error)
                }
                refresh()
            })
        }
    }
}

// MARK: - Setup

private struct UpiSetup: View {
    var accounts: [Account]
    var onDone: () -> Void
    var onError: (String) -> Void

    @State private var idPart: String
    @State private var accountId: String
    @State private var pin = ""
    @State private var confirm = ""

    init(accounts: [Account], onDone: @escaping () -> Void, onError: @escaping (String) -> Void) {
        self.accounts = accounts
        self.onDone = onDone
        self.onError = onError
        let username: String = Services.shared.localAccounts.activeUser()?.username ?? ""
        let allowed: String = username.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-" }
        _idPart = State(initialValue: allowed)
        _accountId = State(initialValue: accounts.first?.id ?? "")
    }

    private func label(_ a: Account) -> String { a.name + " · " + maskIban(a.iban) }

    var body: some View {
        SectionCard(title: tr("upi_setup_title"), icon: "qrcode") {
            Text(tr("upi_setup_desc")).font(AppFont.bodyMedium).foregroundColor(Theme.onSurfaceVariant)
            AppTextField(label: tr("upi_id_label"), text: $idPart, locator: "upi_setup_id",
                         capitalization: .never, helper: "@" + ServiceStore.handle)
                .onChange(of: idPart) { v in
                    let t = v.trimmed
                    if t != v { idPart = t }
                }
            Selector(
                label: tr("upi_linked_account"),
                selectedLabel: accounts.first(where: { $0.id == accountId }).map { label($0) } ?? "",
                options: accounts.map { ($0.id, label($0)) },
                locator: "upi_setup_account",
                onSelected: { accountId = $0 }
            )
            AppTextField(label: tr("upi_pin"), text: $pin, locator: "upi_setup_pin", secure: true, keyboard: .numberPad)
                .onChange(of: pin) { v in
                    let f = upiDigits(v, max: 6)
                    if f != v { pin = f }
                }
            AppTextField(label: tr("upi_pin_confirm"), text: $confirm, locator: "upi_setup_pin_confirm", secure: true, keyboard: .numberPad)
                .onChange(of: confirm) { v in
                    let f = upiDigits(v, max: 6)
                    if f != v { confirm = f }
                }
            PrimaryButton(text: tr("upi_activate")) {
                do {
                    _ = try Services.shared.serviceStore.activateUpi(localPart: idPart, accountId: accountId, pin: pin, confirm: confirm)
                    addInbox("account", tr("upi_title"), tr("upi_activated_body"))
                    onDone()
                } catch {
                    onError(errorMessage(error))
                }
            }
            .accessibilityIdentifier("upi_activate")
        }
    }
}

// MARK: - Pay

private struct UpiPay: View {
    var store: ServiceStore
    var account: Account?
    var txns: [UpiTxn]
    var onDone: (String) -> Void

    @State private var payee = ""
    @State private var amount = ""
    @State private var note = ""
    @State private var localError: String?
    @State private var pinOpen = false
    @State private var receipt: UpiTxn?

    private var minor: Int64 { upiMinor(amount) }

    private var frequent: [String] {
        var result: [String] = []
        for t in txns where t.type == "sent" {
            if !result.contains(t.peer) { result.append(t.peer) }
            if result.count == 4 { break }
        }
        return result
    }

    var body: some View {
        if let r = receipt {
            receiptCard(r)
        } else {
            form
        }
    }

    private func receiptCard(_ r: UpiTxn) -> some View {
        let ref: String = r.id.hasPrefix("upi_") ? String(r.id.dropFirst(4)).uppercased() : r.id.uppercased()
        return SectionCard(title: tr("upi_paid_title"), icon: "paperplane.fill") {
            Text(formatMinor(r.amountMinor, r.currency)).font(AppFont.headlineMedium).foregroundColor(Theme.onSurface)
            Text(tr("upi_paid_to", r.peer)).font(AppFont.bodyLarge).foregroundColor(Theme.onSurface)
            Text(tr("upi_ref", ref)).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            PrimaryButton(text: tr("upi_pay_again")) {
                receipt = nil
                payee = ""
                amount = ""
                note = ""
            }
            .accessibilityIdentifier("upi_pay_again")
        }
    }

    private var form: some View {
        let amountLabel: String = tr("chq_amount") + (account.map { " (" + $0.currency + ")" } ?? "")
        return VStack(alignment: .leading, spacing: 12) {
            if !frequent.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(frequent, id: \.self) { peer in
                            Button {
                                payee = peer
                            } label: {
                                Text(peer).font(AppFont.labelLarge).foregroundColor(Theme.onSurface)
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .overlay(Capsule().stroke(Theme.outline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            AppTextField(label: tr("upi_payee"), text: $payee, locator: "upi_payee",
                         capitalization: .never, helper: tr("upi_payee_hint"))
                .onChange(of: payee) { v in
                    let t = v.trimmed
                    if t != v { payee = t }
                }
            AppTextField(label: amountLabel, text: $amount, locator: "upi_amount", keyboard: .decimalPad)
                .onChange(of: amount) { v in
                    let f = upiDecimal(v)
                    if f != v { amount = f }
                }
            AppTextField(label: tr("upi_note"), text: $note, locator: "upi_note")
                .onChange(of: note) { v in
                    if v.count > 50 { note = String(v.prefix(50)) }
                }
            ErrorBanner(message: localError)
            PrimaryButton(text: tr("upi_pay_btn"), icon: "paperplane.fill") {
                localError = nil
                if payee.isBlank {
                    localError = tr("upi_payee_invalid")
                } else if minor <= 0 {
                    localError = tr("err_400")
                } else {
                    pinOpen = true
                }
            }
            .accessibilityIdentifier("upi_pay_btn")
        }
        .sheet(isPresented: $pinOpen) {
            UpiPinSheet(
                title: tr("upi_enter_pin"),
                message: tr("upi_confirm_pay", formatMinor(minor, account?.currency ?? ""), payee),
                onDismiss: { pinOpen = false },
                onSubmit: { (pin: String) -> String? in
                    do {
                        try store.verifyPin(pin)
                        let record: UpiTxn = try store.pay(peer: payee, amountMinor: minor, note: note)
                        pinOpen = false
                        receipt = record
                        addInbox("payment", tr("upi_paid_title"),
                                 tr("upi_paid_body", formatMinor(record.amountMinor, record.currency), record.peer))
                        onDone(tr("upi_paid_title"))
                        return nil
                    } catch let e as PinException {
                        return e.message // keep the prompt open and show the PIN problem
                    } catch {
                        // The payment itself failed (limits, funds, payee): close the prompt and show why.
                        pinOpen = false
                        localError = errorMessage(error)
                        return nil
                    }
                }
            )
        }
    }
}

// MARK: - Request

private struct UpiRequest: View {
    var store: ServiceStore
    var profile: UpiProfile
    var account: Account?
    var onError: (String) -> Void
    var onDone: () -> Void

    @State private var payer = ""
    @State private var amount = ""
    @State private var note = ""
    @State private var link: String?

    var body: some View {
        let amountLabel: String = tr("chq_amount") + (account.map { " (" + $0.currency + ")" } ?? "")
        VStack(alignment: .leading, spacing: 12) {
            AppTextField(label: tr("upi_payer"), text: $payer, locator: "upi_payer",
                         capitalization: .never, helper: tr("upi_payee_hint"))
                .onChange(of: payer) { v in
                    let t = v.trimmed
                    if t != v { payer = t }
                }
            AppTextField(label: amountLabel, text: $amount, locator: "upi_request_amount", keyboard: .decimalPad)
                .onChange(of: amount) { v in
                    let f = upiDecimal(v)
                    if f != v { amount = f }
                }
            AppTextField(label: tr("upi_note"), text: $note, locator: "upi_request_note")
                .onChange(of: note) { v in
                    if v.count > 50 { note = String(v.prefix(50)) }
                }
            PrimaryButton(text: tr("upi_request_btn")) { submit() }
                .accessibilityIdentifier("upi_request_btn")
            if let l = link {
                SectionCard(title: tr("upi_link_title"), icon: "square.and.arrow.up") {
                    Text(l).font(AppFont.bodySmall).foregroundColor(Theme.onSurface)
                    HStack(spacing: 8) {
                        SecondaryButton(text: tr("upi_copy_link"), icon: "doc.on.doc") { copyToClipboard(l) }
                        SecondaryButton(text: tr("upi_share_link"), icon: "square.and.arrow.up") { shareText(l) }
                    }
                }
            }
        }
    }

    private func submit() {
        do {
            let owner: String = Services.shared.localAccounts.activeUser()?.displayName ?? ""
            let req: UpiTxn = try store.createRequest(payer: payer, amountMinor: upiMinor(amount), note: note)
            link = store.paymentLink(profile: profile, name: owner, amountMinor: req.amountMinor, currency: req.currency, note: note)
            payer = ""
            amount = ""
            note = ""
            onDone()
        } catch {
            onError(errorMessage(error))
        }
    }
}

// MARK: - History

private struct UpiHistory: View {
    var txns: [UpiTxn]
    var onPaid: (String) -> Void

    private func statusText(_ status: String) -> String {
        switch status {
        case "success": return tr("upi_st_success")
        case "paid": return tr("upi_st_paid")
        default: return tr("upi_st_pending")
        }
    }

    private func whenText(_ t: UpiTxn) -> String {
        let stamp: String = String(t.at.prefix(16)).replacingOccurrences(of: "T", with: " ")
        return stamp + (t.note.isBlank ? "" : " · " + t.note)
    }

    var body: some View {
        if txns.isEmpty {
            EmptyState(systemName: "qrcode", title: tr("upi_history_empty"), message: tr("upi_history_hint"))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(txns) { t in
                    row(t)
                }
            }
        }
    }

    private func row(_ t: UpiTxn) -> some View {
        let sent: Bool = t.type == "sent"
        let title: String = sent ? tr("upi_paid_to", t.peer) : tr("upi_requested_from", t.peer)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                    Text(whenText(t)).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text((sent ? "−" : "") + formatMinor(t.amountMinor, t.currency))
                        .font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                    Text(statusText(t.status))
                        .font(AppFont.labelMedium)
                        .foregroundColor(t.status == "pending" ? Brand.amber : Brand.mint)
                }
            }
            if t.type == "request" && t.status == "pending" {
                Button(tr("upi_mark_paid")) { onPaid(t.id) }
                    .font(AppFont.labelLarge)
                    .accessibilityIdentifier("upi_mark_paid_\(t.id)")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))
    }
}

// MARK: - PIN dialogs

/// Asks for the 6-digit UPI PIN. `onSubmit` returns an error message to keep the prompt open, or nil when handled.
private struct UpiPinSheet: View {
    var title: String
    var message: String
    var onDismiss: () -> Void
    var onSubmit: (String) -> String?

    @State private var pin = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(AppFont.titleLarge).foregroundColor(Theme.onSurface)
            Text(message).font(AppFont.bodyMedium).foregroundColor(Theme.onSurface)
            AppTextField(label: tr("upi_pin"), text: $pin, locator: "upi_pin", secure: true, keyboard: .numberPad)
                .onChange(of: pin) { v in
                    let f = upiDigits(v, max: 6)
                    if f != v { pin = f }
                }
            if let e = error {
                Text(e).font(AppFont.bodySmall).foregroundColor(Theme.error)
                    .accessibilityIdentifier("upi_pin_error")
            }
            Spacer(minLength: 0)
            HStack {
                Spacer(minLength: 0)
                Button(tr("cancel"), action: onDismiss).font(AppFont.labelLarge)
                    .accessibilityIdentifier("upi_pin_cancel")
                Button(tr("ok")) {
                    let entered = pin
                    pin = ""
                    error = onSubmit(entered)
                }
                .font(AppFont.labelLarge)
                .padding(.leading, 16)
                .disabled(pin.count != 6)
                .accessibilityIdentifier("upi_pin_ok")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface.ignoresSafeArea())
        .presentationDetents([.medium])
    }
}

private struct UpiResetPinSheet: View {
    var onDismiss: () -> Void
    var onSubmit: (String, String, String) -> String?

    @State private var password = ""
    @State private var pin = ""
    @State private var confirm = ""
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("upi_reset_pin")).font(AppFont.titleLarge).foregroundColor(Theme.onSurface)
                Text(tr("upi_reset_desc")).font(AppFont.bodyMedium).foregroundColor(Theme.onSurface)
                AppTextField(label: tr("password"), text: $password, locator: "upi_reset_password", secure: true)
                AppTextField(label: tr("upi_pin"), text: $pin, locator: "upi_reset_pin", secure: true, keyboard: .numberPad)
                    .onChange(of: pin) { v in
                        let f = upiDigits(v, max: 6)
                        if f != v { pin = f }
                    }
                AppTextField(label: tr("upi_pin_confirm"), text: $confirm, locator: "upi_reset_pin_confirm", secure: true, keyboard: .numberPad)
                    .onChange(of: confirm) { v in
                        let f = upiDigits(v, max: 6)
                        if f != v { confirm = f }
                    }
                if let e = error {
                    Text(e).font(AppFont.bodySmall).foregroundColor(Theme.error)
                        .accessibilityIdentifier("upi_reset_error")
                }
                HStack {
                    Spacer(minLength: 0)
                    Button(tr("cancel"), action: onDismiss).font(AppFont.labelLarge)
                    Button(tr("ok")) { error = onSubmit(password, pin, confirm) }
                        .font(AppFont.labelLarge)
                        .padding(.leading, 16)
                        .accessibilityIdentifier("upi_reset_ok")
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.surface.ignoresSafeArea())
        .presentationDetents([.large])
    }
}
