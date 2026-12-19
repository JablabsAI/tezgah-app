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
    /// Height-check planes ARKit could not classify too (false: they are accepted, except right at the floor).
    static let heightCheckUnclassifiedPlanes = false
    /// Floor not known yet: a countertop lies this far below the hand-held phone (m). Outside the band a
    /// point is rejected (the floor is 1.2-1.7 m below), so a corner never lands on the floor (QA-1).
    // TODO(mac): white countertop, device without LiDAR, floor not in view: diagnostics "kamera y" and the
    // tap line ("kamera altı=") show the real drop to the countertop; widen 0.15 / 0.90 if real taps are rejected.
    static let counterBelowCameraMin: Float = 0.15
    static let counterBelowCameraMax: Float = 0.90
    /// Planes less than this far below the camera (wall cabinet undersides, ceiling) are ignored (m, QA-3).
    static let planeMinBelowCamera: Float = 0.10
    /// LiDAR mesh faces within this radius (m) of the tap vote on its class ...
    static let meshClassRadius: Float = 0.05
    /// ... and the winning class needs this share of the votes.
    static let meshClassMinShare: Float = 0.6
    /// How long the "wrong surface" hint stays (seconds).
    static let surfaceHintDuration: Double = 2.0
    /// How often the "countertop found" state is refreshed (seconds).
    static let tableCheckInterval: Double = 0.5

    // Tap fallback chain (white / glossy countertops ARKit cannot see without LiDAR).
    /// Last resort: countertop this high above the known floor (m). The corner is "approximate".
    // TODO(mac): white countertop on a device without LiDAR: taps give corners (diagnostics: source
    // infinitePlane / rememberedHeight / assumedHeight) that sit on the countertop edge; tune 0.90 / 4 m.
    static let assumedCounterHeight: Float = 0.90
    /// Floor unknown: the lowest plane at least this far below the camera may be the floor (any size)
    /// for the "floor + assumedCounterHeight" fallback (m, QA-3).
    static let floorCandidateMinDrop: Float = 0.6
    /// Floor unknown and no floor candidate: countertop assumed this far below the camera (m, QA-3).
    static let assumedCameraAboveCounter: Float = 0.45
    /// Infinite-plane / height-fallback points farther than this from the camera are dropped (m):
    /// rays near the horizon fly away.
    static let fallbackMaxDistance: Float = 4.0
    /// A rejected surface that was really observed at the tap (inside a plane's extent, LiDAR depth)
    /// ends the chain with the hint (keeps v2-b's floor rejection). false = always try the fallbacks.
    static let observedRejectionStopsChain = true
    /// No countertop-height surface this long after coaching (s) -> "put a book on it" tip ...
    static let surfaceTipDelay: Double = 8.0
    /// ... or this many "surface not found" taps in a row.
    static let surfaceTipAfterMisses = 2
    /// How long the tip stays as a toast (s); it also replaces the first-corner hint.
    static let surfaceTipToastDuration: Double = 6.0

    // Diagnostics (hidden; long press on the top bar, also in Release).
    static let diagnosticsLongPress: Double = 2.0
    /// Planes listed in the overlay (biggest first).
    static let diagnosticsMaxPlanes = 5

    static var surfaceFilterSettings: SurfaceFilterSettings {
        SurfaceFilterSettings(
            minHeight: counterMinHeight,
            maxHeight: counterMaxHeight,
            floorMinArea: floorMinArea,
            floorMinCameraDrop: floorMinCameraDrop,
            heightCheckUnclassifiedPlanes: heightCheckUnclassifiedPlanes,
            counterBelowCameraMin: counterBelowCameraMin,
            counterBelowCameraMax: counterBelowCameraMax
        )
    }

    // One-tap countertop selection (v3, SAM 2.1 Tiny Core ML; docs/SAM_SPEC.md).
    /// Off: the "Tek dokunuşla seç" button never shows. It is also hidden when the models are not
    /// in the bundle (tools/fetch_models.sh not run) or fail to load.
    static let samEnabled = true
    /// SAM's own quality estimate of the best mask must reach this.
    // TODO(mac): tune on real kitchens (log line "SAM decode ... scores"); Android uses 0.6.
    static let samMinScore: Float = 0.6
    /// Mask logit threshold (0 = SAM's decision boundary).
    static let samMaskThreshold: Float = 0
    /// Tap just outside the mask: nearest mask cell within this many cells (1 cell ≈ 4 model px).
    static let samTapSearchRadius = 6
    /// Douglas-Peucker start tolerance in mask cells; grown / shrunk to get min...max corners.
    static let samSimplifyTolerance: Float = 2.5
    static let samMinCorners = 4
    static let samMaxCorners = 12
    /// Selected region share of the camera image.
    static let samMinMaskFraction: Float = 0.005
    static let samMaxMaskFraction: Float = 0.85
    /// Countertop area on the tapped plane (m²).
    static let samMinAreaM2: Float = 0.05
    static let samMaxAreaM2: Float = 15
    /// No corner farther than this from the tapped point (m): rays near the horizon fly away.
    static let samMaxDistanceFromTap: Float = 4
    /// The detected mask is shown this long before the corners appear (seconds).
    static let samMaskShowSeconds: Double = 1.0
    /// Mask overlay opacity (brand accent color).
    static let samMaskAlpha: CGFloat = 0.45

    static var samSettings: SamSettings {
        SamSettings(
            maskThreshold: samMaskThreshold,
            tapSearchRadius: samTapSearchRadius,
            simplifyTolerance: samSimplifyTolerance,
            minVertices: samMinCorners,
            maxVertices: samMaxCorners,
            minScore: samMinScore,
            minMaskFraction: samMinMaskFraction,
            maxMaskFraction: samMaxMaskFraction,
            minAreaM2: samMinAreaM2,
            maxAreaM2: samMaxAreaM2,
            maxDistanceFromTap: samMaxDistanceFromTap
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
