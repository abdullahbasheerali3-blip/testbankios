import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// Port of Android ui/RegisterScreen.kt: multi-step digital account opening.
// All data and attachments are stored only on this device (Services.shared.localAccounts).

/// Everything the user types or attaches while opening an account.
final class OnboardingState: ObservableObject {
    @Published var step: Int = Onboarding.stepAccount

    @Published var username = ""
    @Published var email = ""
    @Published var phone = ""
    @Published var password = ""
    @Published var confirm = ""

    @Published var title = ""
    @Published var firstName = ""
    @Published var lastName = ""
    @Published var dateOfBirth = ""
    @Published var nationality = ""
    @Published var taxCountry = ""
    @Published var taxId = ""
    @Published var pep = false

    @Published var street = ""
    @Published var city = ""
    @Published var postcode = ""
    @Published var country = ""

    @Published var employment = ""
    @Published var employer = ""
    @Published var occupation = ""
    @Published var incomeBand = ""
    @Published var source = ""
    @Published var purpose = ""

    @Published var savings = false
    @Published var currency = "EUR"
    @Published var virtualCard = true

    @Published var idType = "passport"
    @Published var idNumber = ""
    @Published var idCountry = ""
    @Published var idExpiry = ""

    @Published var files: [String: StoredFile] = [:]

    @Published var strokes: [[CGPoint]] = []
    @Published var padSize: CGSize = .zero
    @Published var terms = false
    @Published var privacy = false
    @Published var declared = false
    @Published var marketing = false

    /// (ISO code, localised name) pairs, computed once per wizard.
    let countries: [(String, String)] = Onboarding.countries().map { ($0.code, $0.name) }

    /// Attachments in the order they are shown, signature excluded.
    static let documentOrder: [String] = [DocKind.idFront, DocKind.idBack, DocKind.selfie, DocKind.proofOfAddress, DocKind.incomeProof]

    func profile() -> LocalProfile {
        var p = LocalProfile()
        p.title = title
        p.firstName = firstName
        p.lastName = lastName
        p.dateOfBirth = dateOfBirth
        p.nationality = nationality
        p.phone = phone
        p.taxCountry = taxCountry
        p.taxId = taxId
        p.politicallyExposed = pep
        p.street = street
        p.city = city
        p.postcode = postcode
        p.country = country
        p.employmentStatus = employment
        p.employer = employer
        p.occupation = occupation
        p.incomeBand = incomeBand
        p.sourceOfFunds = source
        p.accountPurpose = purpose
        p.openSavings = savings
        p.currency = currency
        p.virtualCard = virtualCard
        p.idType = idType
        p.idNumber = idNumber
        p.idIssuingCountry = idCountry
        p.idExpiry = idExpiry
        p.files = Array(files.values)
        p.acceptedTerms = terms
        p.acceptedPrivacy = privacy
        p.declaredTrue = declared
        p.marketingOptIn = marketing
        return p
    }

    func countryName(_ code: String) -> String {
        countries.first(where: { $0.0 == code })?.1 ?? ""
    }
}

struct RegisterScreen: View {
    var onBack: () -> Void
    var onRegistered: (User) -> Void

    @StateObject private var s = OnboardingState()
    @State private var errorText: String?
    @State private var loading = false
    @State private var pendingKind: String?
    @State private var showSourceDialog = false
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?

    private var store: LocalAccountStore { Services.shared.localAccounts }
    private var isReview: Bool { s.step == Onboarding.stepReview }

    // MARK: Body

    var body: some View {
        let titles = stepTitles(s.step)
        AuthScaffold(title: titles.0, subtitle: titles.1) {
            ProgressView(value: Double(s.step + 1) / Double(Onboarding.stepCount))
                .tint(Theme.primary)
                .accessibilityIdentifier("register_progress")
            Text(tr("ob_step_progress", s.step + 1, Onboarding.stepCount))
                .font(AppFont.labelMedium)
                .foregroundColor(Theme.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)

            stepContent

            ErrorBanner(message: errorText)

            PrimaryButton(
                text: isReview ? (loading ? tr("creating_account") : tr("ob_submit")) : tr("ob_continue"),
                icon: isReview ? "person.badge.plus" : "arrow.right",
                loading: loading,
                enabled: !loading
            ) {
                if isReview { submit() } else { next() }
            }
            .testTag(Chaos.locator(isReview ? "register_submit" : "register_next"))

            Button {
                goBack()
            } label: {
                Label(s.step > 0 ? tr("back") : tr("back_to_sign_in"), systemImage: "arrow.backward")
                    .font(AppFont.labelLarge)
            }
            .disabled(loading)
            .accessibilityIdentifier(Chaos.locator("register_back"))
        }
        .onAppear { store.clearStaged() }
        .onDisappear { store.clearStaged() }
        .confirmationDialog(tr("upload"), isPresented: $showSourceDialog, titleVisibility: .hidden) {
            Button("Photo library") { showPhotoPicker = true }
            Button("Files") { showFileImporter = true }
            Button(tr("cancel"), role: .cancel) { pendingKind = nil }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { item in
            guard let item = item else { return }
            handlePhoto(item)
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: importerTypes, allowsMultipleSelection: false) { result in
            handleFile(result)
        }
        .fullScreenCover(isPresented: $showCamera) {
            OnboardingCameraPicker { image in
                showCamera = false
                handleCamera(image)
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch s.step {
        case Onboarding.stepAccount:
            AccountStep(s: s)
        case Onboarding.stepPersonal:
            PersonalStep(s: s)
        case Onboarding.stepAddress:
            AddressStep(s: s)
        case Onboarding.stepEmployment:
            EmploymentStep(s: s)
        case Onboarding.stepSetup:
            SetupStep(s: s)
        case Onboarding.stepIdentity:
            IdentityStep(s: s, store: store, onPick: pick, onCamera: camera, onRemove: remove)
        case Onboarding.stepSignature:
            SignatureStep(s: s)
        default:
            ReviewStep(s: s, store: store)
        }
    }

    private func stepTitles(_ step: Int) -> (String, String) {
        switch step {
        case Onboarding.stepAccount: return (tr("register_title"), tr("ob_sub_account"))
        case Onboarding.stepPersonal: return (tr("ob_title_personal"), tr("ob_sub_personal"))
        case Onboarding.stepAddress: return (tr("ob_title_address"), tr("ob_sub_address"))
        case Onboarding.stepEmployment: return (tr("ob_title_employment"), tr("ob_sub_employment"))
        case Onboarding.stepSetup: return (tr("ob_title_setup"), tr("ob_sub_setup"))
        case Onboarding.stepIdentity: return (tr("ob_title_identity"), tr("ob_sub_identity"))
        case Onboarding.stepSignature: return (tr("ob_title_signature"), tr("ob_sub_signature"))
        default: return (tr("ob_title_review"), tr("ob_sub_review"))
        }
    }

    private func goBack() {
        errorText = nil
        if s.step > 0 { s.step -= 1 } else { onBack() }
    }

    // MARK: Attachments

    private func allowsPdf(_ kind: String?) -> Bool {
        kind == DocKind.proofOfAddress || kind == DocKind.incomeProof
    }

    private var importerTypes: [UTType] {
        allowsPdf(pendingKind) ? [UTType.image, UTType.pdf] : [UTType.image]
    }

    private func pick(_ kind: String) {
        pendingKind = kind
        showSourceDialog = true
    }

    private func camera(_ kind: String) {
        if OnboardingCameraPicker.isAvailable {
            errorText = nil
            pendingKind = kind
            showCamera = true
        } else {
            errorText = tr("kyc_camera_unavailable")
        }
    }

    private func remove(_ kind: String) {
        s.files[kind] = nil
        store.unstage(kind: kind)
    }

    private func stage(kind: String, data: Data, filename: String, mime: String) {
        errorText = nil
        do {
            let stored = try store.stageFile(kind: kind, data: data, filename: filename, mime: mime, allowPdf: allowsPdf(kind))
            s.files[kind] = stored
        } catch {
            errorText = errorMessage(error)
        }
    }

    private func handlePhoto(_ item: PhotosPickerItem) {
        let kind = pendingKind
        pendingKind = nil
        photoItem = nil
        guard let kind = kind else { return }
        errorText = nil
        Task { @MainActor in
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    errorText = tr("kyc_file_read_error")
                    return
                }
                stage(kind: kind, data: data, filename: "photo-\(kind).jpg", mime: "image/jpeg")
            } catch {
                errorText = tr("kyc_file_read_error")
            }
        }
    }

    private func handleCamera(_ image: UIImage?) {
        let kind = pendingKind
        pendingKind = nil
        guard let kind = kind, let image = image else { return }
        guard let data = image.jpegData(compressionQuality: 0.85) else {
            errorText = tr("kyc_file_read_error")
            return
        }
        stage(kind: kind, data: data, filename: "camera-\(kind).jpg", mime: "image/jpeg")
    }

    private func handleFile(_ result: Result<[URL], Error>) {
        let kind = pendingKind
        pendingKind = nil
        guard let kind = kind else { return }
        errorText = nil
        switch result {
        case .failure:
            errorText = tr("kyc_file_read_error")
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                errorText = tr("kyc_file_read_error")
                return
            }
            let mime: String = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            stage(kind: kind, data: data, filename: url.lastPathComponent, mime: mime)
        }
    }

    // MARK: Navigation + submit

    private func next() {
        let profile = s.profile()
        if s.step == Onboarding.stepSignature {
            if s.strokes.isEmpty {
                errorText = tr("ob_signature_required")
                return
            }
            // Render and stage the signature, then validate the whole step.
            do {
                let png = renderSignature(strokes: s.strokes, size: s.padSize)
                let staged = try store.stageSignature(pngData: png)
                s.files[DocKind.signature] = staged
                if let msg = Onboarding.validateSignature(s.profile(), attached: Set(s.files.keys)) {
                    errorText = msg
                } else {
                    errorText = nil
                    s.step += 1
                }
            } catch {
                errorText = errorMessage(error)
            }
            return
        }
        var msg: String?
        switch s.step {
        case Onboarding.stepAccount:
            msg = Onboarding.validateAccount(username: s.username, email: s.email, password: s.password,
                                             confirm: s.confirm, phone: s.phone, store: store)
        case Onboarding.stepPersonal:
            msg = Onboarding.validatePersonal(profile)
        case Onboarding.stepAddress:
            msg = Onboarding.validateAddress(profile)
        case Onboarding.stepEmployment:
            msg = Onboarding.validateEmployment(profile)
        case Onboarding.stepSetup:
            msg = Onboarding.validateSetup(profile)
        case Onboarding.stepIdentity:
            msg = Onboarding.validateIdentity(profile, attached: Set(s.files.keys))
        default:
            msg = nil
        }
        if let msg = msg {
            errorText = msg
        } else {
            errorText = nil
            s.step += 1
        }
    }

    private func submit() {
        loading = true
        errorText = nil
        let username = s.username
        let email = s.email
        let password = s.password
        let profile = s.profile()
        let files: [StoredFile] = Array(s.files.values)
        let accounts = store
        Task { @MainActor in
            do {
                let user: LocalUser = try await Task.detached(priority: .userInitiated) { () throws -> LocalUser in
                    try accounts.register(username: username, email: email, password: password, profile: profile, files: files)
                }.value
                accounts.signIn(user)
                if user.profile.virtualCard { issueVirtualCard(user) }
                addInbox("account", tr("nf_welcome_title"), tr("nf_welcome_body"))
                loading = false
                onRegistered(user.toUser())
            } catch let e as OnboardingException {
                s.step = e.step
                errorText = e.message
                loading = false
            } catch {
                errorText = errorMessage(error)
                loading = false
            }
        }
    }

    private func issueVirtualCard(_ user: LocalUser) {
        guard let data = try? store.data(), let account = data.accounts.first else { return }
        let id = "lcrd_\(Int64(Date().timeIntervalSince1970 * 1000))"
        let card = LocalCard(
            id: id,
            accountId: account.id,
            holderName: user.profile.fullName.uppercased(),
            brand: "visa",
            type: "debit",
            form: "virtual",
            pan: CardStore.generatePan(brand: "visa"),
            cvv: CardStore.generateCvv(),
            expiry: CardStore.newExpiry(),
            status: "active",
            createdAt: TimeKit.nowInstant()
        )
        Services.shared.cards.addLocalCard(card, settings: CardSettings(cardId: id))
        Services.shared.cards.logEvent(cardId: id, code: "created")
        Services.shared.cards.logEvent(cardId: id, code: "activated")
    }
}

// MARK: - Option labels

/// Localised label for a stored option key (titles, employment, income bands ...). Unmapped keys (currencies) show as-is.
private func optionText(_ key: String) -> String {
    let map: [String: String] = [
        "mr": "ob_t_mr", "mrs": "ob_t_mrs", "ms": "ob_t_ms", "miss": "ob_t_miss", "mx": "ob_t_mx", "dr": "ob_t_dr",
        "employed": "ob_emp_employed", "self-employed": "ob_emp_self", "student": "ob_emp_student",
        "retired": "ob_emp_retired", "unemployed": "ob_emp_unemployed",
        "lt20": "ob_inc_lt20", "20to50": "ob_inc_20to50", "50to100": "ob_inc_50to100", "gt100": "ob_inc_gt100",
        "salary": "ob_src_salary", "savings": "ob_src_savings", "business": "ob_src_business",
        "pension": "ob_src_pension", "investments": "ob_src_investments", "inheritance": "ob_src_inheritance",
        "other": "ob_src_other",
        "p_everyday": "ob_pur_everyday", "p_savings": "ob_pur_savings", "p_salary": "ob_pur_salary",
        "p_bills": "ob_pur_bills", "p_travel": "ob_pur_travel",
        "passport": "ob_idt_passport", "national_id": "ob_idt_national", "driving_licence": "ob_idt_driving",
    ]
    if let stringKey = map[key] { return tr(stringKey) }
    return key
}

private func docLabel(_ kind: String) -> String {
    switch kind {
    case DocKind.idFront: return tr("ob_doc_id_front")
    case DocKind.idBack: return tr("ob_doc_id_back")
    case DocKind.selfie: return tr("ob_doc_selfie")
    case DocKind.proofOfAddress: return tr("ob_doc_proof_address")
    case DocKind.incomeProof: return tr("ob_doc_income")
    default: return tr("ob_title_signature")
    }
}

// MARK: - Shared step widgets

private struct OptionSelector: View {
    var label: String
    var value: String
    var keys: [String]
    var onSelect: (String) -> Void

    var body: some View {
        Selector(
            label: label,
            selectedLabel: value.isBlank ? tr("ob_select") : optionText(value),
            options: keys.map { ($0, optionText($0)) },
            onSelected: onSelect
        )
    }
}

private struct CountrySelector: View {
    var label: String
    var code: String
    var countries: [(String, String)]
    var onSelect: (String) -> Void

    var body: some View {
        Selector(
            label: label,
            selectedLabel: countries.first(where: { $0.0 == code })?.1 ?? tr("ob_select"),
            options: countries,
            onSelected: onSelect
        )
    }
}

private struct SwitchRow: View {
    var title: String
    var desc: String
    var checked: Bool
    var enabled: Bool = true
    var onChange: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(AppFont.titleSmall).foregroundColor(Theme.onSurface)
                Text(desc).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: Binding(get: { checked }, set: { onChange($0) }))
                .labelsHidden()
                .disabled(!enabled)
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surfaceLow))
    }
}

/// Password text field with the show/hide toggle and a helper line underneath.
private struct RegisterPasswordField: View {
    var label: String
    @Binding var text: String
    var locator: String
    var visible: Bool
    var helper: String?
    var onToggle: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(AppFont.labelMedium).foregroundColor(Theme.onSurfaceVariant)
            HStack(spacing: 8) {
                Group {
                    if visible {
                        TextField("", text: $text)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                    } else {
                        SecureField("", text: $text)
                    }
                }
                .font(AppFont.bodyLarge)
                .accessibilityIdentifier(locator)
                if let onToggle = onToggle {
                    Button(action: onToggle) {
                        Image(systemName: visible ? "eye.slash" : "eye")
                            .foregroundColor(Theme.onSurfaceVariant)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(visible ? tr("hide_password") : tr("show_password"))
                    .accessibilityIdentifier("register_password_toggle")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceLow))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.outline, lineWidth: 1))
            if let helper = helper {
                Text(helper).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            }
        }
    }
}

// MARK: - Steps

private struct AccountStep: View {
    @ObservedObject var s: OnboardingState
    @State private var visible = false

    var body: some View {
        AppTextField(label: tr("username"), text: $s.username, locator: Chaos.locator("register_username"),
                     keyboard: .default, capitalization: .never, helper: tr("reg_username_hint"))
        AppTextField(label: tr("email"), text: $s.email, locator: Chaos.locator("register_email"),
                     keyboard: .emailAddress, capitalization: .never)
        AppTextField(label: tr("ob_phone"), text: $s.phone, locator: Chaos.locator("register_phone"),
                     keyboard: .phonePad, capitalization: .never, helper: tr("ob_phone_hint"))
        RegisterPasswordField(label: tr("password"), text: $s.password, locator: Chaos.locator("register_password"),
                              visible: visible, helper: tr("reg_password_hint"), onToggle: { visible.toggle() })
        RegisterPasswordField(label: tr("confirm_password"), text: $s.confirm, locator: Chaos.locator("register_confirm"),
                              visible: visible, helper: nil, onToggle: nil)
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "shield.fill").foregroundColor(Theme.primary).font(.system(size: 18))
            Text(tr("reg_local_notice")).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surfaceContainer))
    }
}

private struct PersonalStep: View {
    @ObservedObject var s: OnboardingState

    private var dobRange: ClosedRange<Date> {
        let cal = TimeKit.calendar
        let now = Date()
        let upper: Date = cal.date(byAdding: .year, value: -18, to: now) ?? now
        let lower: Date = cal.date(from: DateComponents(year: 1920, month: 1, day: 1)) ?? Date(timeIntervalSince1970: 0)
        return lower...upper
    }

    var body: some View {
        let cal = TimeKit.calendar
        let initial: Date = cal.date(byAdding: .year, value: -30, to: Date()) ?? Date()
        OptionSelector(label: tr("ob_title"), value: s.title, keys: Onboarding.titles) { s.title = $0 }
        AppTextField(label: tr("ob_first_name"), text: $s.firstName, locator: Chaos.locator("register_first_name"),
                     keyboard: .default, capitalization: .words)
        AppTextField(label: tr("ob_last_name"), text: $s.lastName, locator: Chaos.locator("register_last_name"),
                     keyboard: .default, capitalization: .words)
        DateField(label: tr("ob_dob"), value: s.dateOfBirth, onValueChange: { s.dateOfBirth = $0 },
                  range: dobRange, initial: initial, locator: Chaos.locator("register_dob"))
        CountrySelector(label: tr("ob_nationality"), code: s.nationality, countries: s.countries) { s.nationality = $0 }
        CountrySelector(label: tr("ob_tax_country"), code: s.taxCountry, countries: s.countries) { s.taxCountry = $0 }
        AppTextField(label: tr("ob_tax_id"), text: $s.taxId, locator: Chaos.locator("register_tax_id"),
                     keyboard: .default, capitalization: .never, helper: tr("ob_tax_id_hint"))
        CheckRow(checked: s.pep, onChange: { s.pep = $0 }, text: tr("ob_pep_label"), locator: "register_pep")
    }
}

private struct AddressStep: View {
    @ObservedObject var s: OnboardingState

    var body: some View {
        AppTextField(label: tr("ob_street"), text: $s.street, locator: Chaos.locator("register_street"),
                     keyboard: .default, capitalization: .words)
        AppTextField(label: tr("ob_city"), text: $s.city, locator: Chaos.locator("register_city"),
                     keyboard: .default, capitalization: .words)
        AppTextField(label: tr("ob_postcode"), text: $s.postcode, locator: Chaos.locator("register_postcode"),
                     keyboard: .default, capitalization: .characters)
        CountrySelector(label: tr("ob_country"), code: s.country, countries: s.countries) { s.country = $0 }
    }
}

private struct EmploymentStep: View {
    @ObservedObject var s: OnboardingState

    var body: some View {
        OptionSelector(label: tr("ob_employment_status"), value: s.employment, keys: Onboarding.employment) { s.employment = $0 }
        if s.employment == "employed" || s.employment == "self-employed" {
            AppTextField(label: tr(s.employment == "employed" ? "ob_employer" : "ob_company"), text: $s.employer,
                         locator: Chaos.locator("register_employer"), keyboard: .default, capitalization: .words)
            AppTextField(label: tr("ob_occupation"), text: $s.occupation, locator: Chaos.locator("register_occupation"),
                         keyboard: .default, capitalization: .words)
        }
        OptionSelector(label: tr("ob_income"), value: s.incomeBand, keys: Onboarding.incomeBands) { s.incomeBand = $0 }
        OptionSelector(label: tr("ob_source"), value: s.source, keys: Onboarding.sources) { s.source = $0 }
        OptionSelector(label: tr("ob_purpose"), value: s.purpose, keys: Onboarding.purposes) { s.purpose = $0 }
    }
}

private struct SetupStep: View {
    @ObservedObject var s: OnboardingState

    var body: some View {
        OptionSelector(label: tr("ob_currency"), value: s.currency, keys: Onboarding.currencies) { s.currency = $0 }
        SwitchRow(title: tr("ob_setup_current"), desc: tr("ob_setup_current_desc"), checked: true, enabled: false, onChange: { _ in })
        SwitchRow(title: tr("ob_setup_savings"), desc: tr("ob_setup_savings_desc"), checked: s.savings, onChange: { s.savings = $0 })
        SwitchRow(title: tr("ob_setup_card"), desc: tr("ob_setup_card_desc"), checked: s.virtualCard, onChange: { s.virtualCard = $0 })
        CheckRow(checked: s.marketing, onChange: { s.marketing = $0 }, text: tr("ob_consent_marketing"), locator: "register_marketing")
    }
}

private struct IdentityStep: View {
    @ObservedObject var s: OnboardingState
    var store: LocalAccountStore
    var onPick: (String) -> Void
    var onCamera: (String) -> Void
    var onRemove: (String) -> Void

    private struct Row: Identifiable {
        var kind: String
        var label: String
        var hint: String
        var required: Bool
        var id: String { kind }
    }

    private var rows: [Row] {
        var list: [Row] = []
        list.append(Row(kind: DocKind.idFront, label: tr("ob_doc_id_front"), hint: tr("ob_hint_id"), required: true))
        if s.idType != "passport" {
            list.append(Row(kind: DocKind.idBack, label: tr("ob_doc_id_back"), hint: tr("ob_hint_id"), required: true))
        }
        list.append(Row(kind: DocKind.selfie, label: tr("ob_doc_selfie"), hint: tr("ob_hint_selfie"), required: true))
        list.append(Row(kind: DocKind.proofOfAddress, label: tr("ob_doc_proof_address"), hint: tr("ob_hint_address"), required: true))
        list.append(Row(kind: DocKind.incomeProof, label: tr("ob_doc_income"), hint: tr("ob_hint_income"), required: false))
        return list
    }

    private var expiryRange: ClosedRange<Date> {
        let cal = TimeKit.calendar
        let tomorrow: Date = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) ?? Date()
        let upper: Date = cal.date(byAdding: .year, value: 20, to: Date()) ?? tomorrow
        return tomorrow...upper
    }

    var body: some View {
        let cal = TimeKit.calendar
        let initial: Date = cal.date(byAdding: .year, value: 5, to: Date()) ?? Date()
        OptionSelector(label: tr("ob_id_type"), value: s.idType, keys: Onboarding.idTypes) { s.idType = $0 }
        AppTextField(label: tr("ob_id_number"), text: $s.idNumber, locator: Chaos.locator("register_id_number"),
                     keyboard: .default, capitalization: .characters)
        CountrySelector(label: tr("ob_id_country"), code: s.idCountry, countries: s.countries) { s.idCountry = $0 }
        DateField(label: tr("ob_id_expiry"), value: s.idExpiry, onValueChange: { s.idExpiry = $0 },
                  range: expiryRange, initial: initial, locator: Chaos.locator("register_id_expiry"))
        ForEach(rows) { row in
            AttachmentRow(
                label: row.label,
                hint: row.hint,
                required: row.required,
                stored: s.files[row.kind],
                fileURL: store.stagedFile(kind: row.kind),
                kind: row.kind,
                onPick: { onPick(row.kind) },
                onCamera: { onCamera(row.kind) },
                onRemove: { onRemove(row.kind) }
            )
        }
    }
}

private struct SignatureStep: View {
    @ObservedObject var s: OnboardingState

    var body: some View {
        SignaturePad(strokes: $s.strokes, size: $s.padSize)
            .accessibilityIdentifier(Chaos.locator("register_signature"))
        HStack {
            Spacer(minLength: 0)
            Button(tr("ob_sign_clear")) { s.strokes = [] }
                .font(AppFont.labelLarge)
                .disabled(s.strokes.isEmpty)
                .accessibilityIdentifier("register_signature_clear")
        }
        CheckRow(checked: s.terms, onChange: { s.terms = $0 }, text: tr("ob_consent_terms"), locator: "register_terms")
        CheckRow(checked: s.privacy, onChange: { s.privacy = $0 }, text: tr("ob_consent_privacy"), locator: "register_privacy")
        CheckRow(checked: s.declared, onChange: { s.declared = $0 }, text: tr("ob_consent_declaration"), locator: "register_declaration")
    }
}

private struct ReviewStep: View {
    @ObservedObject var s: OnboardingState
    var store: LocalAccountStore

    private var accountsText: String {
        var parts: [String] = [tr("ob_setup_current")]
        if s.savings { parts.append(tr("ob_setup_savings")) }
        return parts.joined(separator: " + ") + " (\(s.currency))"
    }

    private var attachedKinds: [String] {
        OnboardingState.documentOrder.filter { s.files[$0] != nil }
    }

    var body: some View {
        SectionCard(title: tr("ob_title_personal"), icon: "person.fill") {
            ReviewLine(label: tr("ob_full_name"), value: "\(optionText(s.title)) \(s.firstName) \(s.lastName)")
            ReviewLine(label: tr("ob_dob"), value: s.dateOfBirth)
            ReviewLine(label: tr("ob_nationality"), value: s.countryName(s.nationality))
            ReviewLine(label: tr("email"), value: s.email)
            ReviewLine(label: tr("ob_phone"), value: s.phone)
            ReviewLine(label: tr("username"), value: s.username)
        }
        SectionCard(title: tr("ob_title_address"), icon: "house.fill") {
            ReviewLine(label: tr("ob_title_address"),
                       value: "\(s.street), \(s.postcode) \(s.city), \(s.countryName(s.country))")
        }
        SectionCard(title: tr("ob_title_employment"), icon: "briefcase.fill") {
            ReviewLine(label: tr("ob_employment_status"), value: optionText(s.employment))
            if !s.employer.isBlank {
                ReviewLine(label: tr("ob_employer"), value: "\(s.employer) — \(s.occupation)")
            }
            ReviewLine(label: tr("ob_income"), value: optionText(s.incomeBand))
            ReviewLine(label: tr("ob_source"), value: optionText(s.source))
        }
        SectionCard(title: tr("ob_title_setup"), icon: "lock.fill") {
            ReviewLine(label: tr("ob_accounts_label"), value: accountsText)
            if s.virtualCard {
                ReviewLine(label: tr("ob_setup_card"), value: tr("ob_yes"))
            }
        }
        SectionCard(title: tr("ob_title_identity"), icon: "person.text.rectangle.fill") {
            ReviewLine(label: optionText(s.idType), value: s.idNumber.uppercased() + " · " + s.countryName(s.idCountry))
            ReviewLine(label: tr("ob_id_expiry"), value: s.idExpiry)
            ForEach(attachedKinds, id: \.self) { kind in
                ReviewLine(label: docLabel(kind), value: s.files[kind]?.filename ?? "")
            }
        }
        SectionCard(title: tr("ob_title_signature"), icon: "signature") {
            if let sig = s.files[DocKind.signature] {
                ThumbnailView(url: store.stagedFile(kind: DocKind.signature), mime: sig.mime, version: sig.sizeBytes,
                              fill: false, placeholderIcon: nil)
                    .frame(maxWidth: .infinity)
                    .frame(height: 110)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel(tr("ob_title_signature"))
            }
        }
        Text(tr("ob_review_hint")).font(AppFont.bodySmall).foregroundColor(Theme.onSurfaceVariant)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
