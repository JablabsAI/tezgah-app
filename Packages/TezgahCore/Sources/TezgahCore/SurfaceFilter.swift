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
    /// false = such planes are accepted as-is (product decision v2-b), except right at the floor (QA-7).
    public var heightCheckUnclassifiedPlanes: Bool
    /// Floor unknown: a countertop lies this far below the hand-held camera (meters, inclusive).
    /// Keeps the floor (1.2-1.7 m below) out while the floor plane itself is not known (QA-1).
    public var counterBelowCameraMin: Float
    public var counterBelowCameraMax: Float
    /// Height-check table-classified surfaces too (0.80-1.00 m above a known floor, else the camera band):
    /// a dining / coffee table extended under the countertop is not the countertop (QA-2).
    public var heightCheckTables: Bool

    public init(
        minHeight: Float,
        maxHeight: Float,
        floorMinArea: Float,
        floorMinCameraDrop: Float,
        heightCheckUnclassifiedPlanes: Bool,
        counterBelowCameraMin: Float = 0.15,
        counterBelowCameraMax: Float = 0.90,
        heightCheckTables: Bool = false
    ) {
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.floorMinArea = floorMinArea
        self.floorMinCameraDrop = floorMinCameraDrop
        self.heightCheckUnclassifiedPlanes = heightCheckUnclassifiedPlanes
        self.counterBelowCameraMin = counterBelowCameraMin
        self.counterBelowCameraMax = counterBelowCameraMax
        self.heightCheckTables = heightCheckTables
    }

    /// Floor unknown: is a point `drop` meters below the camera in the countertop band?
    public func isInCameraBand(drop: Float) -> Bool {
        drop >= counterBelowCameraMin - 0.001 && drop <= counterBelowCameraMax + 0.001
    }
}

/// Why a tapped point is not accepted as a countertop corner.
public enum SurfaceRejection: Equatable, Sendable {
    /// Plane / mesh classification says this is not a countertop.
    case classified(SurfaceClass)
    /// Height above the floor (meters) is outside the countertop range.
    case height(Float)
    /// Floor unknown: distance below the camera (meters) is outside the countertop band.
    case cameraDrop(Float)
}

/// Why a tapped point is accepted.
public enum SurfaceAcceptance: Equatable, Hashable, Sendable {
    /// Plane or LiDAR mesh classified as table.
    case table
    /// Height above a known floor is in the countertop range.
    case heightInRange
    /// Floor unknown, but the point lies in the countertop band below the camera.
    case cameraBand
    /// Nothing to check against (filter off, unclassified plane far from the floor, no camera height).
    case unverified

    /// Something supports "this is the countertop height" (worth remembering, not "yaklaşık" by itself).
    public var isVerified: Bool { self != .unverified }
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
        floorEvidence(planes: planes, cameraY: cameraY, settings: settings).y
    }

    /// Floor height and why (diagnostics show why the floor is unknown, QA-3).
    public static func floorEvidence(planes: [SurfacePlane], cameraY: Float, settings: SurfaceFilterSettings) -> FloorEvidence {
        let classifiedFloors = planes.filter { $0.surfaceClass == .floor }
        if let lowest = classifiedFloors.map(\.y).min() {
            return .classifiedFloor(y: lowest)
        }
        let unclassified = planes.filter { $0.surfaceClass == nil || $0.surfaceClass == .unknown }
        guard !unclassified.isEmpty else { return .missing(.noCandidates) }
        let farBelow = unclassified.filter { cameraY - $0.y >= settings.floorMinCameraDrop }
        guard !farBelow.isEmpty else {
            let deepest = unclassified.map { cameraY - $0.y }.max() ?? 0
            return .missing(.notFarBelowCamera(deepestDrop: deepest))
        }
        let bigEnough = farBelow.filter { $0.areaM2 >= settings.floorMinArea }
        guard let lowest = bigEnough.map(\.y).min() else {
            let biggest = farBelow.map(\.areaM2).max() ?? 0
            return .missing(.tooSmall(biggestArea: biggest))
        }
        return .bigLowPlane(y: lowest)
    }

    /// Planes that can be the countertop or the floor: at least `minDrop` below the camera and not a
    /// ceiling. The underside of wall cabinets / the ceiling (above the camera) never count (QA-3).
    public static func planesBelowCamera(_ planes: [SurfacePlane], cameraY: Float, minDrop: Float) -> [SurfacePlane] {
        planes.filter { $0.surfaceClass != .ceiling && cameraY - $0.y >= minDrop }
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
    ///   - cameraY: camera height; used while the floor is unknown (countertop band below the camera).
    ///     nil = no band check (point accepted unverified when nothing else applies).
    public static func decide(
        pointY: Float,
        planeClass: SurfaceClass?,
        meshClass: SurfaceClass?,
        floorY: Float?,
        cameraY: Float? = nil,
        settings: SurfaceFilterSettings
    ) -> SurfaceDecision {
        // 1. Plane classification is the strongest signal.
        if let planeClass, planeClass.isNeverCounter {
            return .rejected(.classified(planeClass))
        }
        var isTable = planeClass == .table
        // 2. LiDAR mesh classification (noisier): only floor rejects, table accepts.
        if !isTable, let meshClass {
            if meshClass == .floor { return .rejected(.classified(.floor)) }
            if meshClass == .table { isTable = true }
        }
        if isTable {
            guard settings.heightCheckTables else { return .accepted(.table) }
            return heightDecision(pointY: pointY, floorY: floorY, cameraY: cameraY, settings: settings, accepted: .table)
        }
        if let floorY {
            let h = pointY - floorY
            let allowed = isHeightAllowed(pointY: pointY, floorY: floorY, minHeight: settings.minHeight, maxHeight: settings.maxHeight)
            // 3. Plane ARKit could not classify: accepted unless configured otherwise, but never right at
            //    the floor (QA-7: the floor plane itself is often unclassified).
            if planeClass == .unknown, !settings.heightCheckUnclassifiedPlanes {
                if allowed { return .accepted(.heightInRange) }
                if abs(h) < settings.minHeight / 2 { return .rejected(.height(h)) }
                return .accepted(.unverified)
            }
            // 4. Height above the floor (estimated planes / devices without classification).
            return allowed ? .accepted(.heightInRange) : .rejected(.height(h))
        }
        // 5. Floor unknown: countertop band below the camera (QA-1).
        return heightDecision(pointY: pointY, floorY: nil, cameraY: cameraY, settings: settings, accepted: .cameraBand)
    }

    /// Height range above a known floor, else the camera band, else accepted unverified.
    /// `accepted` is returned when the check passes (`.cameraBand` is used for a band pass of a
    /// non-table point; tables stay `.table`).
    private static func heightDecision(
        pointY: Float,
        floorY: Float?,
        cameraY: Float?,
        settings: SurfaceFilterSettings,
        accepted: SurfaceAcceptance
    ) -> SurfaceDecision {
        if let floorY {
            if isHeightAllowed(pointY: pointY, floorY: floorY, minHeight: settings.minHeight, maxHeight: settings.maxHeight) {
                return .accepted(accepted == .table ? .table : .heightInRange)
            }
            return .rejected(.height(pointY - floorY))
        }
        guard let cameraY else {
            return .accepted(accepted == .table ? .table : .unverified)
        }
        let drop = cameraY - pointY
        return settings.isInCameraBand(drop: drop) ? .accepted(accepted) : .rejected(.cameraDrop(drop))
    }
}

/// Where the floor height comes from, or why it is unknown (diagnostics).
public enum FloorEvidence: Equatable, Sendable {
    /// Lowest plane ARKit classified as floor.
    case classifiedFloor(y: Float)
    /// Lowest big unclassified plane far enough below the camera.
    case bigLowPlane(y: Float)
    case missing(FloorMissingReason)

    public var y: Float? {
        switch self {
        case .classifiedFloor(let y), .bigLowPlane(let y):
            return y
        case .missing:
            return nil
        }
    }
}

public enum FloorMissingReason: Equatable, Sendable {
    /// No horizontal plane that could be the floor (none at all, or all classified as something else).
    case noCandidates
    /// Planes exist, but the deepest is only this far below the camera (< `floorMinCameraDrop`).
    case notFarBelowCamera(deepestDrop: Float)
    /// Far enough below the camera, but the biggest such plane is smaller than `floorMinArea` (m²).
    case tooSmall(biggestArea: Float)
}
