import Foundation

/// Price estimate for a countertop. The shown (rounded) area is the one that is priced.
public struct PriceEstimate: Equatable {
    /// Area in m², rounded to 0.01 m².
    public let area: Double
    /// Price per m² used.
    public let unitPrice: Double
    /// area × unitPrice, rounded to whole currency units.
    public let total: Double
    /// ISO 4217 code, e.g. "TRY".
    public let currency: String

    public init(area: Double, unitPrice: Double, total: Double, currency: String) {
        self.area = area
        self.unitPrice = unitPrice
        self.total = total
        self.currency = currency
    }

    /// "12.024 TL"
    public var formattedTotal: String { TurkishFormat.money(total, currency: currency) }

    /// "8.350 TL/m²"
    public var formattedUnitPrice: String { TurkishFormat.money(unitPrice, currency: currency) + "/m²" }

    /// "1,44 m²"
    public var formattedArea: String { TurkishFormat.squareMeters(area) }
}

public enum Pricing {
    /// Rounds an area to 0.01 m².
    public static func roundedArea(_ area: Double) -> Double {
        (area * 100).rounded() / 100
    }

    /// Product price per m² if the catalog has one, otherwise the brand default.
    public static func unitPrice(for item: CatalogItem?, brand: BrandConfig) -> Double {
        if let price = item?.pricePerM2, price > 0 { return price }
        return brand.defaultPricePerM2
    }

    /// area (rounded to 0.01 m²) × unit price, rounded to whole currency units.
    public static func estimate(area: Double, unitPrice: Double, currency: String) -> PriceEstimate {
        let shownArea = roundedArea(max(0, area))
        let total = (shownArea * unitPrice).rounded()
        return PriceEstimate(area: shownArea, unitPrice: unitPrice, total: total, currency: currency)
    }

    /// Convenience: estimate for a measurement, a product and a brand.
    public static func estimate(measurement: CounterMeasurement, item: CatalogItem?, brand: BrandConfig) -> PriceEstimate {
        estimate(area: measurement.area, unitPrice: unitPrice(for: item, brand: brand), currency: brand.currency)
    }
}
