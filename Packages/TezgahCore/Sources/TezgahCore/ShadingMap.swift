import Foundation

/// Light transfer tunables of the realistic photo (values live in the app's AppConfig).
public struct ShadingSettings: Equatable, Sendable {
    /// Low-frequency shading blur radius as a share of the map's short side (0.03-0.05).
    public var shadingRadiusFraction: Float
    /// gain = (smooth luminance / mean)^exponent (< 1 softens the transfer).
    public var exponent: Float
    public var minGain: Float
    public var maxGain: Float
    /// Highlight blur radius as a share of the short side: removes small speckles (granite dots) so
    /// only big bright patches (window reflections) carry over.
    public var highlightRadiusFraction: Float
    /// A highlight starts at this multiple of the mean luminance ...
    public var highlightThreshold: Float
    /// ... and adds this share of the excess.
    public var highlightStrength: Float

    public init(
        shadingRadiusFraction: Float = 0.04,
        exponent: Float = 0.8,
        minGain: Float = 0.45,
        maxGain: Float = 1.6,
        highlightRadiusFraction: Float = 0.012,
        highlightThreshold: Float = 1.3,
        highlightStrength: Float = 0.6
    ) {
        self.shadingRadiusFraction = shadingRadiusFraction
        self.exponent = exponent
        self.minGain = minGain
        self.maxGain = maxGain
        self.highlightRadiusFraction = highlightRadiusFraction
        self.highlightThreshold = highlightThreshold
        self.highlightStrength = highlightStrength
    }
}

/// Low-resolution light maps (row-major, same size as the input).
public struct ShadingResult: Equatable, Sendable {
    public let width: Int
    public let height: Int
    /// Multiplier for the stone color (1 outside the mask).
    public let gain: [Float]
    /// Additive highlight (linear luminance units, 0 outside the mask).
    public let highlight: [Float]
    /// Mean luminance inside the mask.
    public let mean: Float
}

/// Transfers the real countertop's light (shadows, gradients, big reflections) onto the stone:
/// computed on a small luminance / mask map (a few hundred pixels wide), then scaled up by the app.
public enum ShadingMap {
    /// Weighted mean Σ v·w / Σ w; nil when Σ w is ~0.
    public static func maskedMean(_ values: [Float], weights: [Float]) -> Float? {
        guard values.count == weights.count else { return nil }
        var sum = 0.0
        var weight = 0.0
        for i in values.indices {
            sum += Double(values[i]) * Double(weights[i])
            weight += Double(weights[i])
        }
        guard weight > 1e-9 else { return nil }
        return Float(sum / weight)
    }

    /// One separable box blur pass (window 2r+1, shrinking at the borders).
    public static func boxBlur(_ values: [Float], width: Int, height: Int, radius: Int) -> [Float] {
        guard radius > 0, width > 0, height > 0, values.count == width * height else { return values }
        var tmp = [Float](repeating: 0, count: values.count)
        // Horizontal.
        var prefix = [Double](repeating: 0, count: width + 1)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width { prefix[x + 1] = prefix[x] + Double(values[row + x]) }
            for x in 0..<width {
                let lo = max(0, x - radius)
                let hi = min(width - 1, x + radius)
                tmp[row + x] = Float((prefix[hi + 1] - prefix[lo]) / Double(hi - lo + 1))
            }
        }
        // Vertical.
        var out = [Float](repeating: 0, count: values.count)
        var column = [Double](repeating: 0, count: height + 1)
        for x in 0..<width {
            for y in 0..<height { column[y + 1] = column[y] + Double(tmp[y * width + x]) }
            for y in 0..<height {
                let lo = max(0, y - radius)
                let hi = min(height - 1, y + radius)
                out[y * width + x] = Float((column[hi + 1] - column[lo]) / Double(hi - lo + 1))
            }
        }
        return out
    }

    /// Three box passes ≈ Gaussian.
    public static func smooth(_ values: [Float], width: Int, height: Int, radius: Int) -> [Float] {
        var v = values
        for _ in 0..<3 { v = boxBlur(v, width: width, height: height, radius: radius) }
        return v
    }

    /// Normalized convolution: smooth(v·m) / smooth(m), so luminance outside the mask (the wall, the
    /// objects on the counter) does not bleed into the countertop's shading. Cells with almost no mask
    /// weight nearby get `fallback`.
    public static func maskedSmooth(
        _ values: [Float],
        mask: [Float],
        width: Int,
        height: Int,
        radius: Int,
        fallback: Float
    ) -> [Float] {
        let weighted = zip(values, mask).map { $0 * $1 }
        let num = smooth(weighted, width: width, height: height, radius: radius)
        let den = smooth(mask, width: width, height: height, radius: radius)
        return zip(num, den).map { $1 > 1e-4 ? $0 / $1 : fallback }
    }

    /// Radius in cells for a share of the short side.
    public static func radius(fraction: Float, width: Int, height: Int) -> Int {
        max(0, Int((fraction * Float(min(width, height))).rounded()))
    }

    /// - Parameters:
    ///   - luma: luminance (linear) of the camera image, scaled down.
    ///   - mask: countertop mask 0...1 at the same size.
    /// - Returns: gain = clamp((maskedSmooth(L) / mean)^exponent) and highlight = strength ·
    ///   max(0, maskedSmooth_small(L) − threshold · mean) inside the mask; nil without mask / light.
    public static func compute(
        luma: [Float],
        mask: [Float],
        width: Int,
        height: Int,
        settings: ShadingSettings
    ) -> ShadingResult? {
        guard width > 0, height > 0, luma.count == width * height, mask.count == luma.count else { return nil }
        guard let mean = maskedMean(luma, weights: mask), mean > 1e-4 else { return nil }
        let shadingRadius = radius(fraction: settings.shadingRadiusFraction, width: width, height: height)
        let highlightRadius = radius(fraction: settings.highlightRadiusFraction, width: width, height: height)
        let low = maskedSmooth(luma, mask: mask, width: width, height: height, radius: shadingRadius, fallback: mean)
        let mid = maskedSmooth(luma, mask: mask, width: width, height: height, radius: highlightRadius, fallback: mean)
        var gain = [Float](repeating: 1, count: luma.count)
        var highlight = [Float](repeating: 0, count: luma.count)
        let threshold = settings.highlightThreshold * mean
        for i in luma.indices where mask[i] > 0 {
            let ratio = max(low[i] / mean, 1e-4)
            gain[i] = min(max(Float(pow(Double(ratio), Double(settings.exponent))), settings.minGain), settings.maxGain)
            highlight[i] = settings.highlightStrength * max(0, mid[i] - threshold)
        }
        return ShadingResult(width: width, height: height, gain: gain, highlight: highlight, mean: mean)
    }
}
