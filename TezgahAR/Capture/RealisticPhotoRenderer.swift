import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import os
import UIKit
import TezgahCore

/// Realistic photo logging (Console: category "Photo"): frame size, SAM use, timings.
enum PhotoLog {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "tezgahar", category: "Photo")
}

/// Everything the background renderer needs (no ARKit / main-actor state).
/// The pixel buffer belongs to ARKit's pool: one frame held for about a second is fine.
struct RealisticPhotoInput: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer
    let width: Int
    let height: Int
    /// Clockwise quarter turns that make the sensor image upright (portrait: 1).
    let turns: Int
    let plan: PhotoPlan
    let textureURL: URL
    let textureSizeMeters: Float
    /// Object-aware SAM region (mask space) + mask -> image pixel map; nil = countertop outline only.
    let samRegion: BinaryMask?
    let maskToImage: Affine2D?
    /// Global stone brightness factor (ARKit ambient light estimate), 1 = unchanged.
    let exposure: Float
    /// v5: holes of the stone (image pixels, y down) left as camera image.
    var holePolygons: [[Point2]] = []
}

/// Result screen content: the unchanged camera image and the composite (both upright).
struct RealisticPhoto: Identifiable, @unchecked Sendable {
    let id = UUID()
    let before: UIImage
    let after: UIImage
}

enum RealisticPhotoError: Error {
    case texture
    case mask
    case render
}

/// Core Image composite: stone texture -> plane homography (CIPerspectiveTransform) -> camera light
/// (low-frequency shading + big highlights from the real countertop, TezgahCore `ShadingMap`) ->
/// grain + slight blur -> blended into the camera image through the countertop mask (outline ∩ SAM
/// region, feathered). Runs off the main thread with its own CIContext.
///
/// Coordinates: TezgahCore works in image pixels with y down; Core Image has y up, so a pixel point
/// (x, y) is (x, height - y) here. Light maps are rendered and rebuilt with the same row order, so
/// their orientation does not matter.
enum RealisticPhotoRenderer {
    static func render(_ input: RealisticPhotoInput) throws -> RealisticPhoto {
        let start = DispatchTime.now().uptimeNanoseconds
        let context = CIContext(options: [.cacheIntermediates: false])
        let w = CGFloat(input.width)
        let h = CGFloat(input.height)
        let extent = CGRect(x: 0, y: 0, width: w, height: h)
        let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: extent)

        let camera = CIImage(cvPixelBuffer: input.pixelBuffer)

        // 1) Countertop mask: outline (antialiased) ∩ object-aware SAM region.
        guard var mask = polygonMask(
            input.plan.imagePolygon, holes: input.holePolygons, width: input.width, height: input.height
        ) else {
            throw RealisticPhotoError.mask
        }
        if let region = input.samRegion, let maskToImage = input.maskToImage,
           let sam = samMask(region, maskToImage: maskToImage, imageHeight: h) {
            // Opaque black outside both masks so the multiply is a plain product.
            let samOpaque = sam.composited(over: black)
            mask = samOpaque.applyingFilter("CIMultiplyCompositing", parameters: [
                kCIInputBackgroundImageKey: mask.composited(over: black),
            ]).cropped(to: extent)
        }
        let feathered = mask.clampedToExtent()
            .applyingGaussianBlur(sigma: AppConfig.photoMaskFeather)
            .cropped(to: extent)

        // 2) Light maps from the camera image (small, CPU, TezgahCore).
        let lowScale = CGFloat(AppConfig.photoLightMapSize) / max(w, h)
        let lowWidth = max(8, Int((w * lowScale).rounded()))
        let lowHeight = max(8, Int((h * lowScale).rounded()))
        let luma = camera.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0),
            "inputGVector": CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0),
            "inputBVector": CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
        ])
        let lumaValues = renderRed(luma, context: context, sourceSize: extent.size, width: lowWidth, height: lowHeight)
        let maskValues = renderRed(mask.composited(over: black), context: context, sourceSize: extent.size,
                                   width: lowWidth, height: lowHeight)
        let shading = ShadingMap.compute(
            luma: lumaValues,
            mask: maskValues.map { min(max($0, 0), 1) },
            width: lowWidth,
            height: lowHeight,
            settings: AppConfig.shadingSettings
        )
        if shading == nil {
            PhotoLog.logger.info("no light map (empty mask or black image): flat light")
        }

        // 3) Stone texture on the plane, warped into the image.
        guard let warped = warpedTexture(input: input, extent: extent) else { throw RealisticPhotoError.texture }

        // 4) Light transfer: stone x gain (x exposure) + highlights.
        var stone = warped
        let exposure = CGFloat(input.exposure)
        if let shading {
            let gain = mapImage(shading.gain.map { $0 * input.exposure }, width: lowWidth, height: lowHeight, to: extent)
            let highlight = mapImage(shading.highlight, width: lowWidth, height: lowHeight, to: extent)
            if let gain {
                stone = gain.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: stone])
            }
            if let highlight {
                stone = highlight.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: stone])
            }
        } else if exposure != 1 {
            stone = stone.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: exposure, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: exposure, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: exposure, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
        }

        // 5) Match the camera: slight softness + grain.
        stone = stone.clampedToExtent().applyingGaussianBlur(sigma: AppConfig.photoStoneBlur).cropped(to: extent)
        if AppConfig.photoGrain > 0, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage {
            let a = CGFloat(AppConfig.photoGrain)
            // Monochrome noise from the red channel, centered on 0.
            let grain = noise.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: a, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: a, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: a, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: -a / 2, y: -a / 2, z: -a / 2, w: 1),
            ]).cropped(to: extent)
            stone = grain.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: stone])
        }

        // 6) Into the camera image through the feathered mask, then upright.
        let composite = stone.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: camera,
            kCIInputMaskImageKey: feathered,
        ]).cropped(to: extent)
        let orientation = SamSegmenter.orientation(forTurns: input.turns)
        guard let after = makeImage(composite.oriented(orientation), context: context),
              let before = makeImage(camera.oriented(orientation), context: context)
        else { throw RealisticPhotoError.render }
        PhotoLog.logger.info("realistic photo \(input.width)x\(input.height) in \(SamLog.ms(since: start)) ms, sam=\(input.samRegion != nil), light=\(shading != nil)")
        return RealisticPhoto(before: before, after: after)
    }

    // MARK: Masks

    /// Countertop outline (image pixels, y down) filled white on black, holes black again (v5), image
    /// size, no color management.
    private static func polygonMask(_ polygon: [Point2], holes: [[Point2]], width: Int, height: Int) -> CIImage? {
        guard polygon.count >= 3, width > 0, height > 0 else { return nil }
        guard let cg = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        let h = CGFloat(height)
        cg.setFillColor(gray: 0, alpha: 1)
        cg.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Bitmap contexts are y-up like Core Image: pixel (x, y) -> (x, h - y).
        let path = CGMutablePath()
        path.addLines(between: polygon.map { CGPoint(x: CGFloat($0.x), y: h - CGFloat($0.y)) })
        path.closeSubpath()
        cg.addPath(path)
        cg.setFillColor(gray: 1, alpha: 1)
        cg.fillPath()
        cg.setFillColor(gray: 0, alpha: 1)
        for hole in holes where hole.count >= 3 {
            let holePath = CGMutablePath()
            holePath.addLines(between: hole.map { CGPoint(x: CGFloat($0.x), y: h - CGFloat($0.y)) })
            holePath.closeSubpath()
            cg.addPath(holePath)
            cg.fillPath()
        }
        guard let image = cg.makeImage() else { return nil }
        return CIImage(cgImage: image, options: [.colorSpace: NSNull()])
    }

    /// SAM region (mask cells, y down) -> image-sized CIImage (white = countertop), softened edges.
    private static func samMask(_ region: BinaryMask, maskToImage: Affine2D, imageHeight: CGFloat) -> CIImage? {
        let mw = region.width
        let mh = region.height
        guard mw > 0, mh > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: mw * mh)
        for i in 0..<(mw * mh) where region.cells[i] { bytes[i] = 255 }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(
                width: mw,
                height: mh,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: mw,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              )
        else { return nil }
        // CI mask coords (y up) -> mask cells (y down) -> image pixels (y down) -> CI image coords (y up).
        let flipMask = Affine2D(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: Float(mh))
        let flipImage = Affine2D(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: Float(imageHeight))
        let t = flipMask.then(maskToImage).then(flipImage)
        let transform = CGAffineTransform(
            a: CGFloat(t.a), b: CGFloat(t.b), c: CGFloat(t.c), d: CGFloat(t.d), tx: CGFloat(t.tx), ty: CGFloat(t.ty)
        )
        // One mask cell is several image pixels: blur by about half a cell against blocky steps.
        let cellSize = Double(max(abs(t.a) + abs(t.c), abs(t.b) + abs(t.d)))
        let mask = CIImage(cgImage: image, options: [.colorSpace: NSNull()])
            .transformed(by: transform)
        return mask.applyingGaussianBlur(sigma: max(1, cellSize * 0.4))
    }

    // MARK: Light maps

    /// `image` (sourceSize, origin 0) scaled to width x height, red channel as Float (working space).
    private static func renderRed(
        _ image: CIImage,
        context: CIContext,
        sourceSize: CGSize,
        width: Int,
        height: Int
    ) -> [Float] {
        let sx = CGFloat(width) / sourceSize.width
        let sy = CGFloat(height) / sourceSize.height
        // Pre-blur by about one target pixel, then scale: an area-like average without aliasing.
        let small = image.clampedToExtent()
            .applyingGaussianBlur(sigma: Double(0.5 / min(sx, sy)))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        var rgba = [Float](repeating: 0, count: width * height * 4)
        rgba.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            context.render(
                small,
                toBitmap: base,
                rowBytes: width * 4 * MemoryLayout<Float>.size,
                bounds: CGRect(x: 0, y: 0, width: width, height: height),
                format: .RGBAf,
                colorSpace: nil
            )
        }
        var red = [Float](repeating: 0, count: width * height)
        for i in 0..<(width * height) { red[i] = rgba[i * 4] }
        return red
    }

    /// Low-res gray values -> image-sized CIImage (bilinear upscale of a smooth map).
    // TODO(mac): `render(_:toBitmap:...)` and `CIImage(bitmapData:...)` must use the same row order (both
    // top row first), else the light map comes back upside down: put a dark object's shadow / a bright
    // window reflection on the countertop and check the photo has it in the same place on the stone.
    private static func mapImage(_ values: [Float], width: Int, height: Int, to extent: CGRect) -> CIImage? {
        guard values.count == width * height else { return nil }
        var rgba = [Float](repeating: 1, count: width * height * 4)
        for i in 0..<(width * height) {
            rgba[i * 4] = values[i]
            rgba[i * 4 + 1] = values[i]
            rgba[i * 4 + 2] = values[i]
        }
        let data = rgba.withUnsafeBufferPointer { Data(buffer: $0) }
        let small = CIImage(
            bitmapData: data,
            bytesPerRow: width * 4 * MemoryLayout<Float>.size,
            size: CGSize(width: width, height: height),
            format: .RGBAf,
            colorSpace: nil
        )
        let scale = CGAffineTransform(scaleX: extent.width / CGFloat(width), y: extent.height / CGFloat(height))
        return small.clampedToExtent().transformed(by: scale).cropped(to: extent)
    }

    // MARK: Texture

    /// Mirrored tiles of the catalog texture over the plan's rectangle, warped to the image by the
    /// rectangle's four projected corners (= the plane -> image homography).
    private static func warpedTexture(input: RealisticPhotoInput, extent: CGRect) -> CIImage? {
        guard let source = CIImage(contentsOf: input.textureURL) else { return nil }
        let plan = input.plan
        let texWidth = source.extent.width
        let texHeight = source.extent.height
        guard texWidth > 0, texHeight > 0 else { return nil }
        let tile = CGFloat(max(input.textureSizeMeters, 0.01))
        let spanU = CGFloat(plan.uMax - plan.uMin)
        let spanV = CGFloat(plan.vMax - plan.vMin)
        guard spanU > 0, spanV > 0 else { return nil }

        // Texture resolution: no finer than the image needs, never above the file's, <= 6000 px per side.
        var ppm = CGFloat(PhotoGeometry.texturePixelsPerMeter(
            native: Float(texWidth / tile),
            imagePixelsPerMeter: plan.maxPixelsPerMeter,
            oversample: AppConfig.photoTextureOversample
        ))
        ppm = min(ppm, 6000 / max(spanU, spanV))
        let tilePixels = max(16, (tile * ppm).rounded())
        ppm = tilePixels / tile

        // One tile, tilePixels x tilePixels (a non-square file is stretched to the square tile).
        let scale = tilePixels / texHeight
        var oneTile = source.applyingFilter("CILanczosScaleTransform", parameters: [
            kCIInputScaleKey: scale,
            kCIInputAspectRatioKey: texHeight / texWidth,
        ])
        oneTile = oneTile.transformed(by: CGAffineTransform(translationX: -oneTile.extent.minX, y: -oneTile.extent.minY))
        let tileRect = CGRect(x: 0, y: 0, width: tilePixels, height: tilePixels)
        oneTile = oneTile.clampedToExtent().cropped(to: tileRect)

        // 2 x 2 mirrored block (same phase as the live mesh's mirrorRepeat sampler), tiled forever.
        let t = tilePixels
        let mirrorX = oneTile.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * t, ty: 0))
        let mirrorY = oneTile.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 2 * t))
        let mirrorXY = oneTile.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 2 * t, ty: 2 * t))
        let block = oneTile.composited(over: mirrorX).composited(over: mirrorY).composited(over: mirrorXY)
            .cropped(to: CGRect(x: 0, y: 0, width: 2 * t, height: 2 * t))
        let tiled = block.applyingFilter("CIAffineTile", parameters: [
            kCIInputTransformKey: NSValue(cgAffineTransform: .identity),
        ])

        // The plan's rectangle in texture pixels (u -> x, v -> y), moved to the origin.
        let crop = CGRect(
            x: CGFloat(plan.uMin) * ppm,
            y: CGFloat(plan.vMin) * ppm,
            width: spanU * ppm,
            height: spanV * ppm
        )
        let rect = tiled.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))

        // Corners: (uMin, vMin) = bottom-left, (uMax, vMin) = bottom-right, (uMax, vMax) = top-right,
        // (uMin, vMax) = top-left of the texture image (Core Image y up).
        // TODO(mac): the stone in the photo lies exactly on the drawn countertop (not mirrored / twisted /
        // shifted) — compare with the live AR stone; if it is flipped, swap the top / bottom corner pairs.
        let c = plan.rectCorners
        guard c.count == 4 else { return nil }
        func vector(_ p: Point2) -> CIVector {
            CIVector(x: CGFloat(p.x), y: extent.height - CGFloat(p.y))
        }
        return rect.applyingFilter("CIPerspectiveTransform", parameters: [
            "inputBottomLeft": vector(c[0]),
            "inputBottomRight": vector(c[1]),
            "inputTopRight": vector(c[2]),
            "inputTopLeft": vector(c[3]),
        ]).cropped(to: extent)
    }

    // MARK: Output

    private static func makeImage(_ image: CIImage, context: CIContext) -> UIImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space)
        else { return nil }
        return UIImage(cgImage: cg)
    }
}
