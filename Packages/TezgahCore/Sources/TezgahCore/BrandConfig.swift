import Foundation

/// White-label company settings, `Resources/Brand/BrandConfig.json` (snake_case keys).
public struct BrandConfig: Codable, Equatable {
    /// Company name shown in the app and in the WhatsApp message.
    public var companyName: String
    /// Logo file name inside `Resources/Brand/` (e.g. "logo.png").
    public var logo: String
    /// Accent color, "#RRGGBB".
    public var primaryColor: String
    /// WhatsApp number in international format, digits only (e.g. "905xxxxxxxxx").
    public var whatsappNumber: String
    /// ISO 4217 currency code, e.g. "TRY".
    public var currency: String
    /// Price per m² for products without their own `price_per_m2`.
    public var defaultPricePerM2: Double

    enum CodingKeys: String, CodingKey {
        case companyName = "company_name"
        case logo
        case primaryColor = "primary_color"
        case whatsappNumber = "whatsapp_number"
        case currency
        case defaultPricePerM2 = "default_price_per_m2"
    }

    public init(
        companyName: String,
        logo: String,
        primaryColor: String,
        whatsappNumber: String,
        currency: String,
        defaultPricePerM2: Double
    ) {
        self.companyName = companyName
        self.logo = logo
        self.primaryColor = primaryColor
        self.whatsappNumber = whatsappNumber
        self.currency = currency
        self.defaultPricePerM2 = defaultPricePerM2
    }

    public static func decode(from data: Data) throws -> BrandConfig {
        try JSONDecoder().decode(BrandConfig.self, from: data)
    }

    /// WhatsApp number, digits only (leading "+" / "00" removed).
    public var normalizedWhatsAppNumber: String {
        QuoteMessage.normalizedPhone(whatsappNumber)
    }

    /// True for an unset / placeholder number: country code followed only by zeros (or too short).
    public var hasPlaceholderWhatsAppNumber: Bool {
        let digits = normalizedWhatsAppNumber
        guard digits.count >= 8 else { return true }
        return digits.dropFirst(2).allSatisfy { $0 == "0" }
    }

    /// Problems worth showing to the integrator (empty = OK).
    public var validationIssues: [String] {
        var issues: [String] = []
        if companyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { issues.append("company_name") }
        if HexColor.parse(primaryColor) == nil { issues.append("primary_color") }
        if currency.trimmingCharacters(in: .whitespacesAndNewlines).count != 3 { issues.append("currency") }
        if !(defaultPricePerM2 > 0) { issues.append("default_price_per_m2") }
        if hasPlaceholderWhatsAppNumber { issues.append("whatsapp_number") }
        return issues
    }
}
