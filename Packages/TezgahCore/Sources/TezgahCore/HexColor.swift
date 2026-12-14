import Foundation

/// Color components 0...1 (sRGB).
public struct RGBAColor: Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

public enum HexColor {
    /// Parses "#RRGGBB", "RRGGBB", "#RRGGBBAA" or "RRGGBBAA" (case-insensitive). nil if invalid.
    public static func parse(_ text: String) -> RGBAColor? {
        var hex = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6 || hex.count == 8, hex.allSatisfy({ $0.isHexDigit }),
              let value = UInt32(hex, radix: 16) else {
            return nil
        }
        if hex.count == 6 {
            return RGBAColor(
                red: Double((value >> 16) & 0xFF) / 255,
                green: Double((value >> 8) & 0xFF) / 255,
                blue: Double(value & 0xFF) / 255
            )
        }
        return RGBAColor(
            red: Double((value >> 24) & 0xFF) / 255,
            green: Double((value >> 16) & 0xFF) / 255,
            blue: Double((value >> 8) & 0xFF) / 255,
            alpha: Double(value & 0xFF) / 255
        )
    }
}
