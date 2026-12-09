import XCTest
@testable import ExpleoTestBank

/// Expected values come from running the original Node implementation (server/pricing.js). Date-independent cases only.
/// Port of Android InsuranceParityTest.kt.
final class InsuranceParityTests: XCTestCase {
    private func biz(_ f: QuoteFormData, file: StaticString = #filePath, line: UInt = #line) -> PriceResult {
        let parsed: ParsedQuote = InsuranceEngine.parse(f)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)", file: file, line: line)
        return InsuranceEngine.calculate(parsed.input)
    }

    func testBusinessSeed() {
        var f = QuoteFormData()
        f.industry = "tech"
        f.turnover = "450000"
        f.employees = "6"
        f.covers = ["pl", "cyber", "contents"]
        let r: PriceResult = biz(f)
        XCTAssertEqual(r.annual, 448.59, accuracy: 0.0)
        XCTAssertEqual(r.monthly, 40.37, accuracy: 0.0)
        XCTAssertEqual(r.net, 378.21, accuracy: 0.0)
        XCTAssertEqual(r.ipt, 45.38, accuracy: 0.0)
    }

    func testBusinessUpgraded() {
        var f = QuoteFormData()
        f.industry = "retail"
        f.turnover = "900000"
        f.employees = "10"
        f.covers = ["pl", "fleet", "building", "machinery", "ghealth", "gpa", "keyperson"]
        f.limit = "5"
        f.excess = "500"
        f.region = "london"
        f.security = "monitored"
        f.ncdYears = "3"
        f.level = "premium"
        f.fleetSize = "3"
        f.buildingValue = "400000"
        f.assetValue = "60000"
        f.promo = "EXPLEO15"
        let r: PriceResult = biz(f)
        XCTAssertEqual(r.annual, 3361.16, accuracy: 0.0)
        XCTAssertEqual(r.monthly, 302.5, accuracy: 0.0)
        XCTAssertEqual(r.net, 2978.72, accuracy: 0.0)
        XCTAssertEqual(r.ipt, 357.45, accuracy: 0.0)
        XCTAssertEqual(r.options.map { $0.annual }, [3255.85, 3293.46, 3361.16])

        var g = QuoteFormData()
        g.industry = "health"
        g.turnover = "120000"
        g.employees = "2"
        g.covers = ["el", "fidelity", "allrisk", "git", "legal"]
        g.level = "essential"
        g.assetValue = "20000"
        g.sumInsured = "30000"
        let e: PriceResult = biz(g)
        XCTAssertEqual(e.annual, 416.91, accuracy: 0.0)
        XCTAssertEqual(e.options.map { $0.annual }, [395.55, 416.91, 455.36])
    }

    func testBusinessValidation() {
        var f = QuoteFormData()
        f.industry = "tech"
        f.turnover = "5000"
        f.employees = "1"
        f.covers = ["ghealth"]
        let p: ParsedQuote = InsuranceEngine.parse(f)
        XCTAssertEqual(p.errors["covers"], "Group health needs at least 3 employees.")
    }
}
