import CoreGraphics
import CoreImage
import CoreML
import CoreVideo
import Foundation
import ImageIO
import os
import TezgahCore

/// Logging for the one-tap selection (timings in ms, rejection reasons).
enum SamLog {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "tezgahar", category: "SAM")

    /// Milliseconds since `start` (`DispatchTime.now().uptimeNanoseconds`).
    static func ms(since start: UInt64) -> Int {
        Int((DispatchTime.now().uptimeNanoseconds &- start) / 1_000_000)
    }
}

enum SamError: Error, Equatable {
    case loadFailed
    case imagePreparationFailed
    case badOutput(String)
}

/// Image encoder outputs of one camera frame (input of the mask decoder).
final class SamEmbeddings: @unchecked Sendable {
    let imageEmbedding: MLFeatureValue
    let featsS0: MLFeatureValue
    let featsS1: MLFeatureValue

    init(imageEmbedding: MLFeatureValue, featsS0: MLFeatureValue, featsS1: MLFeatureValue) {
        self.imageEmbedding = imageEmbedding
        self.featsS0 = featsS0
        self.featsS1 = featsS1
    }
}

/// Best low-res mask of one point prompt.
struct SamMask: Sendable {
    /// 256 x 256 logits, row-major (SamCoords mask space).
    let logits: [Float]
    let score: Float
    let index: Int
}

/// SAM 2.1 Tiny (Apple Core ML conversion, FLOAT16; docs/SAM_SPEC.md) without Xcode's generated model
/// classes: `MLModel(contentsOf:)` + `MLDictionaryFeatureProvider` + feature names, so the app builds
/// and runs without the (git-ignored) model packages; then the one-tap button is simply hidden.
/// Heavy work runs on a private serial queue; the public API is async.
final class SamSegmenter: @unchecked Sendable {
    enum ModelName {
        static let imageEncoder = "SAM2_1TinyImageEncoderFLOAT16"
        static let promptEncoder = "SAM2_1TinyPromptEncoderFLOAT16"
        static let maskDecoder = "SAM2_1TinyMaskDecoderFLOAT16"
    }

    /// Feature names read from the model.mlmodel files (docs/SAM_SPEC.md).
    enum Feature {
        static let image = "image"
        static let imageEmbedding = "image_embedding"
        static let featsS0 = "feats_s0"
        static let featsS1 = "feats_s1"
        static let points = "points"
        static let labels = "labels"
        /// Prompt encoder output (plural) ...
        static let sparseEmbeddings = "sparse_embeddings"
        static let denseEmbeddings = "dense_embeddings"
        /// ... mask decoder input (singular).
        static let sparseEmbedding = "sparse_embedding"
        static let denseEmbedding = "dense_embedding"
        static let lowResMasks = "low_res_masks"
        static let scores = "scores"
    }

    /// Compiled models in the app bundle (Xcode compiles .mlpackage -> .mlmodelc); nil when
    /// one-tap selection is off or any model is missing.
    static func makeIfAvailable(bundle: Bundle = .main) -> SamSegmenter? {
        guard AppConfig.samEnabled else { return nil }
        guard let encoder = bundle.url(forResource: ModelName.imageEncoder, withExtension: "mlmodelc"),
              let prompt = bundle.url(forResource: ModelName.promptEncoder, withExtension: "mlmodelc"),
              let decoder = bundle.url(forResource: ModelName.maskDecoder, withExtension: "mlmodelc")
        else {
            SamLog.logger.info("SAM models not in the bundle: one-tap selection hidden")
            return nil
        }
        return SamSegmenter(encoderURL: encoder, promptURL: prompt, decoderURL: decoder)
    }

    private struct Models {
        let encoder: MLModel
        let prompt: MLModel
        let decoder: MLModel
    }

    private let encoderURL: URL
    private let promptURL: URL
    private let decoderURL: URL
    private let queue = DispatchQueue(label: "tezgah.sam", qos: .userInitiated)
    /// One CIContext for the app lifetime (thread-safe).
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    // Only touched on `queue`.
    private var models: Models?
    private var loadFailed = false

    private init(encoderURL: URL, promptURL: URL, decoderURL: URL) {
        self.encoderURL = encoderURL
        self.promptURL = promptURL
        self.decoderURL = decoderURL
    }

    // MARK: Loading

    /// Loads the three models once (in the background); false if they cannot be loaded.
    func preload() async -> Bool {
        do {
            try await onQueue { _ = try self.loadedModels() }
            return true
        } catch {
            return false
        }
    }

    /// Call on `queue` only.
    private func loadedModels() throws -> Models {
        if let models { return models }
        if loadFailed { throw SamError.loadFailed }
        let start = DispatchTime.now().uptimeNanoseconds
        let configuration = MLModelConfiguration()
        // Same as the official sam2-studio sample (FLOAT16 models).
        configuration.computeUnits = .cpuAndGPU
        do {
            let loaded = Models(
                encoder: try MLModel(contentsOf: encoderURL, configuration: configuration),
                prompt: try MLModel(contentsOf: promptURL, configuration: configuration),
                decoder: try MLModel(contentsOf: decoderURL, configuration: configuration)
            )
            models = loaded
            SamLog.logger.info("SAM models loaded in \(SamLog.ms(since: start)) ms")
            return loaded
        } catch {
            loadFailed = true
            SamLog.logger.error("SAM model load failed: \(String(describing: error), privacy: .public)")
            throw SamError.loadFailed
        }
    }

    private func onQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            queue.async {
                do {
                    continuation.resume(returning: try work())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: Image preparation

    /// `ARFrame.capturedImage` (YCbCr, sensor orientation) -> turned upright by `turns` clockwise
    /// quarter turns -> **stretched** to 1024 x 1024 (no aspect, no padding; like sam2-studio) ->
    /// 32BGRA pixel buffer. Synchronous and quick (GPU), so the caller can release the AR frame at once.
    func makeModelInput(from captured: CVPixelBuffer, turns: Int) throws -> CVPixelBuffer {
        let start = DispatchTime.now().uptimeNanoseconds
        let size = SamCoords.modelSize
        var image = CIImage(cvPixelBuffer: captured).oriented(Self.orientation(forTurns: turns))
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { throw SamError.imagePreparationFailed }
        let target = CGRect(x: 0, y: 0, width: size, height: size)
        // Clamp first so the stretched edges do not fade into transparent black.
        let stretched = image.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: CGFloat(size) / extent.width, y: CGFloat(size) / extent.height))
            .cropped(to: target)

        let attributes: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ]
        var output: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, size, size, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &output
        )
        guard status == kCVReturnSuccess, let buffer = output else { throw SamError.imagePreparationFailed }
        // TODO(mac): check the model input looks right (upright, not mirrored, natural colors): in a
        // debug session, Quick Look `buffer` (or render it to a UIImage) once after a tap.
        ciContext.render(stretched, to: buffer, bounds: target, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        SamLog.logger.info("SAM prepare \(SamLog.ms(since: start)) ms (\(Int(extent.width))x\(Int(extent.height)) -> \(size))")
        return buffer
    }

    /// Clockwise quarter turns -> EXIF orientation whose `oriented(_:)` result is upright.
    static func orientation(forTurns turns: Int) -> CGImagePropertyOrientation {
        switch ((turns % 4) + 4) % 4 {
        case 1: return .right // portrait back camera
        case 2: return .down
        case 3: return .left
        default: return .up
        }
    }

    // MARK: Inference

    /// Image encoder (the slow part, ~once per selection).
    func encode(_ input: CVPixelBuffer) async throws -> SamEmbeddings {
        try await onQueue {
            let models = try self.loadedModels()
            let start = DispatchTime.now().uptimeNanoseconds
            let provider = try MLDictionaryFeatureProvider(dictionary: [
                Feature.image: MLFeatureValue(pixelBuffer: input),
            ])
            let output = try models.encoder.prediction(from: provider)
            guard let embedding = output.featureValue(for: Feature.imageEmbedding),
                  let s0 = output.featureValue(for: Feature.featsS0),
                  let s1 = output.featureValue(for: Feature.featsS1)
            else { throw SamError.badOutput("image encoder outputs") }
            SamLog.logger.info("SAM encode \(SamLog.ms(since: start)) ms")
            return SamEmbeddings(imageEmbedding: embedding, featsS0: s0, featsS1: s1)
        }
    }

    /// Prompt encoder + mask decoder for one foreground point in model space (1024, stretched image).
    func decode(_ embeddings: SamEmbeddings, modelPoint: Point2) async throws -> SamMask {
        try await onQueue {
            let models = try self.loadedModels()
            let start = DispatchTime.now().uptimeNanoseconds

            // One point, label 1 (foreground). The models declare FLOAT16 inputs; like sam2-studio we
            // pass Float32 and let Core ML convert.
            // TODO(mac): if Core ML rejects the Float32 points / labels, create them with
            // `dataType: .float16` (MLMultiArray subscripts still take NSNumber).
            let points = try MLMultiArray(shape: [1, 1, 2], dataType: .float32)
            points[[0, 0, 0] as [NSNumber]] = NSNumber(value: modelPoint.x)
            points[[0, 0, 1] as [NSNumber]] = NSNumber(value: modelPoint.y)
            let labels = try MLMultiArray(shape: [1, 1], dataType: .float32)
            labels[[0, 0] as [NSNumber]] = NSNumber(value: Float(1))

            let prompt = try models.prompt.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                Feature.points: MLFeatureValue(multiArray: points),
                Feature.labels: MLFeatureValue(multiArray: labels),
            ]))
            guard let sparse = prompt.featureValue(for: Feature.sparseEmbeddings),
                  let dense = prompt.featureValue(for: Feature.denseEmbeddings)
            else { throw SamError.badOutput("prompt encoder outputs") }
            let promptMs = SamLog.ms(since: start)

            // Sparse embedding of one point (+ SAM's padding point) is [1, 2, 256], one of the
            // decoder's enumerated shapes.
            let decoded = try models.decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                Feature.imageEmbedding: embeddings.imageEmbedding,
                Feature.sparseEmbedding: sparse,
                Feature.denseEmbedding: dense,
                Feature.featsS0: embeddings.featsS0,
                Feature.featsS1: embeddings.featsS1,
            ]))
            guard let masks = decoded.featureValue(for: Feature.lowResMasks)?.multiArrayValue,
                  let scores = decoded.featureValue(for: Feature.scores)?.multiArrayValue
            else { throw SamError.badOutput("mask decoder outputs") }

            // Best of the three masks by score (sam2-studio); threshold later at logit 0.
            let scoreValues = try Self.readScores(scores)
            var best = 0
            for i in scoreValues.indices where scoreValues[i] > scoreValues[best] {
                best = i
            }
            let logits = try Self.readMask(masks, index: best)
            SamLog.logger.info("SAM decode \(SamLog.ms(since: start)) ms (prompt \(promptMs) ms) scores \(scoreValues.description, privacy: .public) best \(best)")
            return SamMask(logits: logits, score: scoreValues[best], index: best)
        }
    }

    /// encode + decode with cancellation checks in between.
    func segment(input: CVPixelBuffer, modelPoint: Point2) async throws -> SamMask {
        try Task.checkCancellation()
        let embeddings = try await encode(input)
        try Task.checkCancellation()
        return try await decode(embeddings, modelPoint: modelPoint)
    }

    // MARK: Output parsing (FLOAT16 or FLOAT32, strides respected)

    /// `scores` [1, 3] -> 3 Floats (small: NSNumber access is fine).
    static func readScores(_ array: MLMultiArray) throws -> [Float] {
        let shape = array.shape.map { $0.intValue }
        guard shape.count == 2, shape[0] >= 1, shape[1] >= 1 else {
            throw SamError.badOutput("scores shape \(shape)")
        }
        return (0..<shape[1]).map { i in array[[0, i] as [NSNumber]].floatValue }
    }

    /// `low_res_masks` [1, 3, 256, 256] -> mask `index` as 256 x 256 row-major Floats.
    // TODO(mac): `MLMultiArray.withUnsafeBytes(_:)` (iOS 15.4+) signature — the closure gets an
    // UnsafeRawBufferPointer. If it does not compile, use `array.dataPointer` (same layout).
    static func readMask(_ array: MLMultiArray, index: Int) throws -> [Float] {
        let n = SamCoords.maskSize
        let shape = array.shape.map { $0.intValue }
        let strides = array.strides.map { $0.intValue }
        guard shape.count == 4, strides.count == 4, shape[0] >= 1, index >= 0, index < shape[1],
              shape[2] == n, shape[3] == n
        else {
            throw SamError.badOutput("low_res_masks shape \(shape)")
        }
        let base = index * strides[1]
        let rowStride = strides[2]
        let colStride = strides[3]
        let lastIndex = base + (n - 1) * rowStride + (n - 1) * colStride
        var out = [Float](repeating: 0, count: n * n)
        var ok = true

        switch array.dataType {
        case .float16:
            ok = array.withUnsafeBytes { raw -> Bool in
                let p = raw.bindMemory(to: UInt16.self)
                guard lastIndex < p.count else { return false }
                for y in 0..<n {
                    let row = base + y * rowStride
                    for x in 0..<n {
                        out[y * n + x] = HalfFloat.toFloat(p[row + x * colStride])
                    }
                }
                return true
            }
        case .float32:
            ok = array.withUnsafeBytes { raw -> Bool in
                let p = raw.bindMemory(to: Float.self)
                guard lastIndex < p.count else { return false }
                for y in 0..<n {
                    let row = base + y * rowStride
                    for x in 0..<n {
                        out[y * n + x] = p[row + x * colStride]
                    }
                }
                return true
            }
        case .double:
            ok = array.withUnsafeBytes { raw -> Bool in
                let p = raw.bindMemory(to: Double.self)
                guard lastIndex < p.count else { return false }
                for y in 0..<n {
                    let row = base + y * rowStride
                    for x in 0..<n {
                        out[y * n + x] = Float(p[row + x * colStride])
                    }
                }
                return true
            }
        default:
            // Unexpected type: slow but safe NSNumber path.
            for y in 0..<n {
                for x in 0..<n {
                    out[y * n + x] = array[[0, index, y, x] as [NSNumber]].floatValue
                }
            }
        }
        guard ok else { throw SamError.badOutput("low_res_masks buffer too small") }
        return out
    }
}
