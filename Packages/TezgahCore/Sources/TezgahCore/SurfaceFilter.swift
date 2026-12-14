import Foundation

/// What ARKit thinks a surface is (plane classification or LiDAR mesh classification),
/// mapped to a portable type. `unknown` = ARKit could not decide (deliberately not called `none`,
/// which would be ambiguous with `Optional.none`).
public enum SurfaceClass: Equatable, Hashable, CaseIterable, Sendable {
    case unknown
    case wall
    case floor
    case ceiling
    case table
    case seat
    case window
    case door

    /// Surfaces a countertop corner is never on.
    public var isNeverCounter: Bool {
        switch self {
        case .floor, .ceiling, .seat, .wall, .window, .door:
            return true
        case .table, .unknown:
            return false
        }
    }
}

/// A detected horizontal plane: world height (y up), polygon area and its class
/// (nil when the device cannot classify planes).
public struct SurfacePlane: Equatable, Sendable {
    public var y: Float
    public var areaM2: Float
    public var surfaceClass: SurfaceClass?

    public init(y: Float, areaM2: Float, surfaceClass: SurfaceClass? = nil) {
        self.y = y
        self.areaM2 = areaM2
        self.surfaceClass = surfaceClass
    }
}

/// Tunables (values live in the app's AppConfig).
public struct SurfaceFilterSettings: Equatable, Sendable {
    /// Countertop height above the floor, meters (inclusive, 1 mm slack).
    public var minHeight: Float
    public var maxHeight: Float
    /// An unclassified plane must be at least this big to count as the floor.
    public var floorMinArea: Float
    /// ... and at least this far below the camera (a hand-held phone is much closer to the
    /// countertop; without this the countertop itself would be taken for the floor).
    public var floorMinCameraDrop: Float
    /// Also height-check taps on planes ARKit could not classify (`.none(.undetermined/.unknown)`).
    /// false = such planes are accepted as-is (product decision v2-b).
    public var heightCheckUnclassifiedPlanes: Bool

    public init(
        minHeight: Float,
        maxHeight: Float,
        floorMinArea: Float,
        floorMinCameraDrop: Float,
        heightCheckUnclassifiedPlanes: Bool
    ) {
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.floorMinArea = floorMinArea
        self.floorMinCameraDrop = floorMinCameraDrop
        self.heightCheckUnclassifiedPlanes = heightCheckUnclassifiedPlanes
    }
}

/// Why a tapped point is not accepted as a countertop corner.
public enum SurfaceRejection: Equatable, Sendable {
    /// Plane / mesh classification says this is not a countertop.
    case classified(SurfaceClass)
    /// Height above the floor (meters) is outside the countertop range.
    case height(Float)
}

/// Why a tapped point is accepted.
public enum SurfaceAcceptance: Equatable, Sendable {
    /// Plane or LiDAR mesh classified as table.
    case table
    /// Height above a known floor is in the countertop range.
    case heightInRange
    /// Nothing to check against (unclassified plane, floor not found yet, ...).
    case unverified
}

public enum SurfaceDecision: Equatable, Sendable {
    case accepted(SurfaceAcceptance)
    case rejected(SurfaceRejection)

    public var isAccepted: Bool {
        if case .accepted = self { return true }
        return false
    }
}

/// Decides whether a tapped point may be a countertop corner (v2-b). Pure logic, y is up.
public enum SurfaceFilter {
    /// Floor height, or nil while unknown.
    /// - Planes classified `.floor` win: the lowest of them (any size).
    /// - Otherwise the lowest plane that is not classified as something else, has at least
    ///   `floorMinArea` and lies at least `floorMinCameraDrop` below the camera.
    public static func floorY(planes: [SurfacePlane], cameraY: Float, settings: SurfaceFilterSettings) -> Float? {
        let classifiedFloors = planes.filter { $0.surfaceClass == .floor }
        if let lowest = classifiedFloors.map(\.y).min() {
            return lowest
        }
        return planes
            .filter { plane in
                let unclassified = plane.surfaceClass == nil || plane.surfaceClass == .unknown
                return unclassified
                    && plane.areaM2 >= settings.floorMinArea
                    && cameraY - plane.y >= settings.floorMinCameraDrop
            }
            .map(\.y)
            .min()
    }

    /// True if a point at `pointY` is at countertop height. Unknown floor: no filtering.
    public static func isHeightAllowed(pointY: Float, floorY: Float?, minHeight: Float, maxHeight: Float) -> Bool {
        guard let floorY else { return true }
        let h = pointY - floorY
        // 1 mm slack: float rounding at the exact limits.
        return h >= minHeight - 0.001 && h <= maxHeight + 0.001
    }

    /// Most frequent class among `classes` if its share is at least `minShare` (0...1), else nil.
    /// Ties are broken by `SurfaceClass.allCases` order (deterministic).
    public static func dominantClass(_ classes: [SurfaceClass], minShare: Float) -> SurfaceClass? {
        guard !classes.isEmpty else { return nil }
        var counts: [SurfaceClass: Int] = [:]
        for c in classes {
            counts[c, default: 0] += 1
        }
        var best: SurfaceClass?
        var bestCount = 0
        for c in SurfaceClass.allCases {
            let n = counts[c] ?? 0
            if n > bestCount {
                best = c
                bestCount = n
            }
        }
        guard let best else { return nil }
        let share = Float(bestCount) / Float(classes.count)
        return share >= minShare ? best : nil
    }

    /// - Parameters:
    ///   - pointY: world height of the tapped point.
    ///   - planeClass: class of the ARPlaneAnchor the raycast hit; nil when the hit is not on a plane
    ///     anchor (estimated plane) or the device cannot classify planes.
    ///   - meshClass: dominant LiDAR mesh class around the point (nil = no LiDAR / no data).
    ///   - floorY: from `floorY(planes:cameraY:settings:)`.
    public static func decide(
        pointY: Float,
        planeClass: SurfaceClass?,
        meshClass: SurfaceClass?,
        floorY: Float?,
        settings: SurfaceFilterSettings
    ) -> SurfaceDecision {
        // 1. Plane classification is the strongest signal.
        if let planeClass {
            if planeClass.isNeverCounter { return .rejected(.classified(planeClass)) }
            if planeClass == .table { return .accepted(.table) }
        }
        // 2. LiDAR mesh classification (noisier): only floor rejects, table accepts.
        if let meshClass {
            if meshClass == .floor { return .rejected(.classified(.floor)) }
            if meshClass == .table { return .accepted(.table) }
        }
        // 3. Plane ARKit could not classify: accepted unless configured otherwise.
        if planeClass == .unknown, !settings.heightCheckUnclassifiedPlanes {
            return .accepted(.unverified)
        }
        // 4. Height above the floor (fallback for estimated planes / devices without classification).
        guard let floorY else { return .accepted(.unverified) }
        if isHeightAllowed(pointY: pointY, floorY: floorY, minHeight: settings.minHeight, maxHeight: settings.maxHeight) {
            return .accepted(.heightInRange)
        }
        return .rejected(.height(pointY - floorY))
    }
}
