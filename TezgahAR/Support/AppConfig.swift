import CoreGraphics
import Foundation

/// Technical (non-brand) tunables. Company data lives in Resources/Brand + Resources/Catalog.
enum AppConfig {
    // Bundle layout (folder references in project.yml: Resources/Brand -> "Brand", Resources/Catalog -> "Catalog").
    static let brandFolder = "Brand"
    static let brandConfigName = "BrandConfig"
    static let catalogFolder = "Catalog"
    static let catalogName = "catalog"
    static let texturesFolder = "Catalog/Textures"

    // Countertop geometry (meters).
    /// The stone top face floats this far above the drawn plane (avoids z-fighting).
    static let surfaceOffset: Float = 0.002
    /// Height of the vertical front edge band.
    static let frontBandHeight: Float = 0.02
    /// Edge is "front" when cos(outward normal, direction to camera) >= this.
    static let frontEdgeMinCos: Float = 0.35

    // Material.
    /// Polished stone.
    static let stoneRoughness: Float = 0.25

    // Drawing helpers (meters).
    static let markerRadius: Float = 0.008
    static let lineThickness: Float = 0.003
    /// Edge labels are lifted a little above the surface.
    static let labelLift: Float = 0.01

    // UI.
    static let labelUpdateInterval: Double = 1.0 / 20.0
    static let thumbnailSize = CGSize(width: 144, height: 144)
    static let toastDuration: Double = 3.0
}
