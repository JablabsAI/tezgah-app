import Foundation

/// 2D affine transform with CoreGraphics `CGAffineTransform` semantics (pure Swift):
///   x' = a * x + c * y + tx
///   y' = b * x + d * y + ty
public struct Affine2D: Equatable, Sendable {
    public var a: Float
    public var b: Float
    public var c: Float
    public var d: Float
    public var tx: Float
    public var ty: Float

    public init(a: Float, b: Float, c: Float, d: Float, tx: Float, ty: Float) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.tx = tx
        self.ty = ty
    }

    public static let identity = Affine2D(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public static func scale(_ sx: Float, _ sy: Float) -> Affine2D {
        Affine2D(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0)
    }

    public func apply(_ p: Point2) -> Point2 {
        Point2(a * p.x + c * p.y + tx, b * p.x + d * p.y + ty)
    }

    /// Applies `self` first, then `next` (like `CGAffineTransform.concatenating`).
    public func then(_ next: Affine2D) -> Affine2D {
        Affine2D(
            a: a * next.a + b * next.c,
            b: a * next.b + b * next.d,
            c: c * next.a + d * next.c,
            d: c * next.b + d * next.d,
            tx: tx * next.a + ty * next.c + next.tx,
            ty: tx * next.b + ty * next.d + next.ty
        )
    }

    /// Inverse, or nil when (nearly) singular.
    public func inverted() -> Affine2D? {
        let det = Double(a) * Double(d) - Double(b) * Double(c)
        guard abs(det) > 1e-12 else { return nil }
        let ia = Double(d) / det
        let ib = -Double(b) / det
        let ic = -Double(c) / det
        let id = Double(a) / det
        let itx = -(ia * Double(tx) + ic * Double(ty))
        let ity = -(ib * Double(tx) + id * Double(ty))
        return Affine2D(a: Float(ia), b: Float(ib), c: Float(ic), d: Float(id), tx: Float(itx), ty: Float(ity))
    }
}

/// Coordinate spaces of the one-tap selection (SAM 2.1, see docs/SAM_SPEC.md):
///  - view: ARView points (y down)
///  - image: camera image pixels (`ARFrame.capturedImage`, sensor orientation, y down), [0,w] x [0,h]
///  - upright: image turned by `turns` x 90 degrees clockwise so it looks like the screen
///  - model: SAM input, the upright image **stretched** (no aspect, no padding) to 1024 x 1024
///  - mask: 256 x 256 low-res mask = model / 4
/// All maps are affine; cell i of the mask covers model [4i, 4i + 4).
public enum SamCoords {
    public static let modelSize = 1024
    public static let maskSize = 256

    /// Clockwise quarter turns that make the camera image upright, from the direction (dx, dy)
    /// in view points (y down) of the image's +x axis.
    public static func quarterTurns(imageXAxisInView dx: Float, _ dy: Float) -> Int {
        if abs(dx) >= abs(dy) {
            return dx >= 0 ? 0 : 2
        }
        return dy >= 0 ? 1 : 3
    }

    /// (width, height) after `turns` clockwise quarter turns.
    public static func rotatedSize(width: Int, height: Int, turns: Int) -> (width: Int, height: Int) {
        normalized(turns) % 2 == 0 ? (width, height) : (height, width)
    }

    static func normalized(_ turns: Int) -> Int {
        ((turns % 4) + 4) % 4
    }

    /// Upright -> image map (inverse of the clockwise rotation) for a `width` x `height` image.
    public static func uprightToImage(width: Float, height: Float, turns: Int) -> Affine2D {
        switch normalized(turns) {
        case 0:
            return .identity
        case 1:
            // image = (v, h - u)
            return Affine2D(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: height)
        case 2:
            // image = (w - u, h - v)
            return Affine2D(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height)
        default:
            // image = (w - v, u)
            return Affine2D(a: 0, b: 1, c: -1, d: 0, tx: width, ty: 0)
        }
    }

    /// Image -> upright map (clockwise rotation by `turns` quarter turns).
    public static func imageToUpright(width: Float, height: Float, turns: Int) -> Affine2D {
        switch normalized(turns) {
        case 0:
            return .identity
        case 1:
            // upright = (h - y, x)
            return Affine2D(a: 0, b: 1, c: -1, d: 0, tx: height, ty: 0)
        case 2:
            // upright = (w - x, h - y)
            return Affine2D(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height)
        default:
            // upright = (y, w - x)
            return Affine2D(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: width)
        }
    }
}

/// Everything needed to move points between the spaces of one captured frame (see `SamCoords`).
public struct SamFrameGeometry: Equatable, Sendable {
    public let imageWidth: Float
    public let imageHeight: Float
    public let viewWidth: Float
    public let viewHeight: Float
    /// Clockwise quarter turns image -> upright (portrait back camera: 1).
    public let turns: Int
    public let uprightWidth: Float
    public let uprightHeight: Float

    public let imageToView: Affine2D
    public let viewToImage: Affine2D
    public let imageToModel: Affine2D
    public let modelToImage: Affine2D
    public let maskToView: Affine2D

    /// - Parameter displayTransform: normalized image -> normalized view coordinates (both [0,1],
    ///   y down), i.e. `ARFrame.displayTransform(for:viewportSize:)` as a pure affine.
    /// - Returns nil when a size is not positive or the transform is singular.
    public init?(
        imageWidth: Float,
        imageHeight: Float,
        viewWidth: Float,
        viewHeight: Float,
        displayTransform: Affine2D
    ) {
        guard imageWidth > 0, imageHeight > 0, viewWidth > 0, viewHeight > 0 else { return nil }
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.viewWidth = viewWidth
        self.viewHeight = viewHeight

        let toView = Affine2D.scale(1 / imageWidth, 1 / imageHeight)
            .then(displayTransform)
            .then(.scale(viewWidth, viewHeight))
        guard let fromView = toView.inverted() else { return nil }
        imageToView = toView
        viewToImage = fromView

        // Direction of the image +x axis on the screen decides the rotation.
        let turns = SamCoords.quarterTurns(imageXAxisInView: toView.a, toView.b)
        self.turns = turns
        let uw = turns % 2 == 0 ? imageWidth : imageHeight
        let uh = turns % 2 == 0 ? imageHeight : imageWidth
        uprightWidth = uw
        uprightHeight = uh

        let model = Float(SamCoords.modelSize)
        let toModel = SamCoords.imageToUpright(width: imageWidth, height: imageHeight, turns: turns)
            .then(.scale(model / uw, model / uh))
        let fromModel = Affine2D.scale(uw / model, uh / model)
            .then(SamCoords.uprightToImage(width: imageWidth, height: imageHeight, turns: turns))
        imageToModel = toModel
        modelToImage = fromModel

        let maskScale = Float(SamCoords.modelSize) / Float(SamCoords.maskSize)
        maskToView = Affine2D.scale(maskScale, maskScale).then(fromModel).then(toView)
    }

    public func maskToImage(_ p: Point2) -> Point2 {
        let scale = Float(SamCoords.modelSize) / Float(SamCoords.maskSize)
        return modelToImage.apply(p * scale)
    }

    public func imageToMask(_ p: Point2) -> Point2 {
        let scale = Float(SamCoords.maskSize) / Float(SamCoords.modelSize)
        return imageToModel.apply(p) * scale
    }
}

/// Pinhole camera of one frame: intrinsics in image pixels + pose in world space.
/// ARKit camera space: x right, y up, z backward, relative to the sensor (landscape) image;
/// image u grows along camera +x, image v along camera -y; the camera looks down -z.
public struct PinholeCamera: Equatable, Sendable {
    public var fx: Float
    public var fy: Float
    public var cx: Float
    public var cy: Float
    /// Camera axes in world space (columns 0, 1, 2 of `ARCamera.transform`) and position (column 3).
    public var right: Point3
    public var up: Point3
    public var back: Point3
    public var position: Point3

    public init(fx: Float, fy: Float, cx: Float, cy: Float, right: Point3, up: Point3, back: Point3, position: Point3) {
        self.fx = fx
        self.fy = fy
        self.cx = cx
        self.cy = cy
        self.right = right
        self.up = up
        self.back = back
        self.position = position
    }

    /// World-space direction (not normalized) of the ray through an image pixel.
    public func rayDirection(throughImagePoint p: Point2) -> Point3 {
        let xn = (p.x - cx) / fx
        let yn = (p.y - cy) / fy
        return right * xn - up * yn - back
    }

    /// Where the ray through an image pixel meets the horizontal plane y = `planeY`;
    /// nil if parallel or behind the camera.
    public func intersectHorizontalPlane(imagePoint p: Point2, planeY: Float) -> Point3? {
        Ray3.intersectHorizontalPlane(origin: position, direction: rayDirection(throughImagePoint: p), planeY: planeY)
    }
}

public enum Ray3 {
    /// origin + t * direction with y = planeY and t > 0; nil if parallel or behind the origin.
    public static func intersectHorizontalPlane(origin: Point3, direction: Point3, planeY: Float) -> Point3? {
        guard abs(direction.y) > 1e-9 else { return nil }
        let t = (planeY - origin.y) / direction.y
        guard t > 0, t.isFinite else { return nil }
        return origin + direction * t
    }
}

/// IEEE 754 binary16 -> Float without the `Float16` type (Core ML FLOAT16 outputs).
public enum HalfFloat {
    public static func toFloat(_ bits: UInt16) -> Float {
        let sign: UInt32 = UInt32(bits & 0x8000) << 16
        let exponent = Int((bits >> 10) & 0x1F)
        let mantissa = UInt32(bits & 0x3FF)
        if exponent == 0 {
            // Zero / subnormal: mantissa * 2^-24.
            let value = Float(mantissa) * Float(sign: .plus, exponent: -24, significand: 1)
            return sign != 0 ? -value : value
        }
        if exponent == 0x1F {
            return Float(bitPattern: sign | 0x7F80_0000 | (mantissa << 13))
        }
        let e32 = UInt32(exponent - 15 + 127)
        return Float(bitPattern: sign | (e32 << 23) | (mantissa << 13))
    }
}
