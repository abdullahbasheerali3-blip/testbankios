import SwiftUI

private func todayString() -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: Date())
}

private enum PayStage {
    case form
    case review
    case done
}

private struct PaymentReceipt {
    var payment: Payment
    var beneficiaryName: String
    var fromName: String
    var madeAt: String
}

private func receiptTimestamp() -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.string(from: Date())
}

struct PaymentScreen: View {
    @State private var accounts: [Account] = []
    @State private var beneficiaries: [Beneficiary] = []
    @State private var fromAccountId = ""
    @State private var beneficiaryId = ""
    @State private var amount = ""
    @State private var reference = ""
    @State private var executeOn = todayString()
    @State private var loadError: String?
    @State private var error: String?
    @State private var submitting = false
    @State private var stage: PayStage = .form
    @State private var receipt: PaymentReceipt?
    @State private var status = ""

    private var accountOptions: [(String, String)] {
        accounts.map { ($0.id, "\($0.name) · \(formatMinor($0.balanceMinor, $0.currency))") }
    }

    private var beneficiaryOptions: [(String, String)] {
        beneficiaries.map { ($0.id, "\($0.name) · \(maskIban($0.iban))") }
    }

    private var fromAccount: Account? {
        accounts.first(where: { $0.id == fromAccountId })
    }

    private var selectedBeneficiary: Beneficiary? {
        beneficiaries.first(where: { $0.id == beneficiaryId })
    }

    private var currentCurrency: String {
        fromAccount?.currency ?? "EUR"
    }

    private var amountMinor: Int64 {
        Int64(((Double(amount) ?? 0.0) * 100.0).rounded(.towardZero))
    }

    var body: some View {
        PageScroll {
            switch stage {
            case .form:
                formStage
            case .review:
                reviewStage
            case .done:
                doneStage
            }

            Text(tr("payments_footer"))
                .font(AppFont.bodySmall)
                .foregroundColor(Theme.onSurfaceVariant)
                .padding(.top, 8)
        }
        .task { await load() }
    }

    // MARK: Stage 1 - form

    @ViewBuilder
    private var formStage: some View {
        SectionCard(title: tr("pay_who_from"), icon: "arrow.left.arrow.right") {
            Selector(
                label: tr("from_account"),
                selectedLabel: accountOptions.first(where: { $0.0 == fromAccountId })?.1 ?? tr("select_account"),
                options: accountOptions,
                locator: "payment_from_account",
                onSelected: { fromAccountId = $0 }
            )
            Selector(
                label: tr("beneficiary"),
                selectedLabel: beneficiaryOptions.first(where: { $0.0 == beneficiaryId })?.1 ?? tr("select_beneficiary"),
                options: beneficiaryOptions,
                locator: "payment_beneficiary",
                onSelected: { beneficiaryId = $0 }
            )
        }

        SectionCard(title: tr("pay_how_much"), icon: "banknote") {
            amountField
            AppTextField(label: tr("reference_optional"), text: $reference, locator: Chaos.locator("payment_reference"))
            AppTextField(label: tr("execution_date"), text: $executeOn, locator: Chaos.locator("payment_execute_on"),
                         keyboard: .numbersAndPunctuation, capitalization: .never)
        }

        ErrorBanner(message: loadError, title: tr("load_accounts_error"))
        ErrorBanner(message: error, title: tr("payment_not_sent"))

        PrimaryButton(text: tr("review_payment"), icon: "checkmark.seal.fill") {
            goToReview()
        }
        .accessibilityIdentifier(Chaos.locator("payment_submit"))
    }

    private var amountField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("amount")).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
            HStack(spacing: 8) {
                Text(currentCurrency).font(AppFont.titleLarge).foregroundColor(Theme.onSurfaceVariant)
                TextField("0.00", text: $amount)
                    .font(AppFont.headlineSmall)
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier(Chaos.locator("payment_amount"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceLow))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.outline, lineWidth: 1))
        }
    }

    private func goToReview() {
        error = nil
        if fromAccountId.isEmpty || beneficiaryId.isEmpty || amountMinor <= 0 {
            error = tr("pay_validation")
        } else {
            stage = .review
        }
    }

    // MARK: Stage 2 - review

    @ViewBuilder
    private var reviewStage: some View {
        Text(tr("review_title")).font(AppFont.headlineSmall).foregroundColor(Theme.onSurface)
        Text(tr("review_subtitle")).font(AppFont.bodyMedium).foregroundColor(Theme.onSurfaceVariant)

        VStack(alignment: .leading, spacing: 12) {
            Text(tr("you_are_sending")).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
            Text(formatMinor(amountMinor, currentCurrency)).font(AppFont.headlineLarge).foregroundColor(Theme.onSurface)
            Divider()
            DetailLine(label: tr("review_to"), value: selectedBeneficiary?.name ?? "")
            DetailLine(label: tr("ben_iban"), value: selectedBeneficiary?.iban ?? "")
            DetailLine(label: tr("from_account"), value: fromAccount?.name ?? "")
            DetailLine(label: tr("review_date"), value: executeOn)
            DetailLine(label: tr("reference"), value: reference.trimmingCharacters(in: .whitespaces).isEmpty ? "—" : reference)
            DetailLine(label: tr("review_fee"), value: formatMinor(0, currentCurrency))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))

        ErrorBanner(message: error, title: tr("payment_not_sent"))

        PrimaryButton(text: submitting ? tr("submitting") : tr("confirm_and_send"),
                      icon: "paperplane.fill",
                      loading: submitting,
                      enabled: !submitting) {
            send()
        }
        .accessibilityIdentifier(Chaos.locator("payment_confirm"))

        SecondaryButton(text: tr("edit_details"), icon: "pencil", enabled: !submitting) {
            stage = .form
        }
    }

    // MARK: Stage 3 - done

    @ViewBuilder
    private var doneStage: some View {
        if let r = receipt {
            doneContent(r)
        }
    }

    @ViewBuilder
    private func doneContent(_ r: PaymentReceipt) -> some View {
        let finalStatus: String = status.isEmpty ? r.payment.status : status
        let failed: Bool = finalStatus.lowercased() == "failed"
        VStack(spacing: 8) {
            Image(systemName: failed ? "exclamationmark.circle" : "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundColor(failed ? Theme.error : Theme.tertiary)
            Text(tr("payment_submitted")).font(AppFont.titleLarge).foregroundColor(Theme.onSurface)
            Text(formatMinor(r.payment.amountMinor, r.payment.currency)).font(AppFont.headlineMedium).foregroundColor(Theme.onSurface)
            StatusPill(status: finalStatus)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(failed ? Theme.errorContainer : Theme.tertiaryContainer))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("payment_result")

        VStack(alignment: .leading, spacing: 10) {
            Text(tr("receipt_title")).font(AppFont.titleMedium).foregroundColor(Theme.onSurface)
            Divider()
            DetailLine(label: tr("review_to"), value: r.beneficiaryName)
            DetailLine(label: tr("from_account"), value: r.fromName)
            DetailLine(label: tr("review_date"), value: r.payment.executeOn)
            if !r.payment.reference.trimmingCharacters(in: .whitespaces).isEmpty {
                DetailLine(label: tr("reference"), value: r.payment.reference)
            }
            DetailLine(label: tr("receipt_made_at"), value: r.madeAt)
            DetailLine(label: tr("receipt_payment_id"), value: r.payment.id)
            DetailLine(label: tr("status"), value: statusLabel(finalStatus))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.outlineVariant, lineWidth: 1))

        PrimaryButton(text: tr("receipt_share"), icon: "square.and.arrow.up") {
            let ref: String = r.payment.reference.trimmingCharacters(in: .whitespaces).isEmpty ? "—" : r.payment.reference
            let text: String = tr("receipt_share_text",
                                  formatMinor(r.payment.amountMinor, r.payment.currency),
                                  r.beneficiaryName,
                                  r.fromName,
                                  r.payment.executeOn,
                                  ref,
                                  r.payment.id,
                                  statusLabel(finalStatus))
            shareText(text)
        }
        .accessibilityIdentifier(Chaos.locator("payment_share"))

        SecondaryButton(text: tr("new_payment")) {
            resetForm()
        }
        .accessibilityIdentifier(Chaos.locator("payment_new"))
    }

    private func resetForm() {
        amount = ""
        reference = ""
        executeOn = todayString()
        error = nil
        receipt = nil
        status = ""
        stage = .form
    }

    // MARK: Data

    @MainActor
    private func load() async {
        switch await apiCall({ try await ApiClient.shared.accounts(page: 1, pageSize: 100) }) {
        case .success(let page):
            accounts = page.items
            fromAccountId = page.items.first?.id ?? ""
        case .failure(let e):
            loadError = e.message
        }
        switch await apiCall({ try await ApiClient.shared.beneficiaries(pageSize: 100) }) {
        case .success(let page):
            let active = page.items.filter { $0.status.lowercased() == "active" }
            beneficiaries = active
            beneficiaryId = active.first?.id ?? ""
        case .failure(let e):
            loadError = e.message
        }
    }

    @MainActor
    private func send() {
        error = nil
        let beneficiaryName: String = selectedBeneficiary?.name ?? tr("your_beneficiary")
        let fromName: String = fromAccount?.name ?? ""
        let request = PaymentRequest(
            fromAccountId: fromAccountId,
            beneficiaryId: beneficiaryId,
            amountMinor: amountMinor,
            currency: currentCurrency,
            reference: reference,
            executeOn: executeOn,
            idempotencyKey: "idem-\(Int(Date().timeIntervalSince1970 * 1000))"
        )
        Task { @MainActor in
            await requestApproval {
                submitting = true
                Task { @MainActor in
                    let result = await apiCall { try await ApiClient.shared.createPayment(request) }
                    switch result {
                    case .success(let payment):
                        LocalNotifier.schedule(
                            title: tr("payment_submitted"),
                            message: tr("notif_payment_body", formatMinor(payment.amountMinor, payment.currency), beneficiaryName),
                            type: "payment"
                        )
                        receipt = PaymentReceipt(payment: payment, beneficiaryName: beneficiaryName, fromName: fromName, madeAt: receiptTimestamp())
                        status = payment.status
                        stage = .done
                        var current = payment.status
                        for _ in 0..<5 {
                            try? await Task.sleep(nanoseconds: 800_000_000)
                            if case .success(let s) = await apiCall({ try await ApiClient.shared.paymentStatus(id: payment.id) }) {
                                current = s.status
                            }
                            let lower = current.lowercased()
                            if lower == "completed" || lower == "failed" { break }
                        }
                        status = current
                    case .failure(let e):
                        error = e.message
                    }
                    submitting = false
                }
            }
        }
    }
}
