import Foundation

/// Surface finish of a stone (catalog `finish`, optional): drives the gloss of the live material.
public enum StoneFinish: String, Codable, Hashable, Sendable, CaseIterable {
    /// Cilalı: sharp reflections.
    case polished
    /// Mat (honed): soft sheen.
    case honed
    /// Deri (leather / brushed): almost no sheen.
    case leather

    /// "polished" / "Honed " / "LEATHER"; nil for anything else (a typo must not drop the item).
    public static func parse(_ text: String?) -> StoneFinish? {
        guard let text else { return nil }
        return StoneFinish(rawValue: text.trimmingCharacters(in: .whitespaces).lowercased())
    }

    public var materialParameters: StoneMaterialParameters {
        switch self {
        case .polished:
            return StoneMaterialParameters(roughness: 0.25, clearcoat: 0.35, clearcoatRoughness: 0.08, specular: 0.5)
        case .honed:
            return StoneMaterialParameters(roughness: 0.55, clearcoat: 0, clearcoatRoughness: 0.3, specular: 0.4)
        case .leather:
            return StoneMaterialParameters(roughness: 0.7, clearcoat: 0, clearcoatRoughness: 0.5, specular: 0.35)
        }
    }
}

/// PhysicallyBasedMaterial values of the stone (metallic is always 0).
public struct StoneMaterialParameters: Equatable, Sendable {
    public var roughness: Float
    public var clearcoat: Float
    public var clearcoatRoughness: Float
    public var specular: Float

    public init(roughness: Float, clearcoat: Float, clearcoatRoughness: Float, specular: Float) {
        self.roughness = roughness
        self.clearcoat = clearcoat
        self.clearcoatRoughness = clearcoatRoughness
        self.specular = specular
    }

    /// v4 values, used when the catalog item has no `finish` (unchanged look for old catalogs).
    public static let v4Default = StoneMaterialParameters(roughness: 0.4, clearcoat: 0.15, clearcoatRoughness: 0.15, specular: 0.5)

    /// Parameters for an item: its finish when known and enabled, else the v4 values.
    public static func forFinish(_ finish: StoneFinish?, enabled: Bool = true) -> StoneMaterialParameters {
        guard enabled, let finish else { return v4Default }
        return finish.materialParameters
    }
}

/// Texture sharpness of a catalog image (v5 measurement): pixels per millimeter on the countertop.
public enum TextureScale {
    /// Image pixels across one tile / tile size in mm (`texture_size_cm` * 10).
    public static func pixelsPerMillimeter(texturePixels: Int, textureSizeCm: Double) -> Double {
        guard texturePixels > 0, textureSizeCm > 0 else { return 0 }
        return Double(texturePixels) / (textureSizeCm * 10)
    }

    /// Screen pixels per millimeter of a countertop seen at `distance` m with a focal length of
    /// `focalPixels` (screen pixels): what the texture should offer to stay sharp.
    public static func requiredPixelsPerMillimeter(focalPixels: Double, distance: Double) -> Double {
        guard distance > 0 else { return 0 }
        return focalPixels / (distance * 1000)
    }
}
