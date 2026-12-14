import CoreGraphics
import Foundation
import TezgahCore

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
    /// With LiDAR scene occlusion the stone floats higher: the reconstructed mesh of the countertop
    /// itself is noisy (a few mm up to ~1 cm on flat surfaces), and wherever it lies above the stone
    /// it would punch holes into it (z-fighting with the occlusion mesh). The 2 cm front band hides
    /// the extra lift visually.
    // TODO(mac): tune on a LiDAR device (5-10 mm): no holes / flicker in the stone, no visible gap.
    static let occlusionSurfaceOffset: Float = 0.008
    /// Height of the vertical front edge band.
    static let frontBandHeight: Float = 0.02
    /// Edge is "front" when cos(outward normal, direction to camera) >= this.
    static let frontEdgeMinCos: Float = 0.35

    // Occlusion (v2-a).
    /// LiDAR: the reconstructed scene mesh hides the stone behind real objects (things on the counter).
    /// People occlusion (hands in front) where `.personSegmentationWithDepth` is supported.
    /// Devices without LiDAR: scene occlusion silently off.
    static let occlusionEnabled = true

    // Countertop surface filter (v2-b).
    /// Rejects taps on floor / seat / ceiling etc. (plane + LiDAR mesh classification) and, without
    /// classification, taps that are not at countertop height above the floor.
    static let surfaceFilterEnabled = true
    /// Countertop height above the floor, meters.
    static let counterMinHeight: Float = 0.80
    static let counterMaxHeight: Float = 1.00
    /// An unclassified plane counts as the floor only if at least this big (m²) ...
    static let floorMinArea: Float = 0.3
    /// ... and at least this far below the camera (m).
    static let floorMinCameraDrop: Float = 1.1
    /// Height-check planes ARKit could not classify too (false: they are accepted).
    static let heightCheckUnclassifiedPlanes = false
    /// LiDAR mesh faces within this radius (m) of the tap vote on its class ...
    static let meshClassRadius: Float = 0.05
    /// ... and the winning class needs this share of the votes.
    static let meshClassMinShare: Float = 0.6
    /// How long the "wrong surface" hint stays (seconds).
    static let surfaceHintDuration: Double = 2.0
    /// How often the "countertop found" state is refreshed (seconds).
    static let tableCheckInterval: Double = 0.5

    static var surfaceFilterSettings: SurfaceFilterSettings {
        SurfaceFilterSettings(
            minHeight: counterMinHeight,
            maxHeight: counterMaxHeight,
            floorMinArea: floorMinArea,
            floorMinCameraDrop: floorMinCameraDrop,
            heightCheckUnclassifiedPlanes: heightCheckUnclassifiedPlanes
        )
    }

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
