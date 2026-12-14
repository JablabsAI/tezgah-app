import Foundation

/// Tunables of the one-tap selection (values live in the app's AppConfig).
public struct SamSettings: Equatable, Sendable {
    /// Mask logit threshold (SAM: logit > 0 = inside).
    public var maskThreshold: Float
    /// Off-mask tap: use the nearest mask cell within this many mask cells.
    public var tapSearchRadius: Int
    /// Douglas-Peucker start tolerance, mask cells.
    public var simplifyTolerance: Float
    public var minVertices: Int
    public var maxVertices: Int
    /// Best SAM score (predicted IoU) must reach this.
    public var minScore: Float
    /// Selected region share of the whole mask.
    public var minMaskFraction: Float
    public var maxMaskFraction: Float
    /// Countertop area on the plane, m².
    public var minAreaM2: Float
    public var maxAreaM2: Float
    /// No corner farther than this from the tapped point, meters.
    public var maxDistanceFromTap: Float

    public init(
        maskThreshold: Float = 0,
        tapSearchRadius: Int = 6,
        simplifyTolerance: Float = 2.5,
        minVertices: Int = 4,
        maxVertices: Int = 12,
        minScore: Float = 0.6,
        minMaskFraction: Float = 0.005,
        maxMaskFraction: Float = 0.85,
        minAreaM2: Float = 0.05,
        maxAreaM2: Float = 15,
        maxDistanceFromTap: Float = 4
    ) {
        self.maskThreshold = maskThreshold
        self.tapSearchRadius = tapSearchRadius
        self.simplifyTolerance = simplifyTolerance
        self.minVertices = minVertices
        self.maxVertices = maxVertices
        self.minScore = minScore
        self.minMaskFraction = minMaskFraction
        self.maxMaskFraction = maxMaskFraction
        self.minAreaM2 = minAreaM2
        self.maxAreaM2 = maxAreaM2
        self.maxDistanceFromTap = maxDistanceFromTap
    }
}

/// Why a one-tap suggestion was dropped (logged; the user sees one "mark manually" message).
public enum SamRejection: Equatable, Sendable {
    case noMaskAtTap
    case lowScore(Float)
    case maskFraction(Float)
    case rayMissedPlane
    case tooFar(Float)
    case area(Float)
    case selfIntersecting
}

public struct SamOutcome: Equatable, Sendable {
    /// World corners on the tapped plane (y = planeY), mask outline order; nil when rejected.
    public let corners: [Point3]?
    public let rejection: SamRejection?
    /// Selected (filled) mask region, for the overlay; nil when nothing was found at the tap.
    public let region: BinaryMask?
    /// Simplified outline in mask cells.
    public let outline: [Point2]

    public var isAccepted: Bool { corners != nil }
}

/// Mask logits -> countertop corners on the tapped plane (pure; the app does Core ML + ARKit).
public enum SamPipeline {
    /// - Parameters:
    ///   - logits: best low-res mask, 256 x 256 row-major (mask space of `geometry`).
    ///   - score: SAM score of that mask.
    ///   - tapImage: tapped point in image pixels.
    ///   - camera: camera of the captured frame.
    ///   - planeY: world height of the tapped horizontal surface.
    ///   - tapWorld: world point under the tap.
    public static func evaluate(
        logits: [Float],
        score: Float,
        geometry: SamFrameGeometry,
        tapImage: Point2,
        camera: PinholeCamera,
        planeY: Float,
        tapWorld: Point3,
        settings: SamSettings
    ) -> SamOutcome {
        let n = SamCoords.maskSize
        let tapMask = geometry.imageToMask(tapImage)
        guard let extraction = MaskOps.extract(
            logits: logits,
            width: n,
            height: n,
            tap: tapMask,
            thresholdLogit: settings.maskThreshold,
            searchRadius: settings.tapSearchRadius,
            tolerance: settings.simplifyTolerance,
            minVertices: settings.minVertices,
            maxVertices: settings.maxVertices
        ) else {
            return SamOutcome(corners: nil, rejection: .noMaskAtTap, region: nil, outline: [])
        }

        func reject(_ reason: SamRejection) -> SamOutcome {
            SamOutcome(corners: nil, rejection: reason, region: extraction.region, outline: extraction.outline)
        }

        if score < settings.minScore { return reject(.lowScore(score)) }
        let fraction = Float(extraction.cellCount) / Float(n * n)
        if fraction < settings.minMaskFraction || fraction > settings.maxMaskFraction {
            return reject(.maskFraction(fraction))
        }

        var corners: [Point3] = []
        corners.reserveCapacity(extraction.outline.count)
        for cell in extraction.outline {
            let image = geometry.maskToImage(cell)
            guard let world = camera.intersectHorizontalPlane(imagePoint: image, planeY: planeY) else {
                return reject(.rayMissedPlane)
            }
            corners.append(world)
        }

        var maxDistance: Float = 0
        for p in corners {
            maxDistance = max(maxDistance, Vec.length(p - tapWorld))
        }
        if maxDistance > settings.maxDistanceFromTap { return reject(.tooFar(maxDistance)) }

        let local = corners.map { Point2($0.x - tapWorld.x, $0.z - tapWorld.z) }
        let area = Float(PolygonBuilder.area(local))
        if area < settings.minAreaM2 || area > settings.maxAreaM2 { return reject(.area(area)) }
        if PolygonBuilder.isSelfIntersecting(PolygonBuilder.removeDuplicates(local)) {
            return reject(.selfIntersecting)
        }
        return SamOutcome(corners: corners, rejection: nil, region: extraction.region, outline: extraction.outline)
    }
}
