import Foundation
import UIKit

// Port of Android data/InsuranceDocs.kt: offline PDF documents (quote, certificate, schedule, wording,
// invoice/receipt, or the full pack) for business (GBP) and motor (INR) policies, generated on-device.
// Each function writes a PDF into the caches folder and returns its file URL, ready for a share sheet.

enum InsuranceDocs {
    static let KINDS: [(first: String, second: String)] = [
        (first: "certificate", second: "Certificate of Insurance"),
        (first: "schedule", second: "Policy Schedule"),
        (first: "wording", second: "Policy Wording"),
        (first: "invoice", second: "Invoice & Receipt"),
        (first: "pack", second: "Full document pack"),
    ]

    private static let navy: UInt32 = 0x26104A
    private static let accent: UInt32 = 0xE6007E
    private static let muted: UInt32 = 0x6C6485
    private static let line: UInt32 = 0xE2DCF0
    private static let green: UInt32 = 0x0A7A47
    private static let red: UInt32 = 0x9D0F33
    private static let ink: UInt32 = 0x1B1233
    private static let foot = "Expleo Test Insurance is a demonstration application. Documents have no legal effect and no real cover is provided."

    private typealias KV = (String, String)

    private struct Row {
        var label: String
        var amount: Double
        var style: String = ""
    }

    private static func color(_ rgb: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((rgb >> 16) & 0xFF) / 255.0,
            green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
            blue: CGFloat(rgb & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    // MARK: formatting

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    private static func date(_ s: String?) -> String {
        guard let s = s, !s.isBlank else { return "-" }
        let head = String(s.prefix(10))
        if let d = TimeKit.parseDay(head) { return dayFormatter.string(from: d) }
        return s
    }

    private static func gbp(_ n: Double) -> String { (n < 0 ? "-" : "") + InsuranceStore.gbp(abs(n)) }
    private static func inr(_ n: Double) -> String { (n < 0 ? "-" : "") + InsuranceStore.inr(abs(n)) }
    private static func inr(_ n: Int) -> String { inr(Double(n)) }

    // MARK: minimal flowing-text PDF writer (A4)

    private final class Pdf {
        let title: String
        private let data = NSMutableData()
        private var pageNo = 0
        var y: CGFloat = 0
        let w: CGFloat = 595
        let h: CGFloat = 842
        let left: CGFloat = 44
        let right: CGFloat = 551
        var cw: CGFloat { right - left }

        init(title: String) {
            self.title = title
            UIGraphicsBeginPDFContextToData(data, CGRect(x: 0, y: 0, width: w, height: h), nil)
            newPage()
        }

        private func font(_ size: CGFloat, _ bold: Bool) -> UIFont {
            bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
        }

        private func attrs(_ size: CGFloat, _ bold: Bool, _ rgb: UInt32) -> [NSAttributedString.Key: Any] {
            [.font: font(size, bold), .foregroundColor: InsuranceDocs.color(rgb)]
        }

        private func fill(_ rect: CGRect, _ rgb: UInt32, radius: CGFloat = 0) {
            InsuranceDocs.color(rgb).setFill()
            if radius > 0 {
                UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
            } else {
                UIRectFill(rect)
            }
        }

        private func stroke(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ rgb: UInt32, _ width: CGFloat) {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: x1, y: y1))
            path.addLine(to: CGPoint(x: x2, y: y2))
            path.lineWidth = width
            InsuranceDocs.color(rgb).setStroke()
            path.stroke()
        }

        /// Draw single-line text whose baseline sits at `baseline`.
        func drawText(_ text: String, x: CGFloat, baseline: CGFloat, size: CGFloat, bold: Bool = false, rgb: UInt32 = InsuranceDocs.ink) {
            let f = font(size, bold)
            (text as NSString).draw(at: CGPoint(x: x, y: baseline - f.ascender), withAttributes: attrs(size, bold, rgb))
        }

        func measure(_ text: String, size: CGFloat, bold: Bool = false) -> CGFloat {
            (text as NSString).size(withAttributes: attrs(size, bold, InsuranceDocs.ink)).width
        }

        private func paragraphAttrs(_ size: CGFloat, _ bold: Bool, _ rgb: UInt32) -> [NSAttributedString.Key: Any] {
            let style = NSMutableParagraphStyle()
            style.lineHeightMultiple = 1.1
            style.lineBreakMode = .byWordWrapping
            var a = attrs(size, bold, rgb)
            a[.paragraphStyle] = style
            return a
        }

        private func layoutHeight(_ text: String, _ size: CGFloat, _ bold: Bool, _ width: CGFloat) -> CGFloat {
            let rect = (text as NSString).boundingRect(
                with: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: paragraphAttrs(size, bold, InsuranceDocs.ink),
                context: nil
            )
            return ceil(rect.height)
        }

        private func drawLayout(_ text: String, _ size: CGFloat, _ bold: Bool, _ rgb: UInt32, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
            (text as NSString).draw(
                with: CGRect(x: x, y: y, width: width, height: height + 2),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: paragraphAttrs(size, bold, rgb),
                context: nil
            )
        }

        func newPage() {
            if pageNo > 0 { finishPage() }
            pageNo += 1
            UIGraphicsBeginPDFPageWithInfo(CGRect(x: 0, y: 0, width: w, height: h), nil)
            fill(CGRect(x: 0, y: 0, width: w, height: 62), InsuranceDocs.navy)
            fill(CGRect(x: left, y: 16, width: 28, height: 28), InsuranceDocs.accent, radius: 7)
            drawText("e", x: left + 9, baseline: 38, size: 17, bold: true, rgb: 0xFFFFFF)
            drawText("Expleo Test Insurance", x: left + 38, baseline: 32, size: 13, bold: true, rgb: 0xFFFFFF)
            drawText(title, x: left + 38, baseline: 47, size: 9, bold: false, rgb: 0xD9C9F5)
            y = 84
        }

        private func finishPage() {
            stroke(left, 800, right, 800, InsuranceDocs.line, 0.6)
            drawText(String(InsuranceDocs.foot.prefix(120)), x: left, baseline: 813, size: 7, bold: false, rgb: InsuranceDocs.muted)
            drawText("Page \(pageNo)", x: right - 40, baseline: 813, size: 7.5, bold: false, rgb: InsuranceDocs.muted)
        }

        func room(_ hh: CGFloat) { if y + hh > 785 { newPage() } }

        @discardableResult
        func text(_ text: String, size: CGFloat = 10, bold: Bool = false, rgb: UInt32 = InsuranceDocs.ink, x: CGFloat? = nil, width: CGFloat? = nil) -> CGFloat {
            let xx: CGFloat = x ?? left
            let ww: CGFloat = width ?? cw
            let hh = layoutHeight(text, size, bold, ww)
            room(hh + 2)
            drawLayout(text, size, bold, rgb, x: xx, y: y, width: ww, height: hh)
            y += hh + 2
            return hh
        }

        func h1(_ t: String, _ sub: String? = nil) {
            text(t, size: 20, bold: true, rgb: InsuranceDocs.navy)
            if let sub = sub { text(sub, size: 10, bold: false, rgb: InsuranceDocs.muted) }
            y += 8
        }

        func h2(_ t: String) {
            room(50)
            y += 6
            text(t, size: 11.5, bold: true, rgb: InsuranceDocs.navy)
            stroke(left, y, right, y, InsuranceDocs.accent, 1)
            y += 8
        }

        func banner(_ t: String, _ rgb: UInt32 = InsuranceDocs.accent) {
            room(40)
            fill(CGRect(x: left, y: y, width: cw, height: 28), rgb, radius: 6)
            drawText(String(t.prefix(95)), x: left + 12, baseline: y + 18, size: 11, bold: true, rgb: 0xFFFFFF)
            y += 40
        }

        func kv(_ rows: [KV?]) {
            for row in rows {
                guard let pair = row else { continue }
                let lv = layoutHeight(pair.1, 10, true, cw - 160)
                room(lv + 4)
                drawText(pair.0, x: left, baseline: y + 10, size: 10, bold: false, rgb: InsuranceDocs.muted)
                drawLayout(pair.1, 10, true, InsuranceDocs.ink, x: left + 160, y: y, width: cw - 160, height: lv)
                y += max(lv, 13) + 4
            }
            y += 2
        }

        func bullets(_ items: [String]) {
            for item in items { text("\u{2022}  \(item)", size: 10, bold: false, rgb: InsuranceDocs.ink, x: left + 4, width: cw - 8) }
        }

        func para(_ t: String, _ size: CGFloat = 10) {
            text(t, size: size, bold: false, rgb: 0x2A3547)
            y += 4
        }

        func table(_ rows: [Row?], _ money: (Double) -> String) {
            for row in rows {
                guard let r = row else { continue }
                room(20)
                let total = r.style == "total"
                let rgb: UInt32 = r.style == "good" ? InsuranceDocs.green : InsuranceDocs.ink
                let bold = r.style == "sub" || total
                if total { fill(CGRect(x: left, y: y - 2, width: cw, height: 18), 0xF4E8FA) }
                let size: CGFloat = total ? 11 : 10
                drawText(String(r.label.prefix(70)), x: left + 6, baseline: y + 11, size: size, bold: bold, rgb: rgb)
                let amt = money(r.amount)
                let aw = measure(amt, size: size, bold: bold)
                drawText(amt, x: right - 6 - aw, baseline: y + 11, size: size, bold: bold, rgb: rgb)
                y += 18
            }
            y += 4
        }

        func grid(_ head: [String], _ rows: [[String]], _ widths: [CGFloat]) {
            room(24)
            var x = left
            for (i, hd) in head.enumerated() {
                drawText(hd, x: x + 4, baseline: y + 10, size: 9, bold: true, rgb: InsuranceDocs.muted)
                x += widths[i]
            }
            y += 16
            for r in rows {
                room(18)
                var xx = left
                for (i, c) in r.enumerated() {
                    drawText(c, x: xx + 4, baseline: y + 10, size: 9.5)
                    xx += widths[i]
                }
                y += 15
            }
            y += 4
        }

        func save(to url: URL) {
            finishPage()
            UIGraphicsEndPDFContext()
            try? data.write(to: url, options: .atomic)
        }
    }

    private static let bizCover: [String: String] = [
        "pl": "Legal liability for injury to third parties or damage to their property arising from your business activities.",
        "pi": "Claims for financial loss caused by errors, omissions or negligence in your professional advice or work.",
        "cyber": "Costs of a data breach or cyber attack: investigation, notification, data restoration and third-party claims.",
        "el": "Your legal liability for injury or illness suffered by employees in the course of their work.",
        "product": "Liability for injury or damage caused by products you manufacture, supply or sell.",
        "do": "Personal liability of directors and officers for alleged wrongful acts in managing the business.",
        "legal": "Legal costs for contract, employment, tax and regulatory disputes.",
        "contents": "Loss of or damage to stock, tools and equipment from insured events (fire, theft, flood).",
        "property": "Loss of or damage to your premises contents, fixtures and fittings from insured events.",
        "building": "Damage to the building structure from fire, flood, storm, subsidence and similar perils.",
        "machinery": "Sudden breakdown of machinery and plant, including repair or replacement.",
        "allrisk": "Accidental loss or damage to portable assets (laptops, tools, devices) anywhere in the territory.",
        "bi": "Loss of gross profit and increased costs of working following an insured damage event.",
        "git": "Loss of or damage to your goods while in transit by road.",
        "fleet": "Motor cover for company cars, vans and trucks, including third-party liability.",
        "ghealth": "Medical expenses for your employees under a group health scheme.",
        "gpa": "Lump-sum benefits for employees in the event of accidental death or disability.",
        "fidelity": "Direct financial loss caused by fraud or dishonesty of your employees.",
        "keyperson": "Financial protection if a critical director or employee dies or becomes seriously ill.",
    ]

    // MARK: shared content builders

    private static func bizBreakdown(_ d: Pdf, _ pr: PriceResult) {
        var rows: [Row?] = []
        for l in pr.lines { rows.append(Row(label: l.label, amount: l.annual)) }
        if pr.lines.count > 1 { rows.append(Row(label: "Subtotal", amount: pr.subtotal, style: "sub")) }
        if pr.multiDiscount > 0 {
            rows.append(Row(label: "Multi-cover discount (-\(pr.multiCoverDiscountPct)%)", amount: -pr.multiDiscount, style: "good"))
        }
        if pr.ncdDiscount > 0 { rows.append(Row(label: "No-claims discount (-\(pr.ncdPct)%)", amount: -pr.ncdDiscount, style: "good")) }
        if pr.loading > 0 { rows.append(Row(label: "Claims loading (+\(pr.claimsLoadingPct)%)", amount: pr.loading)) }
        if let promo = pr.promo {
            rows.append(Row(label: "Promo \(promo.code) (-\(promo.pct)%)", amount: -pr.promoDiscount, style: "good"))
        }
        rows.append(Row(label: "Premium", amount: pr.net, style: "sub"))
        rows.append(Row(label: "Insurance Premium Tax (\(pr.iptRate)%)", amount: pr.ipt))
        rows.append(Row(label: "Admin fee", amount: pr.adminFee))
        rows.append(Row(label: "Total for the year", amount: pr.annual, style: "total"))
        d.table(rows, { gbp($0) })
    }

    private static func bizRisk(_ i: QuoteInput, _ pr: PriceResult) -> [KV?] {
        var rows: [KV?] = []
        rows.append(("Industry", InsuranceEngine.INDUSTRY[i.industry]?.label ?? i.industry))
        rows.append(("Annual turnover", InsuranceStore.gbp(i.turnover)))
        rows.append(("Employees", String(i.employees)))
        rows.append(("Region", InsuranceEngine.REGION[i.region]?.label ?? i.region))
        rows.append(("Cover level", pr.levelLabel))
        if pr.limitApplies { rows.append(("Liability limit", "\u{00A3}\(i.limit) million")) }
        rows.append(("Excess", "\u{00A3}\(i.excess)"))
        if i.covers.contains(where: { InsuranceEngine.COVER[$0]?.sumField == "sumInsured" }) {
            rows.append(("Sum insured (property/equipment/goods)", InsuranceStore.gbp(i.sumInsured)))
        }
        if i.covers.contains("building") { rows.append(("Buildings rebuild value", InsuranceStore.gbp(i.buildingValue))) }
        if i.covers.contains(where: { InsuranceEngine.COVER[$0]?.sumField == "assetValue" }) {
            rows.append(("Machinery / asset value", InsuranceStore.gbp(i.assetValue)))
        }
        if i.covers.contains("fleet") { rows.append(("Vehicles in fleet", String(i.fleetSize))) }
        rows.append(("Premises security", InsuranceEngine.SECURITY[i.security]?.label ?? i.security))
        return rows
    }

    private static func motorBreakdown(_ d: Pdf, _ pr: MotorPricing) {
        var rows: [Row?] = []
        for c in pr.covers { rows.append(Row(label: c.label + (c.mandated ? " (mandated)" : ""), amount: Double(c.amount))) }
        for x in pr.discounts { rows.append(Row(label: x.label, amount: Double(x.amount), style: "good")) }
        for a in pr.selectedAddons { rows.append(Row(label: "Add-on: \(a.label)", amount: Double(a.amount))) }
        rows.append(Row(label: "Premium before tax", amount: Double(pr.subtotal), style: "sub"))
        rows.append(Row(label: "GST (18%)", amount: Double(pr.gst)))
        rows.append(Row(label: "Total payable", amount: Double(pr.total), style: "total"))
        d.table(rows, { inr($0) })
        if pr.schedule.count > 1 {
            d.h2("Year-by-year schedule")
            var grid: [[String]] = []
            for s in pr.schedule {
                grid.append([
                    String(s.year), inr(s.idv),
                    pr.plan == "tp" ? "-" : inr(s.od),
                    pr.plan == "od" ? "-" : inr(s.tp),
                    inr(s.addons),
                ])
            }
            d.grid(["Year", "IDV", "Own damage", "Third party", "Add-ons"], grid, [60, 110, 110, 110, 105])
            d.para("IDV reduces by 10% in each year of a multi-year policy.", 8.5)
        }
    }

    private static func motorVehicleRows(_ v: MotorVehicle, _ s: MotorSelection, _ pr: MotorPricing) -> [KV?] {
        var rows: [KV?] = []
        rows.append(("Vehicle", "\(v.make) \(v.model) (\(MotorEngine.FUELS[v.fuel] ?? v.fuel), \(v.cc) cc)"))
        rows.append(("Registration no.", v.regNo))
        rows.append(("Registered", v.regMonth))
        rows.append(("Registered in", pr.regionLabel))
        rows.append(("Plan", "\(pr.planLabel) - \(s.tenure) year\(s.tenure > 1 ? "s" : "")"))
        if s.plan != "tp" {
            rows.append(("Insured Declared Value (IDV)", inr(s.idv)))
            rows.append(("Compulsory deductible", inr(pr.compulsoryDeductible)))
        }
        if s.plan != "tp" && s.ncb > 0 { rows.append(("No-claims bonus", "\(s.ncb)%")) }
        if s.plan != "tp" && s.volDeductible > 0 { rows.append(("Voluntary deductible", inr(s.volDeductible))) }
        return rows
    }

    // MARK: public API

    static func businessQuote(_ q: InsQuote, _ pr: PriceResult, _ partnerName: String?) -> URL {
        let d = Pdf(title: "Quotation \(q.reference)")
        d.h1("Insurance Quotation", "Business insurance")
        d.banner("Quote reference \(q.reference)   -   valid until \(date(q.validUntil))")
        d.h2("Prepared for")
        var who: [KV?] = [("Name", q.name), ("Email", q.email)]
        if let p = partnerName { who.append(("Arranged by", p)) }
        d.kv(who)
        d.h2("Your business & risk details")
        d.kv(bizRisk(q.input, pr))
        d.h2("Coverage and premium")
        bizBreakdown(d, pr)
        d.h2("Ways to pay")
        d.kv([
            ("Annually", gbp(pr.annual)),
            ("Monthly", "\(gbp(pr.monthly)) x 12 (total \(gbp(pr.monthlyTotal)) incl. 8% instalment charge)"),
        ])
        d.para("This quotation is not a binding offer. Cover starts only once your application is accepted and payment is made. Your premium may change after we review your claims history.")
        return write(d, "Quote-\(q.reference)")
    }

    static func motorQuote(_ q: MotorQuote, _ partnerName: String?) -> URL {
        let pr = q.pricing
        let d = Pdf(title: "Quotation \(q.reference)")
        d.h1("Insurance Quotation", "Motor insurance")
        d.banner("Quote reference \(q.reference)   -   valid until \(date(q.validUntil))")
        d.h2("Prepared for")
        var who: [KV?] = [("Name", q.name), ("Email", q.email), ("Mobile", q.phone)]
        if let p = partnerName { who.append(("Arranged by", p)) }
        d.kv(who)
        d.h2("Vehicle & plan")
        d.kv(motorVehicleRows(q.vehicle, q.sel, pr))
        d.h2("Coverage and premium")
        motorBreakdown(d, pr)
        if !pr.mandated.isEmpty {
            d.h2("Mandatory requirements")
            d.bullets(pr.mandated.map { "\($0.label) - \($0.reason)" })
        }
        d.para("This quotation is based on the information you provided and is valid for 15 days. The price may change if any details are incorrect. Compulsory deductible and policy exclusions apply. Approximate cost: \(inr(pr.perYear)) per year.")
        return write(d, "Quote-\(q.reference)")
    }

    static func businessPolicy(_ p: InsPolicy, _ pr: PriceResult, _ state: String, _ kind: String) -> URL {
        let d = Pdf(title: policyTitle(kind, p.policyNumber))
        let docs: [String] = ["certificate", "schedule", "wording", "invoice"].filter { kind == "pack" || $0 == kind }
        for (i, k) in docs.enumerated() {
            if i > 0 { d.newPage() }
            switch k {
            case "certificate":
                d.h1("Certificate of Insurance", "Business insurance")
                d.banner("Policy \(p.policyNumber)   -   \(stateBanner(state, p.startDate))", state == "cancelled" ? red : accent)
                d.h2("The insured")
                d.kv([
                    ("Policyholder", p.name), ("Trading name", p.tradingName), ("Business address", p.address),
                    ("Period of insurance", "\(date(p.startDate)) to \(date(p.endDate))"),
                ])
                d.h2("Cover included")
                d.bullets(pr.lines.map { $0.label })
                d.y += 6
                d.para("Issued on \(date(p.issuedAt)) by Expleo Test Insurance. This certificate is evidence that the insurance described in the policy schedule is in force for the period shown.")
                if let r = p.refund {
                    d.para("Cancelled. Refund of \(gbp(r.amount)) \(r.freeLook ? "(free-look period, no fee)" : "(pro-rata, less \(gbp(r.fee)) fee)").")
                }
            case "schedule":
                d.h1("Policy Schedule", "Policy \(p.policyNumber)")
                d.h2("Policy details")
                d.kv([
                    ("Policy number", p.policyNumber), ("Quote reference", p.quoteReference), ("Issued", date(p.issuedAt)),
                    ("Period", "\(date(p.startDate)) to \(date(p.endDate))"),
                    ("Payment", "\(p.paymentFrequency == "annual" ? "Annual" : "Monthly") - \(gbp(p.amountPaid))"),
                    ("Card", "ending \(p.cardLast4)"),
                ])
                d.h2("Risk details")
                d.kv(bizRisk(p.input, pr))
                d.h2("Coverage and premium")
                bizBreakdown(d, pr)
            case "wording":
                d.h1("Policy Wording", "Summary of cover, conditions and exclusions")
                d.para("Please read this document together with your policy schedule. It summarises what is and is not covered. (Demonstration wording - not a legal contract.)")
                d.h2("What is covered")
                for l in pr.lines { d.bullets(["\(l.label): \(bizCover[l.code] ?? "")"]) }
                d.h2("General exclusions")
                d.bullets([
                    "Deliberate or criminal acts by the insured.",
                    "War, terrorism, nuclear and radioactive contamination (unless stated).",
                    "Wear and tear, gradual deterioration and inherent defects.",
                    "Fines, penalties and punitive damages.",
                    "Losses that were known or reasonably foreseeable before the policy start date.",
                ])
                d.h2("Making a claim")
                d.bullets([
                    "Notify us as soon as reasonably possible using Make a claim.",
                    "Take reasonable steps to prevent further loss.",
                    "Do not admit liability or negotiate a settlement without our consent.",
                    "Keep all damaged items and evidence until we have inspected them.",
                ])
                d.h2("Cancellation")
                d.para("You may cancel at any time. Within 15 days of issue (free-look) or before the start date you receive a full refund of the amount paid. After that the refund is pro-rata for the unexpired period, less a \u{00A3}25 fee.")
                d.h2("Complaints")
                d.para("If you are unhappy with our service, contact us and we will respond within 5 working days.")
            default: // invoice
                d.h1("Invoice & Receipt")
                d.banner("Receipt for policy \(p.policyNumber)", navy)
                d.kv([
                    ("Billed to", p.name), ("Email", p.email), ("Invoice date", date(p.issuedAt)),
                    ("Policy period", "\(date(p.startDate)) to \(date(p.endDate))"), ("Payment method", "Card ending \(p.cardLast4)"),
                ])
                d.h2("Charges")
                let paidLabel = p.paymentFrequency == "annual" ? "Paid today (annual)" : "Paid today (first of 12 instalments)"
                d.table([
                    Row(label: "Insurance premium", amount: pr.net),
                    Row(label: "Insurance Premium Tax (\(pr.iptRate)%)", amount: pr.ipt),
                    Row(label: "Admin fee", amount: pr.adminFee),
                    Row(label: "Total for the year", amount: pr.annual, style: "sub"),
                    Row(label: paidLabel, amount: p.amountPaid, style: "total"),
                ], { gbp($0) })
                if let r = p.refund {
                    d.h2("Cancellation refund")
                    d.table([Row(label: "Refund to card", amount: r.amount, style: "total")], { gbp($0) })
                }
                d.para("Thank you for choosing Expleo Test Insurance. This is a demonstration receipt \u{2013} no payment was taken.")
            }
        }
        return write(d, "\(fileStem(kind))-\(p.policyNumber)")
    }

    static func motorPolicy(_ p: MotorPolicy, _ state: String, _ kind: String) -> URL {
        let pr = p.pricing
        let s = p.sel
        let d = Pdf(title: policyTitle(kind, p.policyNumber))
        let docs: [String] = ["certificate", "schedule", "wording", "invoice"].filter { kind == "pack" || $0 == kind }
        for (i, k) in docs.enumerated() {
            if i > 0 { d.newPage() }
            switch k {
            case "certificate":
                d.h1("Certificate of Insurance", "Motor insurance")
                d.banner("Policy \(p.policyNumber)   -   \(stateBanner(state, p.startDate))", state == "cancelled" ? red : accent)
                d.h2("The insured")
                d.kv([
                    ("Policyholder", p.name), ("Address", p.address),
                    ("Period of insurance", "\(date(p.startDate)) to \(date(p.endDate))"),
                ])
                d.h2("Insured vehicle")
                var vrows: [KV?] = motorVehicleRows(p.vehicle, s, pr)
                vrows.append(("Engine no.", p.engineNo))
                vrows.append(("Chassis no.", p.chassisNo))
                d.kv(vrows)
                d.h2("Cover included")
                var cover: [String] = pr.covers.map { $0.label }
                for a in pr.selectedAddons { cover.append("\(a.label) (add-on)") }
                d.bullets(cover)
                d.y += 6
                d.para("Issued on \(date(p.issuedAt)) by Expleo Test Insurance. This certificate is evidence that the insurance described in the policy schedule is in force for the period shown, as required for vehicles used on public roads.")
                if let r = p.refund {
                    d.para("Cancelled. Refund of \(inr(r.amount)) \(r.freeLook ? "(free-look period, no fee)" : "(pro-rata, less \(inr(r.fee)) fee)").")
                }
            case "schedule":
                d.h1("Policy Schedule", "Policy \(p.policyNumber)")
                d.h2("Policy details")
                d.kv([
                    ("Policy number", p.policyNumber), ("Quote reference", p.quoteReference), ("Issued", date(p.issuedAt)),
                    ("Period", "\(date(p.startDate)) to \(date(p.endDate))"),
                    ("Payment", "Single payment of \(inr(p.amountPaid))"), ("Card", "ending \(p.cardLast4)"),
                ])
                d.h2("Vehicle & plan")
                var vrows: [KV?] = motorVehicleRows(p.vehicle, s, pr)
                vrows.append(("Engine no.", p.engineNo))
                vrows.append(("Chassis no.", p.chassisNo))
                d.kv(vrows)
                d.h2("Nominee & declarations")
                var decl: [KV?] = []
                if let nominee = p.nomineeName {
                    decl.append(("Nominee (owner-driver PA)", "\(nominee) (\(p.nomineeRelation ?? "null"))"))
                } else {
                    decl.append(("Owner-driver PA", "Opted out - holds another policy"))
                }
                if let prev = p.prevInsurer { decl.append(("Previous insurer", prev)) }
                if let tp = p.tpPolicyNo { decl.append(("Existing third-party policy", "\(tp) (valid to \(date(p.tpExpiry)))")) }
                d.kv(decl)
                d.h2("Coverage and premium")
                motorBreakdown(d, pr)
            case "wording":
                d.h1("Policy Wording", "Summary of cover, conditions and exclusions")
                d.para("Please read this document together with your policy schedule. It summarises what is and is not covered. (Demonstration wording - not a legal contract.)")
                d.h2("What is covered")
                if s.plan != "tp" {
                    d.bullets([
                        "Own damage: accidental damage, fire and explosion, theft, natural calamities (flood, storm, earthquake), man-made calamities (riot, strike, terrorism) and damage in transit.",
                        "Compulsory deductible of \(inr(pr.compulsoryDeductible)) applies to each own-damage claim.",
                    ])
                }
                if s.plan != "od" {
                    var tpItems: [String] = ["Third-party liability: death or bodily injury to a third party (unlimited) and third-party property damage up to \u{20B9}7,50,000."]
                    if !s.ownerPaOptOut {
                        tpItems.append("Owner-driver personal accident: \u{20B9}15,00,000 for accidental death or permanent disability of the owner-driver.")
                    }
                    d.bullets(tpItems)
                }
                for a in pr.selectedAddons { d.bullets(["\(a.label) (add-on)"]) }
                d.h2("General exclusions")
                d.bullets([
                    "Driving without a valid licence or under the influence of alcohol or drugs.",
                    "Use of the vehicle for racing, speed testing or any purpose not stated.",
                    "Wear and tear, mechanical or electrical breakdown, and depreciation (unless Zero depreciation is purchased).",
                    "Consequential loss, and loss while the vehicle is outside India.",
                    "Any claim where the vehicle has no valid PUC certificate where one is required (demo rule).",
                ])
                d.h2("Making a claim")
                d.bullets([
                    "Report the incident to us as soon as possible, and to the police for theft, major accident or third-party injury.",
                    "Do not admit liability or settle with third parties without our consent.",
                    "Have your policy number, registration number and photographs ready.",
                ])
                d.h2("Cancellation")
                d.para("You may cancel at any time. Within 15 days of issue (free-look) or before the start date you receive a full refund. After that the refund is pro-rata for the unexpired period, less a \u{20B9}250 fee. No refund is due after a paid claim.")
                d.h2("Complaints")
                d.para("If you are unhappy with our service, contact us and we will respond within 5 working days.")
            default: // invoice
                d.h1("Tax Invoice & Receipt")
                d.banner("Receipt for policy \(p.policyNumber)", navy)
                d.kv([
                    ("Billed to", p.name), ("Email", p.email), ("Invoice date", date(p.issuedAt)),
                    ("Policy period", "\(date(p.startDate)) to \(date(p.endDate))"), ("Payment method", "Card ending \(p.cardLast4)"),
                ])
                d.h2("Charges")
                var rows: [Row?] = [
                    Row(label: "Own damage premium (net of discounts)", amount: Double(pr.odTotal)),
                    Row(label: "Third-party premium", amount: Double(pr.tpTotal)),
                ]
                if pr.addonsTotal > 0 { rows.append(Row(label: "Add-ons", amount: Double(pr.addonsTotal))) }
                rows.append(Row(label: "Taxable value", amount: Double(pr.subtotal), style: "sub"))
                rows.append(Row(label: "GST @ 18%", amount: Double(pr.gst)))
                rows.append(Row(label: "Total paid", amount: Double(pr.total), style: "total"))
                d.table(rows, { inr($0) })
                if let r = p.refund {
                    d.h2("Cancellation refund")
                    d.table([Row(label: "Refund to card", amount: r.amount, style: "total")], { inr($0) })
                }
                d.para("Thank you for choosing Expleo Test Insurance. This is a demonstration receipt \u{2013} no payment was taken.")
            }
        }
        return write(d, "\(fileStem(kind))-\(p.policyNumber)")
    }

    // MARK: helpers

    private static func policyTitle(_ kind: String, _ policyNumber: String) -> String {
        if kind == "pack" { return "Policy documents \(policyNumber)" }
        let name: String = KINDS.first(where: { $0.first == kind })?.second ?? kind
        return "\(name) \(policyNumber)"
    }

    private static func fileStem(_ kind: String) -> String {
        if kind == "pack" { return "Policy-documents" }
        guard let first = kind.first else { return kind }
        return String(first).uppercased() + kind.dropFirst()
    }

    private static func stateBanner(_ state: String, _ start: String) -> String {
        switch state {
        case "cancelled": return "CANCELLED"
        case "upcoming": return "starts \(date(start))"
        default: return state.uppercased()
        }
    }

    private static func write(_ d: Pdf, _ name: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("insurance_docs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(safeFileName(name) + ".pdf")
        d.save(to: url)
        return url
    }
}
