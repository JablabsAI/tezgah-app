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
    /// Ray meets floor + assumed countertop height (last resort, floor must be known).
    case assumedHeight

    /// The point is not on a surface ARKit saw: the measurement must be labelled "yaklaşık"
    /// (also on LiDAR devices).
    public var isApproximate: Bool {
        switch self {
        case .plane, .estimated, .infinitePlane:
            return false
        case .rememberedHeight, .assumedHeight:
            return true
        }
    }

    /// Point lies on a surface ARKit actually measured (worth remembering as the countertop height).
    public var isMeasured: Bool { !isApproximate }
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
    /// Height of the detected plane that most likely is the countertop, or nil:
    /// the biggest plane classified `.table`; otherwise (floor known) the biggest plane that is not
    /// classified as something else and lies `minHeight...maxHeight` above the floor.
    public static func planeCandidateY(planes: [SurfacePlane], floorY: Float?, settings: SurfaceFilterSettings) -> Float? {
        let tables = planes.filter { $0.surfaceClass == .table }
        if let best = tables.max(by: { $0.areaM2 < $1.areaM2 }) {
            return best.y
        }
        guard let floorY else { return nil }
        let inRange = planes.filter { plane in
            let excluded = plane.surfaceClass?.isNeverCounter ?? false
            return !excluded && SurfaceFilter.isHeightAllowed(
                pointY: plane.y,
                floorY: floorY,
                minHeight: settings.minHeight,
                maxHeight: settings.maxHeight
            )
        }
        return inRange.max(by: { $0.areaM2 < $1.areaM2 })?.y
    }

    /// Plane for the height fallbacks, or nil when nothing is known:
    /// 1. remembered countertop height (ignored if a known floor says it is not at countertop height),
    /// 2. the plane that looks like the countertop (`planeCandidateY`),
    /// both tagged `.rememberedHeight`; 3. floor + `assumedHeight`, tagged `.assumedHeight`.
    public static func fallbackPlane(
        rememberedY: Float?,
        planes: [SurfacePlane],
        floorY: Float?,
        settings: SurfaceFilterSettings,
        assumedHeight: Float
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
        if let y = planeCandidateY(planes: planes, floorY: floorY, settings: settings) {
            return CounterHeightPlane(y: y, source: .rememberedHeight)
        }
        if let floorY {
            return CounterHeightPlane(y: floorY + assumedHeight, source: .assumedHeight)
        }
        return nil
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
        case .infinitePlane, .rememberedHeight, .assumedHeight:
            return false
        }
    }

    /// Filter settings per source: a plane extended without bounds is height-checked even when
    /// ARKit could not classify it (its extension is a guess).
    public static func filterSettings(for source: HitSource, base: SurfaceFilterSettings) -> SurfaceFilterSettings {
        var settings = base
        if source == .infinitePlane {
            settings.heightCheckUnclassifiedPlanes = true
        }
        return settings
    }

    /// For the "put a book on it" tip: does anything look like the countertop yet?
    /// Floor unknown: any horizontal plane not classified as something else may be the countertop.
    public static func isCounterSurfaceKnown(
        rememberedY: Float?,
        planes: [SurfacePlane],
        floorY: Float?,
        settings: SurfaceFilterSettings
    ) -> Bool {
        if rememberedY != nil { return true }
        if planeCandidateY(planes: planes, floorY: floorY, settings: settings) != nil { return true }
        guard floorY == nil else { return false }
        return planes.contains { plane in
            !(plane.surfaceClass?.isNeverCounter ?? false)
        }
    }

    /// Measurement label "yaklaşık": no LiDAR, or any corner from a height fallback.
    public static func isMeasurementApproximate(hasLiDAR: Bool, sources: [HitSource]) -> Bool {
        !hasLiDAR || sources.contains { $0.isApproximate }
    }
}
