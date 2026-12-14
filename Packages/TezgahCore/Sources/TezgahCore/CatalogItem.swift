import Foundation

/// One stone in `Resources/Catalog/catalog.json` (snake_case keys).
public struct CatalogItem: Codable, Equatable, Hashable, Identifiable {
    public static let defaultTextureSizeCm: Double = 60

    /// Stable id, also used as cache key (e.g. "calisco-6666").
    public let id: String
    public let brand: String
    public let name: String
    /// Manufacturer color code; optional.
    public let code: String?
    /// e.g. "kuvars".
    public let material: String
    /// File name inside `Resources/Catalog/Textures/` (e.g. "calisco-6666.jpg").
    public let texture: String
    /// Real-world size (cm) of one texture tile; default 60.
    public let textureSizeCm: Double
    /// Optional own price per m²; nil = BrandConfig `default_price_per_m2`.
    public let pricePerM2: Double?

    enum CodingKeys: String, CodingKey {
        case id
        case brand
        case name
        case code
        case material
        case texture
        case textureSizeCm = "texture_size_cm"
        case pricePerM2 = "price_per_m2"
    }

    public init(
        id: String,
        brand: String,
        name: String,
        code: String? = nil,
        material: String = "",
        texture: String,
        textureSizeCm: Double = CatalogItem.defaultTextureSizeCm,
        pricePerM2: Double? = nil
    ) {
        self.id = id
        self.brand = brand
        self.name = name
        self.code = code
        self.material = material
        self.texture = texture
        self.textureSizeCm = textureSizeCm
        self.pricePerM2 = pricePerM2
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        brand = try c.decode(String.self, forKey: .brand)
        name = try c.decode(String.self, forKey: .name)
        let rawCode = try c.decodeIfPresent(String.self, forKey: .code)?.trimmingCharacters(in: .whitespaces)
        code = (rawCode?.isEmpty ?? true) ? nil : rawCode
        material = try c.decodeIfPresent(String.self, forKey: .material) ?? ""
        texture = try c.decode(String.self, forKey: .texture)
        let size = try c.decodeIfPresent(Double.self, forKey: .textureSizeCm) ?? CatalogItem.defaultTextureSizeCm
        textureSizeCm = size > 0 ? size : CatalogItem.defaultTextureSizeCm
        pricePerM2 = try c.decodeIfPresent(Double.self, forKey: .pricePerM2)
    }

    /// "Calisco Viora"
    public var displayName: String { brand.isEmpty ? name : brand + " " + name }

    /// "Calisco Viora (6666)"
    public var displayNameWithCode: String {
        guard let code else { return displayName }
        return displayName + " (" + code + ")"
    }

    /// Texture tile size in meters (for UVs).
    public var textureSizeMeters: Float { Float(textureSizeCm / 100) }
}

/// Root of `catalog.json`: `{ "items": [ ... ] }`.
public struct Catalog: Codable, Equatable {
    public let items: [CatalogItem]

    public init(items: [CatalogItem]) {
        self.items = items
    }

    public static func decode(from data: Data) throws -> Catalog {
        try JSONDecoder().decode(Catalog.self, from: data)
    }
}
