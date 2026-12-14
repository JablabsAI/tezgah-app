import XCTest
import TezgahCore

final class QuoteMessageTests: XCTestCase {
    private func sampleMessage(approximate: Bool) -> QuoteMessage {
        let item = CatalogItem(id: "calisco-6666", brand: "Calisco", name: "Viora", code: "6666", material: "kuvars", texture: "calisco-6666.jpg")
        let measurement = CounterMeasurement(area: 1.44, edgeLengths: [1.2, 1.2, 1.2, 1.2])
        let estimate = Pricing.estimate(area: 1.44, unitPrice: 8350, currency: "TRY")
        return QuoteMessage(companyName: "Örnek Firma", item: item, measurement: measurement, estimate: estimate, isApproximate: approximate)
    }

    // MARK: Encoding

    func testPercentEncodingUTF8() {
        XCTAssertEqual(QuoteMessage.percentEncode("Merhaba dünya\nm²"), "Merhaba%20d%C3%BCnya%0Am%C2%B2")
        XCTAssertEqual(QuoteMessage.percentEncode("ğüşıöç İ"), "%C4%9F%C3%BC%C5%9F%C4%B1%C3%B6%C3%A7%20%C4%B0")
    }

    func testPercentEncodingKeepsOnlyUnreserved() {
        XCTAssertEqual(QuoteMessage.percentEncode("aZ09-._~"), "aZ09-._~")
        XCTAssertEqual(QuoteMessage.percentEncode("+&=?/#,:"), "%2B%26%3D%3F%2F%23%2C%3A")
    }

    // MARK: Phone

    func testPhoneNormalization() {
        XCTAssertEqual(QuoteMessage.normalizedPhone("+90 (555) 123 45 67"), "905551234567")
        XCTAssertEqual(QuoteMessage.normalizedPhone("0090 555 1234567"), "905551234567")
        XCTAssertEqual(QuoteMessage.normalizedPhone("905551234567"), "905551234567")
        XCTAssertEqual(QuoteMessage.normalizedPhone("yok"), "")
    }

    // MARK: URL

    func testWhatsAppURL() {
        let url = QuoteMessage.whatsappURL(phone: "+90 555 123 45 67", text: "Merhaba dünya")
        XCTAssertEqual(url?.absoluteString, "https://wa.me/905551234567?text=Merhaba%20d%C3%BCnya")
        XCTAssertNil(QuoteMessage.whatsappURL(phone: "abc", text: "x"))
    }

    func testMessageURLRoundTrip() throws {
        let message = sampleMessage(approximate: true)
        let url = try XCTUnwrap(message.whatsappURL(phone: "905551234567"))
        XCTAssertTrue(url.absoluteString.hasPrefix("https://wa.me/905551234567?text=Merhaba%20%C3%96rnek%20Firma%2C%0A"))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "wa.me")
        XCTAssertEqual(components.path, "/905551234567")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "text" })?.value, message.text)
    }

    // MARK: Text

    func testMessageText() {
        let expected = [
            "Merhaba Örnek Firma,",
            "Uygulamada ölçtüğüm tezgah için teklif almak istiyorum.",
            "",
            "Taş: Calisco Viora (6666)",
            "Kenarlar: 1,20 m / 1,20 m / 1,20 m / 1,20 m",
            "Alan: 1,44 m² (yaklaşık)",
            "Tahmini fiyat: 12.024 TL (8.350 TL/m²)",
            "",
            "AR ile ölçülmüştür, kesin ölçü için keşif gerekir.",
        ].joined(separator: "\n")
        XCTAssertEqual(sampleMessage(approximate: true).text, expected)
    }

    func testMessageWithoutApproximateTag() {
        let text = sampleMessage(approximate: false).text
        XCTAssertTrue(text.contains("Alan: 1,44 m²\n"))
        XCTAssertFalse(text.contains("yaklaşık"))
    }

    func testMessageWithoutStone() {
        let message = QuoteMessage(
            companyName: "",
            item: nil,
            measurement: CounterMeasurement(area: 1, edgeLengths: [1, 1, 1, 1]),
            estimate: Pricing.estimate(area: 1, unitPrice: 100, currency: "EUR"),
            isApproximate: false
        )
        XCTAssertTrue(message.text.hasPrefix("Merhaba,\n"))
        XCTAssertTrue(message.text.contains("Taş: Seçilmedi"))
        XCTAssertTrue(message.text.contains("Tahmini fiyat: 100 EUR (100 EUR/m²)"))
    }
}
