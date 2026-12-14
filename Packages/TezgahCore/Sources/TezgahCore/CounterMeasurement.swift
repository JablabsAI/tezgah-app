import Foundation

/// Measured countertop: area and edge lengths of the (cleaned) outline.
/// Named `CounterMeasurement` to avoid clashing with `Foundation.Measurement`.
public struct CounterMeasurement: Equatable {
    /// Area in m².
    public let area: Double
    /// Length of edge i (outline[i] -> outline[i+1], closing edge last), meters.
    public let edgeLengths: [Double]

    public init(area: Double, edgeLengths: [Double]) {
        self.area = area
        self.edgeLengths = edgeLengths
    }

    /// Measures a closed polygon (meters, any winding). Fewer than 3 points = zero area.
    public init(polygon: [Point2]) {
        self.area = PolygonBuilder.area(polygon)
        self.edgeLengths = polygon.count >= 2 ? CounterMeasurement.edgeLengths(polygon) : []
    }

    /// Sum of edge lengths, meters.
    public var perimeter: Double { edgeLengths.reduce(0, +) }

    /// Longest edge, meters (0 when empty).
    public var longestEdge: Double { edgeLengths.max() ?? 0 }

    /// Edge lengths of the closed polygon (last entry = closing edge).
    public static func edgeLengths(_ polygon: [Point2]) -> [Double] {
        let n = polygon.count
        guard n >= 2 else { return [] }
        return (0..<n).map { i in
            Double(Vec.distance(polygon[i], polygon[(i + 1) % n]))
        }
    }

    /// Lengths of an open polyline (while drawing: no closing edge).
    public static func segmentLengths(_ polyline: [Point2]) -> [Double] {
        guard polyline.count >= 2 else { return [] }
        return (0..<(polyline.count - 1)).map { i in
            Double(Vec.distance(polyline[i], polyline[i + 1]))
        }
    }

    /// Midpoint of each edge of the closed polygon.
    public static func edgeMidpoints(_ polygon: [Point2]) -> [Point2] {
        let n = polygon.count
        guard n >= 2 else { return [] }
        return (0..<n).map { i in (polygon[i] + polygon[(i + 1) % n]) * 0.5 }
    }
}
