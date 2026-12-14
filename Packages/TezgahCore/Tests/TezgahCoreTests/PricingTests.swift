import XCTest
import TezgahCore

final class PricingTests: XCTestCase {
    private let brand = BrandConfig(
        companyName: "Örnek Firma",
        logo: "logo.png",
        primaryColor: "#9C6B43",
        whatsappNumber: "905551234567",
        currency: "TRY",
        defaultPricePerM2: 8350
    )

    // MARK: Number formats

    func testGroupedThousands() {
        XCTAssertEqual(TurkishFormat.grouped(0), "0")
        XCTAssertEqual(TurkishFormat.grouped(999), "999")
        XCTAssertEqual(TurkishFormat.grouped(1000), "1.000")
        XCTAssertEqual(TurkishFormat.grouped(12500), "12.500")
        XCTAssertEqual(TurkishFormat.grouped(1_234_567), "1.234.567")
        XCTAssertEqual(TurkishFormat.grouped(-12500), "-12.500")
    }

    func testDecimal() {
        XCTAssertEqual(TurkishFormat.decimal(2.4, fractionDigits: 2), "2,40")
        XCTAssertEqual(TurkishFormat.decimal(12500.5, fractionDigits: 1), "12.500,5")
        XCTAssertEqual(TurkishFormat.decimal(1234.5678, fractionDigits: 2), "1.234,57")
        XCTAssertEqual(TurkishFormat.decimal(0.6, fractionDigits: 2), "0,60")
        XCTAssertEqual(TurkishFormat.decimal(-1.5, fractionDigits: 0), "-2")
        XCTAssertEqual(TurkishFormat.decimal(.nan, fractionDigits: 2), "0,00")
        XCTAssertEqual(TurkishFormat.meters(2.4), "2,40 m")
        XCTAssertEqual(TurkishFormat.squareMeters(1.44), "1,44 m²")
    }

    func testMoneyFormat() {
        XCTAssertEqual(TurkishFormat.money(12024, currency: "TRY"), "12.024 TL")
        XCTAssertEqual(TurkishFormat.money(12023.6, currency: "try"), "12.024 TL")
        XCTAssertEqual(TurkishFormat.money(950, currency: "EUR"), "950 EUR")
        XCTAssertEqual(TurkishFormat.currencyUnit(" usd "), "USD")
    }

    // MARK: Pricing

    func testAreaTimesPrice() {
        // 1.4449 m² is shown as 1,44 m² and priced as 1.44 x 8350 = 12024.
        let e = Pricing.estimate(area: 1.4449, unitPrice: 8350, currency: "TRY")
        XCTAssertEqual(e.area, 1.44, accuracy: 1e-9)
        XCTAssertEqual(e.total, 12024)
        XCTAssertEqual(e.formattedTotal, "12.024 TL")
        XCTAssertEqual(e.formattedUnitPrice, "8.350 TL/m²")
        XCTAssertEqual(e.formattedArea, "1,44 m²")
    }

    func testRoundedArea() {
        XCTAssertEqual(Pricing.roundedArea(2.035), 2.04, accuracy: 1e-9)
        XCTAssertEqual(Pricing.roundedArea(3.4799), 3.48, accuracy: 1e-9)
        XCTAssertEqual(Pricing.estimate(area: -1, unitPrice: 8350, currency: "TRY").total, 0)
    }

    func testUnitPriceFallsBackToBrandDefault() {
        let own = CatalogItem(id: "a", brand: "B", name: "N", texture: "a.jpg", pricePerM2: 9000)
        let none = CatalogItem(id: "b", brand: "B", name: "N", texture: "b.jpg")
        let zero = CatalogItem(id: "c", brand: "B", name: "N", texture: "c.jpg", pricePerM2: 0)
        XCTAssertEqual(Pricing.unitPrice(for: own, brand: brand), 9000)
        XCTAssertEqual(Pricing.unitPrice(for: none, brand: brand), 8350)
        XCTAssertEqual(Pricing.unitPrice(for: zero, brand: brand), 8350)
        XCTAssertEqual(Pricing.unitPrice(for: nil, brand: brand), 8350)
    }

    func testEstimateFromMeasurement() {
        let m = CounterMeasurement(polygon: [Point2(0, 0), Point2(2, 0), Point2(2, 0.6), Point2(0, 0.6)])
        let e = Pricing.estimate(measurement: m, item: nil, brand: brand)
        XCTAssertEqual(e.area, 1.2, accuracy: 1e-9)
        XCTAssertEqual(e.total, 10020) // 1.20 x 8350
        XCTAssertEqual(e.currency, "TRY")
    }
}
