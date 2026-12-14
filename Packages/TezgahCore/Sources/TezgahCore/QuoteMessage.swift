import Foundation

/// WhatsApp quote request: message text + `https://wa.me/<number>?text=<percent-encoded>` link.
///
/// The message is customer-facing Turkish text; its fixed phrases live in `QuoteMessage.Phrases`
/// (the app's `Strings.swift` holds all on-screen UI text).
public struct QuoteMessage: Equatable {
    /// Fixed Turkish phrases of the message.
    public enum Phrases {
        public static let greeting = "Merhaba"
        public static let intro = "Uygulamada ölçtüğüm tezgah için teklif almak istiyorum."
        public static let stone = "Taş"
        public static let noStone = "Seçilmedi"
        public static let edges = "Kenarlar"
        public static let area = "Alan"
        public static let approximate = "yaklaşık"
        public static let estimatedPrice = "Tahmini fiyat"
        public static let disclaimer = "AR ile ölçülmüştür, kesin ölçü için keşif gerekir."
    }

    public let companyName: String
    public let item: CatalogItem?
    public let measurement: CounterMeasurement
    public let estimate: PriceEstimate
    /// True when measured without LiDAR (shown as "yaklaşık").
    public let isApproximate: Bool

    public init(
        companyName: String,
        item: CatalogItem?,
        measurement: CounterMeasurement,
        estimate: PriceEstimate,
        isApproximate: Bool
    ) {
        self.companyName = companyName
        self.item = item
        self.measurement = measurement
        self.estimate = estimate
        self.isApproximate = isApproximate
    }

    /// Message body (lines separated by "\n").
    public var text: String {
        let name = companyName.trimmingCharacters(in: .whitespacesAndNewlines)
        let greeting = name.isEmpty ? Phrases.greeting + "," : Phrases.greeting + " " + name + ","
        let stone = item?.displayNameWithCode ?? Phrases.noStone
        let edges = measurement.edgeLengths.map { TurkishFormat.meters($0) }.joined(separator: " / ")
        let approx = isApproximate ? " (" + Phrases.approximate + ")" : ""
        let lines = [
            greeting,
            Phrases.intro,
            "",
            Phrases.stone + ": " + stone,
            Phrases.edges + ": " + edges,
            Phrases.area + ": " + estimate.formattedArea + approx,
            Phrases.estimatedPrice + ": " + estimate.formattedTotal + " (" + estimate.formattedUnitPrice + ")",
            "",
            Phrases.disclaimer,
        ]
        return lines.joined(separator: "\n")
    }

    /// wa.me link for `phone` (any formatting; digits are extracted).
    public func whatsappURL(phone: String) -> URL? {
        QuoteMessage.whatsappURL(phone: phone, text: text)
    }

    // MARK: Helpers

    /// Digits only; a leading international "00" prefix is dropped ("+90 555" -> "90555").
    public static func normalizedPhone(_ phone: String) -> String {
        var digits = ""
        for scalar in phone.unicodeScalars where scalar.value >= 48 && scalar.value <= 57 {
            digits.unicodeScalars.append(scalar)
        }
        if digits.hasPrefix("00") { digits.removeFirst(2) }
        return digits
    }

    /// RFC 3986 percent-encoding of UTF-8 text for a query value: only A-Z a-z 0-9 - . _ ~ stay.
    public static func percentEncode(_ text: String) -> String {
        let hex = Array("0123456789ABCDEF")
        var out = ""
        out.reserveCapacity(text.utf8.count * 3)
        for byte in text.utf8 {
            switch byte {
            case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0x2D, 0x2E, 0x5F, 0x7E:
                out.append(Character(Unicode.Scalar(byte)))
            default:
                out.append("%")
                out.append(hex[Int(byte >> 4)])
                out.append(hex[Int(byte & 0x0F)])
            }
        }
        return out
    }

    /// `https://wa.me/<digits>?text=<encoded>`; nil when the number has no digits.
    public static func whatsappURL(phone: String, text: String) -> URL? {
        let digits = normalizedPhone(phone)
        guard !digits.isEmpty else { return nil }
        return URL(string: "https://wa.me/" + digits + "?text=" + percentEncode(text))
    }
}
