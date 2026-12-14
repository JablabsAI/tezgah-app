import Foundation

/// 2D point in the horizontal plane, meters. `x` = world X, `y` = world Z (ARKit: y is up).
public typealias Point2 = SIMD2<Float>

/// 3D point / vector, meters (ARKit world or anchor-local space, y up).
public typealias Point3 = SIMD3<Float>

/// Small vector helpers on stdlib SIMD types (no `simd` module, so the package stays portable).
enum Vec {
    /// Euclidean length of a 2D vector.
    static func length(_ v: Point2) -> Float {
        (v.x * v.x + v.y * v.y).squareRoot()
    }

    /// Distance between two 2D points.
    static func distance(_ a: Point2, _ b: Point2) -> Float {
        length(a - b)
    }

    /// Euclidean length of a 3D vector.
    static func length(_ v: Point3) -> Float {
        (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot()
    }

    /// 3D cross product.
    static func cross(_ a: Point3, _ b: Point3) -> Point3 {
        Point3(
            a.y * b.z - a.z * b.y,
            a.z * b.x - a.x * b.z,
            a.x * b.y - a.y * b.x
        )
    }

    /// 3D dot product.
    static func dot(_ a: Point3, _ b: Point3) -> Float {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    /// 2D orientation test in Double precision: > 0 when o -> a -> b turns counter-clockwise
    /// (in the math sense of the (x, y) plane).
    static func cross(_ o: Point2, _ a: Point2, _ b: Point2) -> Double {
        let ax = Double(a.x) - Double(o.x)
        let ay = Double(a.y) - Double(o.y)
        let bx = Double(b.x) - Double(o.x)
        let by = Double(b.y) - Double(o.y)
        return ax * by - ay * bx
    }
}
