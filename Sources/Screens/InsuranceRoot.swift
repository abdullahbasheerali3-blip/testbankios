import SwiftUI

// =====================================================================================
// Insurance area (business + motor + partners). Entirely offline: all data lives in
// InsuranceStore on this device. Reached from the login screen; "Banking" returns to it.
// Port of the shell + Home/Quotes/Policies tabs from Android InsuranceScreens.kt.
// =====================================================================================

enum InsTab: Int, CaseIterable {
    case home, quotes, policies, claims, more

    var label: String {
        switch self {
        case .home: return "Home"
        case .quotes: return "Quotes"
        case .policies: return "Policies"
        case .claims: return "Claims"
        case .more: return "More"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .quotes: return "doc.text.fill"
        case .policies: return "checkmark.shield.fill"
        case .claims: return "exclamationmark.triangle.fill"
        case .more: return "ellipsis"
        }
    }

    var tag: String {
        switch self {
        case .home: return "ins_tab_home"
        case .quotes: return "ins_tab_quotes"
        case .policies: return "ins_tab_policies"
        case .claims: return "ins_tab_claims"
        case .more: return "ins_tab_more"
        }
    }
}

enum InsRoute {
    case quoteForm(String?)
    case quote(String)
    case apply(String)
    case pay(String)
    case policy(String)
    case claimForm(policy: String?, ref: String?)
    case claim(String)
    case motorForm(String?)
    case motorQuote(String)
    case motorBuy(String)
    case motorPolicy(String)
    case partners
    case partnerForm(String?)
    case partner(String)
    case faq
    case demo
}

struct InsuranceRoot: View {
    var onExit: () -> Void

    var body: some View {
        InsuranceShell(store: Services.shared.insurance, onExit: onExit)
    }
}

struct InsuranceShell: View {
    @ObservedObject var store: InsuranceStore
    var onExit: () -> Void

    @State private var tab: InsTab = .home
    @State private var stack: [InsRoute] = []

    private func push(_ r: InsRoute) { stack.append(r) }
    private func pop() { if !stack.isEmpty { stack.removeLast() } }
    private func replaceTop(_ r: InsRoute) { pop(); push(r) }
    private func jump(_ t: InsTab, _ r: InsRoute) { stack.removeAll(); tab = t; push(r) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            bottomBar
        }
        .background(InsColors.canvas.ignoresSafeArea())
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(InsColors.accent)
                .frame(width: 36, height: 36)
                .overlay(Image(systemName: "shield.fill").font(.system(size: 18)).foregroundColor(.white))
            VStack(alignment: .leading, spacing: 0) {
                Text("Expleo Insurance").font(AppFont.titleMedium).fontWeight(.bold).foregroundColor(.white)
                Text("Business · Motor · Partners").font(AppFont.labelSmall).foregroundColor(Color.white.opacity(0.7))
            }
            Spacer(minLength: 0)
            Button(action: onExit) {
                HStack(spacing: 6) {
                    Image(systemName: "building.columns").font(.system(size: 15))
                    Text("Banking").font(AppFont.labelLarge)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .frame(height: 44)
            }
            .accessibilityIdentifier("ins_back_to_banking")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(
            LinearGradient(colors: [InsColors.deep, InsColors.deepMid], startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea(edges: .top)
        )
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            ForEach(InsTab.allCases, id: \.self) { item in
                let selected: Bool = tab == item && stack.isEmpty
                Button {
                    stack.removeAll()
                    tab = item
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.icon)
                            .font(.system(size: 20))
                            .frame(width: 56, height: 30)
                            .background(Capsule().fill(selected ? InsColors.tint : Color.clear))
                        Text(item.label).font(AppFont.labelMedium)
                    }
                    .foregroundColor(selected ? InsColors.deep : InsColors.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(item.tag)
                .accessibilityLabel(item.label)
            }
        }
        .background(Color.white.shadow(color: .black.opacity(0.12), radius: 8, y: -2).ignoresSafeArea(edges: .bottom))
    }

    // MARK: Routing

    @ViewBuilder
    private var content: some View {
        if let r = stack.last {
            routeView(r).id("\(stack.count)-\(String(describing: r))")
        } else {
            tabView
        }
    }

    @ViewBuilder
    private var tabView: some View {
        switch tab {
        case .home:
            InsHomeTab(
                store: store,
                onBusiness: { push(.quoteForm(nil)) },
                onMotor: { push(.motorForm(nil)) },
                onClaim: { push(.claimForm(policy: nil, ref: nil)) },
                onPartners: { push(.partners) },
                onOpenTab: { t in stack.removeAll(); tab = t }
            )
        case .quotes:
            InsQuotesTab(
                store: store,
                onNewBusiness: { push(.quoteForm(nil)) },
                onNewMotor: { push(.motorForm(nil)) },
                onOpenBusiness: { ref in push(.quote(ref)) },
                onOpenMotor: { ref in push(.motorQuote(ref)) }
            )
        case .policies:
            InsPoliciesTab(
                store: store,
                onOpenBusiness: { number in push(.policy(number)) },
                onOpenMotor: { number in push(.motorPolicy(number)) }
            )
        case .claims:
            InsClaimsTab(
                store: store,
                onNew: { push(.claimForm(policy: nil, ref: nil)) },
                onOpen: { ref in push(.claim(ref)) }
            )
        case .more:
            InsMoreTab(
                onPartners: { push(.partners) },
                onFaq: { push(.faq) },
                onDemo: { push(.demo) },
                onExit: onExit
            )
        }
    }

    @ViewBuilder
    private func routeView(_ r: InsRoute) -> some View {
        switch r {
        case .quoteForm(let ref):
            InsQuoteFormScreen(store: store, ref: ref, onBack: { pop() }, onSaved: { saved in
                if ref == nil { replaceTop(.quote(saved)) } else { pop() }
            })
        case .quote(let ref):
            InsQuoteDetailScreen(
                store: store, ref: ref, onBack: { pop() },
                onEdit: { push(.quoteForm(ref)) },
                onApply: { push(.apply(ref)) },
                onPay: { push(.pay(ref)) },
                onOpenPolicy: { number in push(.policy(number)) }
            )
        case .apply(let ref):
            InsApplyScreen(store: store, ref: ref, onBack: { pop() }, onDone: { pop() })
        case .pay(let ref):
            InsPayScreen(store: store, ref: ref, onBack: { pop() }, onPaid: { number in jump(.policies, .policy(number)) })
        case .policy(let number):
            InsPolicyDetailScreen(
                store: store, number: number, onBack: { pop() },
                onClaim: { push(.claimForm(policy: number, ref: nil)) },
                onOpenClaim: { ref in push(.claim(ref)) }
            )
        case .claimForm(let policy, let ref):
            InsClaimFormScreen(store: store, policyArg: policy, ref: ref, onBack: { pop() }, onSaved: { saved in
                if ref == nil { jump(.claims, .claim(saved)) } else { pop() }
            })
        case .claim(let ref):
            InsClaimDetailScreen(store: store, ref: ref, onBack: { pop() }, onEdit: { push(.claimForm(policy: nil, ref: ref)) })
        case .motorForm(let ref):
            MotorFormScreen(store: store, ref: ref, onBack: { pop() }, onSaved: { saved in
                if ref == nil { replaceTop(.motorQuote(saved)) } else { pop() }
            })
        case .motorQuote(let ref):
            MotorQuoteScreen(
                store: store, ref: ref, onBack: { pop() },
                onEdit: { push(.motorForm(ref)) },
                onBuy: { push(.motorBuy(ref)) },
                onOpenPolicy: { number in push(.motorPolicy(number)) }
            )
        case .motorBuy(let ref):
            MotorBuyScreen(store: store, ref: ref, onBack: { pop() }, onBought: { number in jump(.policies, .motorPolicy(number)) })
        case .motorPolicy(let number):
            MotorPolicyScreen(store: store, number: number, onBack: { pop() })
        case .partners:
            PartnersScreen(
                store: store, onBack: { pop() },
                onOpenPartner: { code in push(.partner(code)) },
                onNewPartner: { push(.partnerForm(nil)) }
            )
        case .partnerForm(let code):
            PartnerFormScreen(store: store, code: code, onBack: { pop() }, onSaved: { pop() })
        case .partner(let code):
            PartnerDetailScreen(store: store, code: code, onBack: { pop() }, onEdit: { push(.partnerForm(code)) })
        case .faq:
            InsFaqScreen(onBack: { pop() })
        case .demo:
            InsDemoScreen(store: store, onBack: { pop() })
        }
    }
}

// MARK: - Home

struct InsHomeTab: View {
    @ObservedObject var store: InsuranceStore
    var onBusiness: () -> Void
    var onMotor: () -> Void
    var onClaim: () -> Void
    var onPartners: () -> Void
    var onOpenTab: (InsTab) -> Void

    private let steps: [(String, String)] = [
        ("Quote", "Tell us about your business or vehicle and pick your cover."),
        ("Apply", "Confirm a few details so we can underwrite you."),
        ("Pay", "Pay annually, monthly or in one go by card."),
        ("Covered", "Your policy and documents are ready instantly."),
    ]

    var body: some View {
        let _ = store.version
        let activePolicies: Int = store.policies().filter { store.policyState($0) == "active" }.count
            + store.motorPolicies().filter { store.motorState($0) == "active" }.count
        let openClaims: Int = store.claims().filter { $0.status != "settled" }.count
        let liveStatuses: [String] = ["quoted", "accepted", "referred"]
        let openQuotes: Int = store.quotes().filter { liveStatuses.contains($0.status) }.count
            + store.motorQuotes().filter { $0.status == "quoted" }.count

        InsPage {
            InsHero {
                Text("Insurance, made simple")
                    .font(AppFont.labelMedium)
                    .foregroundColor(.white)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
                Text("Cover for your business and your vehicle.")
                    .font(AppFont.headlineSmall).foregroundColor(.white)
                Text("Get a tailored price in minutes, buy in a few taps and claim without the paperwork.")
                    .font(AppFont.bodyMedium).foregroundColor(Color.white.opacity(0.85))
                HStack(spacing: 10) {
                    Button(action: onBusiness) {
                        Text("Get a quote").font(AppFont.labelLarge).fontWeight(.bold)
                            .foregroundColor(InsColors.deep)
                            .padding(.horizontal, 18).frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(InsColors.amber))
                    }
                    .accessibilityIdentifier("ins_home_quote")
                    Button(action: onMotor) {
                        Text("Insure a vehicle").font(AppFont.labelLarge)
                            .foregroundColor(.white)
                            .padding(.horizontal, 18).frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.18)))
                    }
                    .accessibilityIdentifier("ins_home_motor_cta")
                }
            }

            InsBanner(text: "New here? Use code WELCOME10 for 10% off business cover.", color: InsColors.amber, icon: "tag.fill")

            InsSectionTitle(text: "What do you need?")
            HStack(spacing: 12) {
                InsProductTile(icon: "building.2.fill", title: "Business insurance", subtitle: "Liability, property, fleet & staff cover",
                               color: InsColors.accent, tag: "ins_tile_business", onClick: onBusiness)
                InsProductTile(icon: "car.fill", title: "Motor insurance", subtitle: "Car, bike & commercial – plans, IDV, add-ons",
                               color: InsColors.blue, tag: "ins_tile_motor", onClick: onMotor)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                InsProductTile(icon: "exclamationmark.triangle.fill", title: "Make a claim", subtitle: "Report an incident and track it",
                               color: InsColors.coral, tag: "ins_tile_claim", onClick: onClaim)
                InsProductTile(icon: "person.3.fill", title: "Partners & commission", subtitle: "Agents, brokers & sellers – rates and payouts",
                               color: InsColors.violet, tag: "ins_tile_partners", onClick: onPartners)
            }
            .fixedSize(horizontal: false, vertical: true)

            InsSectionTitle(text: "My cover")
            InsCard {
                HStack(spacing: 0) {
                    InsStatBlock(value: String(activePolicies), label: "Active policies", color: InsColors.green, tag: "ins_stat_policies") { onOpenTab(.policies) }
                    InsStatBlock(value: String(openClaims), label: "Open claims", color: InsColors.coral, tag: "ins_stat_claims") { onOpenTab(.claims) }
                    InsStatBlock(value: String(openQuotes), label: "Live quotes", color: InsColors.blue, tag: "ins_stat_quotes") { onOpenTab(.quotes) }
                }
            }

            InsSectionTitle(text: "How it works")
            InsCard {
                ForEach(Array(steps.enumerated()), id: \.offset) { pair in
                    HStack(spacing: 12) {
                        Circle().fill(InsColors.tint).frame(width: 30, height: 30)
                            .overlay(Text(String(pair.offset + 1)).font(AppFont.bodyMedium).fontWeight(.bold).foregroundColor(InsColors.deep))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pair.element.0).font(AppFont.bodyMedium).fontWeight(.bold).foregroundColor(InsColors.ink)
                            Text(pair.element.1).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

struct InsStatBlock: View {
    var value: String
    var label: String
    var color: Color
    var tag: String
    var onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            VStack(spacing: 2) {
                Text(value).font(AppFont.headlineMedium).foregroundColor(color)
                Text(label).font(AppFont.labelSmall).foregroundColor(InsColors.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(tag)
    }
}

// MARK: - Lists

func insCovers(_ codes: [String]) -> String {
    codes.map { InsuranceEngine.coverLabel($0) }.joined(separator: " · ")
}

struct InsQuotesTab: View {
    @ObservedObject var store: InsuranceStore
    var onNewBusiness: () -> Void
    var onNewMotor: () -> Void
    var onOpenBusiness: (String) -> Void
    var onOpenMotor: (String) -> Void

    @State private var filter: Int = 0

    var body: some View {
        let _ = store.version
        let biz: [InsQuote] = filter != 2 ? store.quotes() : []
        let motor: [MotorQuote] = filter != 1 ? store.motorQuotes() : []

        InsPage {
            ScreenHeader(title: "Quotes", subtitle: "Your saved quotes. Everything stays on this device.")
            HStack(spacing: 10) {
                InsPrimaryButton(text: "Business", icon: "plus", tag: "ins_new_quote", action: onNewBusiness)
                InsPrimaryButton(text: "Motor", icon: "plus", tag: "ins_new_motor_quote", action: onNewMotor)
            }
            SegmentedTabs(options: ["All", "Business", "Motor"], selected: $filter)
            if biz.isEmpty && motor.isEmpty {
                EmptyState(systemName: "doc.text.fill", title: "No quotes yet", message: "Tap Business or Motor to price your cover.")
            }
            ForEach(biz, id: \.reference) { q in
                let price: PriceResult = store.priceOf(q)
                let industry: String = InsuranceEngine.INDUSTRY[q.input.industry]?.label ?? ""
                InsCard(accent: InsColors.accent, tag: "ins_quote_\(q.reference)", onClick: { onOpenBusiness(q.reference) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "building.2.fill").font(.system(size: 15)).foregroundColor(InsColors.accent)
                        Text(q.reference).font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: q.status)
                    }
                    Text(insCovers(q.input.covers)).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                    HStack {
                        Text("\(q.name) · \(industry)").font(AppFont.bodySmall).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(gbp(price.annual) + "/yr").font(AppFont.titleSmall).foregroundColor(InsColors.deep)
                    }
                }
            }
            ForEach(motor, id: \.reference) { q in
                InsCard(accent: InsColors.blue, tag: "ins_quote_\(q.reference)", onClick: { onOpenMotor(q.reference) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "car.fill").font(.system(size: 15)).foregroundColor(InsColors.blue)
                        Text(q.reference).font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: q.status)
                    }
                    Text("\(q.vehicle.make) \(q.vehicle.model) · \(q.vehicle.regNo)").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                    HStack {
                        Text("\(q.pricing.planLabel) · \(q.sel.tenure) yr").font(AppFont.bodySmall).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(inr(q.pricing.total)).font(AppFont.titleSmall).foregroundColor(InsColors.deep)
                    }
                }
            }
        }
    }
}

struct InsPoliciesTab: View {
    @ObservedObject var store: InsuranceStore
    var onOpenBusiness: (String) -> Void
    var onOpenMotor: (String) -> Void

    @State private var filter: Int = 0

    var body: some View {
        let _ = store.version
        let biz: [InsPolicy] = filter != 2 ? store.policies() : []
        let motor: [MotorPolicy] = filter != 1 ? store.motorPolicies() : []

        InsPage {
            ScreenHeader(title: "Policies", subtitle: "Your active and past policies.")
            SegmentedTabs(options: ["All", "Business", "Motor"], selected: $filter)
            if biz.isEmpty && motor.isEmpty {
                EmptyState(systemName: "checkmark.shield.fill", title: "No policies yet", message: "Accept a quote and pay to issue your first policy.")
            }
            ForEach(biz, id: \.policyNumber) { p in
                InsCard(accent: InsColors.accent, tag: "ins_policy_\(p.policyNumber)", onClick: { onOpenBusiness(p.policyNumber) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "building.2.fill").font(.system(size: 15)).foregroundColor(InsColors.accent)
                        Text(p.policyNumber).font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: store.policyState(p))
                    }
                    Text(p.tradingName).font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                    Text(insCovers(p.input.covers)).font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                    Text("\(fmtDate(p.startDate)) – \(fmtDate(p.endDate))").font(AppFont.bodySmall).foregroundColor(InsColors.ink)
                }
            }
            ForEach(motor, id: \.policyNumber) { p in
                InsCard(accent: InsColors.blue, tag: "ins_policy_\(p.policyNumber)", onClick: { onOpenMotor(p.policyNumber) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "car.fill").font(.system(size: 15)).foregroundColor(InsColors.blue)
                        Text(p.policyNumber).font(AppFont.titleMedium).foregroundColor(InsColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        InsStatus(status: store.motorState(p))
                    }
                    Text("\(p.vehicle.make) \(p.vehicle.model) · \(p.vehicle.regNo)").font(AppFont.bodyMedium).foregroundColor(InsColors.ink)
                    Text("\(p.pricing.planLabel) · \(fmtDate(p.startDate)) – \(fmtDate(p.endDate))").font(AppFont.bodySmall).foregroundColor(InsColors.muted)
                }
            }
        }
    }
}
