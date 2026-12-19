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
    /// Optional surface finish ("polished" / "honed" / "leather", v5); nil = v4 material values.
    /// Unknown text is ignored (nil), it does not drop the item.
    public let finish: StoneFinish?
    /// Optional normal map file name in `Textures/` (v5: read and checked, not rendered yet).
    public let normalTexture: String?

    enum CodingKeys: String, CodingKey {
        case id
        case brand
        case name
        case code
        case material
        case texture
        case textureSizeCm = "texture_size_cm"
        case pricePerM2 = "price_per_m2"
        case finish
        case normalTexture = "normal_texture"
    }

    public init(
        id: String,
        brand: String,
        name: String,
        code: String? = nil,
        material: String = "",
        texture: String,
        textureSizeCm: Double = CatalogItem.defaultTextureSizeCm,
        pricePerM2: Double? = nil,
        finish: StoneFinish? = nil,
        normalTexture: String? = nil
    ) {
        self.id = id
        self.brand = brand
        self.name = name
        self.code = code
        self.material = material
        self.texture = texture
        self.textureSizeCm = textureSizeCm
        self.pricePerM2 = pricePerM2
        self.finish = finish
        self.normalTexture = normalTexture
    }

    /// Lenient where a hand-edited catalog commonly differs (QA-9): `code` may be a number,
    /// `price_per_m2` / `texture_size_cm` may be numeric strings ("9100", "9100,50").
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        brand = try c.decode(String.self, forKey: .brand)
        name = try c.decode(String.self, forKey: .name)
        let rawCode = try CatalogItem.decodeLenientString(c, .code)?.trimmingCharacters(in: .whitespaces)
        code = (rawCode?.isEmpty ?? true) ? nil : rawCode
        material = try c.decodeIfPresent(String.self, forKey: .material) ?? ""
        texture = try c.decode(String.self, forKey: .texture)
        let size = try CatalogItem.decodeLenientNumber(c, .textureSizeCm) ?? CatalogItem.defaultTextureSizeCm
        textureSizeCm = size > 0 ? size : CatalogItem.defaultTextureSizeCm
        pricePerM2 = try CatalogItem.decodeLenientNumber(c, .pricePerM2)
        finish = StoneFinish.parse(try? c.decodeIfPresent(String.self, forKey: .finish))
        let normal = (try? c.decodeIfPresent(String.self, forKey: .normalTexture))?.trimmingCharacters(in: .whitespaces)
        normalTexture = (normal?.isEmpty ?? true) ? nil : normal
    }

    /// String, or an integer / number written without quotes; nil when absent or null.
    private static func decodeLenientString(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) throws -> String? {
        guard c.contains(key), try !c.decodeNil(forKey: key) else { return nil }
        if let text = try? c.decode(String.self, forKey: key) { return text }
        if let integer = try? c.decode(Int.self, forKey: key) { return String(integer) }
        if let number = try? c.decode(Double.self, forKey: key) { return String(number) }
        throw DecodingError.typeMismatch(
            String.self,
            DecodingError.Context(codingPath: c.codingPath + [key as CodingKey], debugDescription: "expected a string or a number")
        )
    }

    /// Number, or a string holding one ("9100", " 9100.5 ", "9100,5"); nil when absent, null or "".
    private static func decodeLenientNumber(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) throws -> Double? {
        guard c.contains(key), try !c.decodeNil(forKey: key) else { return nil }
        if let number = try? c.decode(Double.self, forKey: key) { return number }
        if let text = try? c.decode(String.self, forKey: key) {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return nil }
            if let number = Double(trimmed) ?? Double(trimmed.replacingOccurrences(of: ",", with: ".")) {
                return number
            }
        }
        throw DecodingError.typeMismatch(
            Double.self,
            DecodingError.Context(codingPath: c.codingPath + [key as CodingKey], debugDescription: "expected a number")
        )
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
/// Decoding is lossy (QA-9): a broken item is skipped (see `decodeReport`), it does not take the whole
/// catalog down. Duplicate ids keep the first item. The root itself (and `items`) must be valid.
public struct Catalog: Codable, Equatable {
    public let items: [CatalogItem]

    public init(items: [CatalogItem]) {
        self.items = items
    }

    enum CodingKeys: String, CodingKey {
        case items
    }

    public init(from decoder: Decoder) throws {
        let report = try CatalogDecodeReport(from: decoder)
        items = report.catalog.items
    }

    public static func decode(from data: Data) throws -> Catalog {
        try decodeReport(from: data).catalog
    }

    /// Valid items + the skipped ones (for logging).
    public static func decodeReport(from data: Data) throws -> CatalogDecodeReport {
        try JSONDecoder().decode(CatalogDecodeReport.self, from: data)
    }
}

/// A catalog item that was left out, and why.
public struct SkippedCatalogItem: Equatable, Sendable {
    /// Position in `items` (0-based).
    public let index: Int
    /// The item's id when it could be read.
    public let id: String?
    public let reason: String

    public init(index: Int, id: String?, reason: String) {
        self.index = index
        self.id = id
        self.reason = reason
    }
}

/// Result of a lossy catalog decode.
public struct CatalogDecodeReport: Decodable {
    public let catalog: Catalog
    public let skipped: [SkippedCatalogItem]

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Catalog.CodingKeys.self)
        let entries = try container.decode([LossyCatalogEntry].self, forKey: .items)
        var items: [CatalogItem] = []
        var skipped: [SkippedCatalogItem] = []
        var seen = Set<String>()
        for (index, entry) in entries.enumerated() {
            switch entry.result {
            case .success(let item):
                if seen.contains(item.id) {
                    skipped.append(SkippedCatalogItem(index: index, id: item.id, reason: "duplicate id"))
                } else {
                    seen.insert(item.id)
                    items.append(item)
                }
            case .failure(let error):
                skipped.append(SkippedCatalogItem(index: index, id: entry.id, reason: LossyCatalogEntry.describe(error)))
            }
        }
        catalog = Catalog(items: items)
        self.skipped = skipped
    }
}

/// One element of `items`, decoded without throwing.
private struct LossyCatalogEntry: Decodable {
    let result: Result<CatalogItem, Error>
    let id: String?

    private enum IDKey: String, CodingKey {
        case id
    }

    init(from decoder: Decoder) throws {
        do {
            result = .success(try CatalogItem(from: decoder))
        } catch {
            result = .failure(error)
        }
        let container = try? decoder.container(keyedBy: IDKey.self)
        id = try? container?.decodeIfPresent(String.self, forKey: .id)
    }

    static func describe(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else { return String(describing: error) }
        switch decoding {
        case .keyNotFound(let key, _):
            return "missing \(key.stringValue)"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            let path = context.codingPath.map(\.stringValue).last ?? "?"
            return "invalid \(path)"
        @unknown default:
            return String(describing: error)
        }
    }
}
