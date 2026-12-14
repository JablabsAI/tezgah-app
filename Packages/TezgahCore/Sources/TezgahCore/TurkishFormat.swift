import Foundation

/// Turkish (tr_TR) number formats, implemented by hand so the output is identical on every
/// platform / ICU version: thousands separator ".", decimal separator ",".
public enum TurkishFormat {
    /// 12500 -> "12.500", -1234567 -> "-1.234.567".
    public static func grouped(_ value: Int64) -> String {
        let negative = value < 0
        let digits = String(value.magnitude)
        var out = ""
        out.reserveCapacity(digits.count + digits.count / 3 + 1)
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(".") }
            out.append(ch)
        }
        return negative ? "-" + out : out
    }

    /// 2.4 (2 digits) -> "2,40"; 12500.5 (1 digit) -> "12.500,5"; rounds half away from zero.
    public static func decimal(_ value: Double, fractionDigits: Int) -> String {
        let digits = max(0, min(fractionDigits, 6))
        let value = value.isFinite ? value : 0
        var scale: Int64 = 1
        for _ in 0..<digits { scale *= 10 }
        let scaled = Int64((value * Double(scale)).rounded())
        let negative = scaled < 0
        let magnitude = scaled.magnitude
        let whole = grouped(Int64(magnitude / UInt64(scale)))
        var text = whole
        if digits > 0 {
            let frac = String(magnitude % UInt64(scale))
            text += "," + String(repeating: "0", count: digits - frac.count) + frac
        }
        return negative ? "-" + text : text
    }

    /// "2,40 m"
    public static func meters(_ value: Double) -> String {
        decimal(value, fractionDigits: 2) + " m"
    }

    /// "1,44 m²"
    public static func squareMeters(_ value: Double) -> String {
        decimal(value, fractionDigits: 2) + " m²"
    }

    /// Display unit for an ISO 4217 code: TRY -> "TL", everything else -> the uppercased code.
    public static func currencyUnit(_ isoCode: String) -> String {
        let code = isoCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return code == "TRY" ? "TL" : code
    }

    /// Whole currency units, Turkish grouping: (12024, "TRY") -> "12.024 TL", (950, "EUR") -> "950 EUR".
    public static func money(_ amount: Double, currency: String) -> String {
        let whole = amount.isFinite ? Int64(amount.rounded()) : 0
        return grouped(whole) + " " + currencyUnit(currency)
    }
}
