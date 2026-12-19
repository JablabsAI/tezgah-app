import Foundation

/// Where a tapped countertop point came from. The app tries the sources in this order
/// (most to least reliable) and keeps the first acceptable one.
public enum HitSource: String, Equatable, Hashable, CaseIterable, Sendable {
    /// Inside a detected plane's real extent (`.existingPlaneGeometry`).
    case plane
    /// ARKit's estimate around the ray (feature points; LiDAR depth when available).
    case estimated
    /// A detected plane extended without bounds (`.existingPlaneInfinite`).
    case infinitePlane
    /// Ray meets the remembered countertop height (first accepted tap, or the plane that looks
    /// like the countertop: classified table / 0.80-1.00 m above the floor).
    case rememberedHeight
    /// Ray meets floor + assumed countertop height (floor known, or a low plane that may be the floor).
    case assumedHeight
    /// Floor unknown: ray meets "camera height - assumed camera height above the countertop"
    /// (very last resort, QA-3).
    case cameraHeight

    /// The point is not on a surface ARKit saw: the measurement must be labelled "yaklaşık"
    /// (also on LiDAR devices).
    public var isApproximate: Bool {
        switch self {
        case .plane, .estimated, .infinitePlane:
            return false
        case .rememberedHeight, .assumedHeight, .cameraHeight:
            return true
        }
    }

    /// Point lies on a surface ARKit actually measured (worth remembering as the countertop height).
    public var isMeasured: Bool { !isApproximate }
}

/// Where a corner came from and why the surface filter accepted it.
public struct HitQuality: Equatable, Sendable {
    public var source: HitSource
    public var acceptance: SurfaceAcceptance

    public init(source: HitSource, acceptance: SurfaceAcceptance) {
        self.source = source
        self.acceptance = acceptance
    }

    /// Measurement label "yaklaşık": a height fallback, or nothing could check the height (QA-1).
    public var isApproximate: Bool { source.isApproximate || !acceptance.isVerified }

    /// May become the remembered countertop height: measured by ARKit and checked by the filter
    /// (an unchecked point may be the floor, QA-1).
    public var isRememberable: Bool { source.isMeasured && acceptance.isVerified }
}

/// A horizontal plane y = `y` (world, y up) the tap ray is intersected with, and the source tag.
public struct CounterHeightPlane: Equatable, Sendable {
    public var y: Float
    public var source: HitSource

    public init(y: Float, source: HitSource) {
        self.y = y
        self.source = source
    }
}

/// Countertop-height fallbacks for surfaces ARKit cannot see (white / glossy / featureless counters
/// on devices without LiDAR). Pure logic, y is up.
public enum CounterHeight {
    /// Height of the detected plane that most likely is the countertop, or nil.
    /// Floor known: the biggest `.table` plane `minHeight...maxHeight` above it, else the biggest plane
    /// that is not classified as something else in that range (a dining table 0.75 m / coffee table
    /// 0.45 m is not the countertop, QA-2).
    /// Floor unknown, `cameraY` known: the biggest `.table` plane in the countertop band below the camera,
    /// else the biggest plane in the band that is not classified as something else (QA-1).
    /// Floor and camera unknown: the biggest `.table` plane.
    public static func planeCandidateY(
        planes: [SurfacePlane],
        floorY: Float?,
        cameraY: Float? = nil,
        settings: SurfaceFilterSettings
    ) -> Float? {
        guard let floorY else {
            guard let cameraY else {
                let tables = planes.filter { $0.surfaceClass == .table }
                return tables.max(by: { $0.areaM2 < $1.areaM2 })?.y
            }
            let inBand = planes.filter { plane in
                let excluded = plane.surfaceClass?.isNeverCounter ?? false
                return !excluded && settings.isInCameraBand(drop: cameraY - plane.y)
            }
            let tablesInBand = inBand.filter { $0.surfaceClass == .table }
            if let best = tablesInBand.max(by: { $0.areaM2 < $1.areaM2 }) {
                return best.y
            }
            return inBand.max(by: { $0.areaM2 < $1.areaM2 })?.y
        }
        let inRange = planes.filter { plane in
            let excluded = plane.surfaceClass?.isNeverCounter ?? false
            return !excluded && SurfaceFilter.isHeightAllowed(
                pointY: plane.y,
                floorY: floorY,
                minHeight: settings.minHeight,
                maxHeight: settings.maxHeight
            )
        }
        let tablesInRange = inRange.filter { $0.surfaceClass == .table }
        if let best = tablesInRange.max(by: { $0.areaM2 < $1.areaM2 }) {
            return best.y
        }
        return inRange.max(by: { $0.areaM2 < $1.areaM2 })?.y
    }

    /// Floor unknown: the lowest plane at least `minDrop` below the camera that
    /// may be the floor (any size; not classified as something else, not a table), but only if a
    /// countertop `assumedHeight` above it lands in the camera band. nil otherwise.
    public static func floorCandidateY(
        planes: [SurfacePlane],
        cameraY: Float,
        minDrop: Float,
        assumedHeight: Float,
        settings: SurfaceFilterSettings
    ) -> Float? {
        let candidates = planes.filter { plane in
            let unclassified = plane.surfaceClass == nil || plane.surfaceClass == .unknown
            return unclassified && cameraY - plane.y >= minDrop
        }
        guard let lowest = candidates.map(\.y).min() else { return nil }
        let counterY = lowest + assumedHeight
        return settings.isInCameraBand(drop: cameraY - counterY) ? lowest : nil
    }

    /// Plane for the height fallbacks, or nil when nothing is known:
    /// 1. remembered countertop height (ignored if a known floor says it is not at countertop height),
    /// 2. the plane that looks like the countertop (`planeCandidateY`),
    /// both tagged `.rememberedHeight`; 3. floor + `assumedHeight`, tagged `.assumedHeight`.
    /// Floor unknown (QA-3, needs `cameraY`): 4. a low plane that may be the floor (`floorCandidateY`)
    /// + `assumedHeight`, tagged `.assumedHeight`; 5. camera y - `assumedCameraAboveCounter`, tagged
    /// `.cameraHeight`.
    public static func fallbackPlane(
        rememberedY: Float?,
        planes: [SurfacePlane],
        floorY: Float?,
        cameraY: Float? = nil,
        settings: SurfaceFilterSettings,
        assumedHeight: Float,
        floorCandidateMinDrop: Float = 0.6,
        assumedCameraAboveCounter: Float? = nil
    ) -> CounterHeightPlane? {
        if let rememberedY,
           SurfaceFilter.isHeightAllowed(
               pointY: rememberedY,
               floorY: floorY,
               minHeight: settings.minHeight,
               maxHeight: settings.maxHeight
           ) {
            return CounterHeightPlane(y: rememberedY, source: .rememberedHeight)
        }
        if let y = planeCandidateY(planes: planes, floorY: floorY, cameraY: cameraY, settings: settings) {
            return CounterHeightPlane(y: y, source: .rememberedHeight)
        }
        if let floorY {
            return CounterHeightPlane(y: floorY + assumedHeight, source: .assumedHeight)
        }
        guard let cameraY else { return nil }
        if let floor = floorCandidateY(
            planes: planes,
            cameraY: cameraY,
            minDrop: floorCandidateMinDrop,
            assumedHeight: assumedHeight,
            settings: settings
        ) {
            return CounterHeightPlane(y: floor + assumedHeight, source: .assumedHeight)
        }
        guard let assumedCameraAboveCounter else { return nil }
        return CounterHeightPlane(y: cameraY - assumedCameraAboveCounter, source: .cameraHeight)
    }

    /// Ray (origin + t * direction, t > 0) meets y = `planeY` no farther than `maxDistance` from the origin.
    public static func intersect(origin: Point3, direction: Point3, planeY: Float, maxDistance: Float) -> Point3? {
        guard let p = Ray3.intersectHorizontalPlane(origin: origin, direction: direction, planeY: planeY) else {
            return nil
        }
        return Vec.length(p - origin) <= maxDistance ? p : nil
    }

    /// A surface-filter rejection ends the chain (the hint shows, no fallback) only when the rejected
    /// surface was really observed at the tapped point: inside a plane's extent, or a LiDAR depth estimate.
    /// Rejected infinite planes / feature-point estimates are usually the floor *behind* a countertop
    /// ARKit cannot see, so the chain goes on to the height fallbacks.
    public static func isRejectionFinal(source: HitSource, hasDepth: Bool) -> Bool {
        switch source {
        case .plane:
            return true
        case .estimated:
            return hasDepth
        case .infinitePlane, .rememberedHeight, .assumedHeight, .cameraHeight:
            return false
        }
    }

    /// Does a rejection from this source explain a failed tap to the user ("zemin gibi görünüyor")?
    /// An infinite plane is only a guess under the tap (usually the floor *behind* a countertop ARKit
    /// cannot see): its rejection alone ends as "not found" with the book tip (QA-5).
    public static func reportsRejection(source: HitSource) -> Bool {
        switch source {
        case .plane, .estimated:
            return true
        case .infinitePlane, .rememberedHeight, .assumedHeight, .cameraHeight:
            return false
        }
    }

    /// Filter settings per source: a plane extended without bounds is height-checked even when
    /// ARKit could not classify it or calls it a table (its extension is a guess; QA-2).
    public static func filterSettings(for source: HitSource, base: SurfaceFilterSettings) -> SurfaceFilterSettings {
        var settings = base
        if source == .infinitePlane {
            settings.heightCheckUnclassifiedPlanes = true
            settings.heightCheckTables = true
        }
        return settings
    }

    /// For the "put a book on it" tip: does anything look like the countertop yet?
    /// Floor unknown: a horizontal plane not classified as something else in the countertop band
    /// below the camera (any such plane when `cameraY` is nil). The floor itself is not (QA-1).
    public static func isCounterSurfaceKnown(
        rememberedY: Float?,
        planes: [SurfacePlane],
        floorY: Float?,
        cameraY: Float? = nil,
        settings: SurfaceFilterSettings
    ) -> Bool {
        if let rememberedY,
           SurfaceFilter.isHeightAllowed(
               pointY: rememberedY,
               floorY: floorY,
               minHeight: settings.minHeight,
               maxHeight: settings.maxHeight
           ) {
            return true
        }
        if planeCandidateY(planes: planes, floorY: floorY, cameraY: cameraY, settings: settings) != nil { return true }
        guard floorY == nil else { return false }
        return planes.contains { plane in
            if plane.surfaceClass?.isNeverCounter ?? false { return false }
            guard let cameraY else { return true }
            return settings.isInCameraBand(drop: cameraY - plane.y)
        }
    }

    /// Measurement label "yaklaşık": no LiDAR, or any corner from a height fallback.
    public static func isMeasurementApproximate(hasLiDAR: Bool, sources: [HitSource]) -> Bool {
        !hasLiDAR || sources.contains { $0.isApproximate }
    }

    /// Same, per corner quality: also "yaklaşık" when a corner's height could not be checked (QA-1).
    public static func isMeasurementApproximate(hasLiDAR: Bool, hits: [HitQuality]) -> Bool {
        !hasLiDAR || hits.contains { $0.isApproximate }
    }
}
