import CoreGraphics
import UIKit
import TezgahCore

/// Selected mask region -> view-sized translucent image (brand accent color), drawn over the ARView.
enum SamOverlayRenderer {
    /// - Parameters:
    ///   - region: filled mask region (256 x 256 mask space).
    ///   - maskToView: mask cells -> ARView points (`SamFrameGeometry.maskToView`).
    ///   - viewSize: ARView bounds size; the image has exactly this size in points (scale 1).
    static func makeImage(
        region: BinaryMask,
        maskToView t: Affine2D,
        viewSize: CGSize,
        color: UIColor,
        alpha: CGFloat
    ) -> UIImage? {
        guard viewSize.width > 0, viewSize.height > 0, region.width > 0, region.height > 0 else { return nil }
        guard let maskImage = maskBitmap(region: region, color: color, alpha: alpha) else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: viewSize, format: format)
        let transform = CGAffineTransform(
            a: CGFloat(t.a), b: CGFloat(t.b), c: CGFloat(t.c), d: CGFloat(t.d), tx: CGFloat(t.tx), ty: CGFloat(t.ty)
        )
        let maskRect = CGRect(x: 0, y: 0, width: region.width, height: region.height)
        return renderer.image { context in
            let cg = context.cgContext
            cg.interpolationQuality = .medium
            // UIKit renderer context is y-down like the view and the mask, so the affine map applies as is.
            cg.concatenate(transform)
            UIImage(cgImage: maskImage).draw(in: maskRect)
        }
    }

    /// Mask cells -> RGBA bitmap (premultiplied), set cells in `color` at `alpha`, others clear.
    private static func maskBitmap(region: BinaryMask, color: UIColor, alpha: CGFloat) -> CGImage? {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var colorAlpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &colorAlpha) else { return nil }
        let a = min(max(alpha * colorAlpha, 0), 1)
        func byte(_ value: CGFloat) -> UInt8 {
            UInt8(min(max((value * 255).rounded(), 0), 255))
        }
        // Premultiplied alpha.
        let pr = byte(min(max(red, 0), 1) * a)
        let pg = byte(min(max(green, 0), 1) * a)
        let pb = byte(min(max(blue, 0), 1) * a)
        let pa = byte(a)

        let w = region.width
        let h = region.height
        guard let context = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        // Row 0 of the bitmap memory is the top row of the image (same as mask row 0).
        for i in 0..<(w * h) {
            let o = i * 4
            if region.cells[i] {
                pixels[o] = pr
                pixels[o + 1] = pg
                pixels[o + 2] = pb
                pixels[o + 3] = pa
            } else {
                pixels[o] = 0
                pixels[o + 1] = 0
                pixels[o + 2] = 0
                pixels[o + 3] = 0
            }
        }
        return context.makeImage()
    }
}
