import CoreVideo
import Foundation
import os
import QuartzCore
import RealityKit
import UIKit
import TezgahCore

/// One measurement label on screen (ARView coordinates).
struct EdgeLabel: Identifiable, Equatable {
    let id: Int
    let text: String
    let position: CGPoint
}

/// Edge labels change every frame; kept separate so only the label layer re-renders.
@MainActor
final class EdgeLabelStore: ObservableObject {
    @Published var labels: [EdgeLabel] = []
}

/// Main flow: draw outline -> place stone -> pick stone -> measure / price -> share / quote.
@MainActor
final class CounterViewModel: ObservableObject {
    enum Phase: Equatable {
        case drawing
        case placed
    }

    /// One-tap selection (v3): idle -> awaitingTap -> detecting -> showingMask -> idle (corners loaded
    /// into the normal drawing list, or a "mark manually" hint).
    enum SamState: Equatable {
        case idle
        case awaitingTap
        case detecting
        case showingMask
    }

    @Published private(set) var phase: Phase = .drawing
    @Published private(set) var pointCount = 0
    @Published private(set) var selectedItem: CatalogItem?
    @Published private(set) var measurement: CounterMeasurement?
    @Published private(set) var estimate: PriceEstimate?
    /// Transient message (toast). Shown for `AppConfig.toastDuration` unless set via `showBriefToast`.
    @Published var toast: String? {
        didSet {
            toastSeconds = pendingToastSeconds ?? AppConfig.toastDuration
            pendingToastSeconds = nil
        }
    }
    /// Presented with the share sheet.
    @Published var shareItem: ShareItem?
    @Published private(set) var isBusy = false
    @Published private(set) var samState: SamState = .idle
    /// Detected mask (view-sized, translucent) shown briefly over the camera.
    @Published private(set) var samOverlay: UIImage?
    /// Models present and not failed to load.
    @Published private(set) var isSamUsable: Bool

    let session: ARSessionManager
    let catalog: CatalogStore
    let recorder: RecordingManager
    let theme: BrandTheme
    let labelStore: EdgeLabelStore
    /// nil when one-tap selection is off or the models are not in the bundle.
    let segmenter: SamSegmenter?

    /// Tapped corners, world space.
    private var worldPoints: [SIMD3<Float>] = []
    /// Placed countertop: anchor origin (first corner), local corners, viewer at "Bitti".
    private var origin: SIMD3<Float>?
    private var localPoints: [Point2] = []
    private var viewer: Point2?
    private var outline: [Point2] = []
    private var lastLabelUpdate: CFTimeInterval = 0
    private var toastSeconds: Double = AppConfig.toastDuration
    private var pendingToastSeconds: Double?
    private var samTask: Task<Void, Never>?
    /// Bumped on every start / cancel; late results of an older selection are dropped.
    private var samGeneration = 0

    init(
        session: ARSessionManager,
        catalog: CatalogStore,
        recorder: RecordingManager,
        theme: BrandTheme,
        segmenter: SamSegmenter?
    ) {
        self.session = session
        self.catalog = catalog
        self.recorder = recorder
        self.theme = theme
        self.labelStore = EdgeLabelStore()
        self.segmenter = segmenter
        self.isSamUsable = segmenter != nil
        self.selectedItem = catalog.items.first
        session.onFrameUpdate = { [weak self] in
            self?.frameTick()
        }
        if let segmenter {
            // Load the models in the background now, so the first selection does not wait.
            Task { [weak self] in
                let loaded = await segmenter.preload()
                if !loaded { self?.isSamUsable = false }
            }
        }
    }

    var hasLiDAR: Bool { session.hasLiDAR }
    var canFinish: Bool { phase == .drawing && pointCount >= 3 && samState == .idle }
    var canUndo: Bool { phase == .placed || pointCount > 0 }
    /// A one-tap selection is running (other drawing buttons wait).
    var isSamBusy: Bool { samState != .idle }
    /// "Tek dokunuşla seç" can be pressed: models ready, drawing, a horizontal surface is known.
    var canStartSam: Bool {
        isSamUsable && phase == .drawing && samState == .idle && session.hasHorizontalPlane
            && !session.isCoachingActive && !recorder.isRecording
    }

    // MARK: Drawing

    func handleTap(at point: CGPoint) {
        guard phase == .drawing, !session.isCoachingActive, !recorder.isRecording else { return }
        switch samState {
        case .awaitingTap:
            handleSamTap(at: point)
            return
        case .detecting, .showingMask:
            return
        case .idle:
            break
        }
        guard let hit = acceptedHit(at: point) else { return }
        worldPoints.append(hit.position)
        pointCount = worldPoints.count
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        redrawMarkers()
    }

    /// Raycast + v2-b surface filter; shows the hint and returns nil when the tap is not usable.
    private func acceptedHit(at point: CGPoint) -> SurfaceHit? {
        guard let hit = session.raycastHorizontal(at: point) else {
            toast = Strings.Hint.surfaceNotFound
            return nil
        }
        // v2-b: floor / seat / wrong height -> short hint, no corner.
        // TODO(mac): on device: tap on the floor -> "zemin" hint (2 s), on the countertop -> corner;
        // a dining table / coffee table on a device without classification -> height hint once the floor is seen.
        if case .rejected(let rejection) = session.evaluateSurface(hit) {
            showBriefToast(Strings.Hint.wrongSurface(rejection))
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return nil
        }
        return hit
    }

    /// Drawing: removes the last corner. Placed: back to editing the corners.
    func undo() {
        if samState != .idle { cancelSam() }
        switch phase {
        case .drawing:
            guard !worldPoints.isEmpty else { return }
            worldPoints.removeLast()
            pointCount = worldPoints.count
            redrawMarkers()
        case .placed:
            session.removeCounter()
            clearPlacement()
            phase = .drawing
            redrawMarkers()
        }
    }

    func reset() {
        cancelSam()
        session.removeCounter()
        session.clearDrawing()
        worldPoints.removeAll()
        pointCount = 0
        clearPlacement()
        phase = .drawing
        labelStore.labels = []
    }

    private func clearPlacement() {
        origin = nil
        localPoints = []
        viewer = nil
        outline = []
        measurement = nil
        estimate = nil
    }

    private func redrawMarkers() {
        session.showDrawing(points: worldPoints, color: theme.accentUIColor, closed: worldPoints.count >= 3)
    }

    // MARK: One-tap selection (v3)

    /// "Tek dokunuşla seç": the next tap on the countertop starts the detection.
    func startSam() {
        guard canStartSam else { return }
        samState = .awaitingTap
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// "Vazgeç" (also on undo / reset): drops a running detection; manual drawing goes on.
    func cancelSam() {
        samGeneration += 1
        samTask?.cancel()
        samTask = nil
        samOverlay = nil
        samState = .idle
    }

    /// Tap while waiting: surface filter -> freeze this frame -> SAM -> mask (1 s) -> corners.
    private func handleSamTap(at point: CGPoint) {
        guard let segmenter else {
            samState = .idle
            return
        }
        // Rejected surface: hint, keep waiting for a tap on the countertop.
        guard let hit = acceptedHit(at: point) else { return }
        guard let capture = session.captureSamFrame() else {
            samFailed(reason: "no camera frame")
            return
        }
        let started = DispatchTime.now().uptimeNanoseconds
        let geometry = capture.geometry
        let camera = capture.camera
        let tapImage = geometry.viewToImage.apply(Point2(Float(point.x), Float(point.y)))
        let modelPoint = geometry.imageToModel.apply(tapImage)
        // Model input right away (GPU, a few ms): the ARKit camera buffer is released immediately.
        let input: CVPixelBuffer
        do {
            input = try segmenter.makeModelInput(from: capture.pixelBuffer, turns: geometry.turns)
        } catch {
            samFailed(reason: "image preparation: \(error)")
            return
        }

        samGeneration += 1
        let generation = samGeneration
        samState = .detecting
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let settings = AppConfig.samSettings
        let viewSize = session.arView.bounds.size
        let color = theme.accentUIColor
        let planeY = hit.position.y
        let tapWorld = hit.position

        samTask = Task { [weak self] in
            do {
                let mask = try await segmenter.segment(input: input, modelPoint: modelPoint)
                try Task.checkCancellation()
                let pipelineStart = DispatchTime.now().uptimeNanoseconds
                let outcome = await Task.detached(priority: .userInitiated) {
                    SamPipeline.evaluate(
                        logits: mask.logits,
                        score: mask.score,
                        geometry: geometry,
                        tapImage: tapImage,
                        camera: camera,
                        planeY: planeY,
                        tapWorld: tapWorld,
                        settings: settings
                    )
                }.value
                let pipelineMs = SamLog.ms(since: pipelineStart)
                var overlay: UIImage?
                if let region = outcome.region {
                    overlay = SamOverlayRenderer.makeImage(
                        region: region,
                        maskToView: geometry.maskToView,
                        viewSize: viewSize,
                        color: color,
                        alpha: AppConfig.samMaskAlpha
                    )
                }
                SamLog.logger.info("SAM contour \(pipelineMs) ms, total \(SamLog.ms(since: started)) ms, score \(mask.score), corners \(outcome.corners?.count ?? 0)")
                guard let self, generation == self.samGeneration else { return }
                await self.presentSam(outcome, overlay: overlay, generation: generation)
            } catch is CancellationError {
                return
            } catch {
                guard let self, generation == self.samGeneration else { return }
                if (error as? SamError) == .loadFailed { self.isSamUsable = false }
                self.samFailed(reason: "\(error)")
            }
        }
    }

    /// Mask for a moment, then the corners (or the manual hint).
    private func presentSam(_ outcome: SamOutcome, overlay: UIImage?, generation: Int) async {
        if let overlay {
            samOverlay = overlay
            samState = .showingMask
            try? await Task.sleep(for: .seconds(AppConfig.samMaskShowSeconds))
            guard generation == samGeneration else { return }
            samOverlay = nil
        }
        guard let corners = outcome.corners, corners.count >= 3 else {
            samFailed(reason: outcome.rejection.map { String(describing: $0) } ?? "no corners")
            return
        }
        // Corners replace the current outline; Geri al / Sıfırla / Bitti work as for manual corners.
        worldPoints = corners
        pointCount = corners.count
        redrawMarkers()
        samTask = nil
        samState = .idle
        toast = Strings.Sam.cornersReady
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func samFailed(reason: String) {
        SamLog.logger.info("SAM rejected: \(reason, privacy: .public)")
        samTask = nil
        samOverlay = nil
        samState = .idle
        toast = Strings.Sam.failed
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    // MARK: Place the stone

    /// "Bitti": project corners onto the horizontal plane at the first corner's height,
    /// triangulate, build the mesh and anchor it to the world.
    func finish() {
        guard phase == .drawing, samState == .idle, worldPoints.count >= 3, let first = worldPoints.first else { return }
        let local = PolygonBuilder.projectToHorizontalPlane(worldPoints, origin: first)
        let camera = session.cameraPosition
        let viewerPoint = Point2(camera.x - first.x, camera.z - first.z)
        let item = selectedItem ?? catalog.items.first

        do {
            let geometry = try PolygonBuilder.buildCounter(
                points: local,
                viewer: viewerPoint,
                options: geometryOptions(for: item)
            )
            let texture = loadTexture(for: item)
            let entity = try CounterMeshFactory.makeEntity(geometry: geometry, texture: texture)
            session.placeCounter(entity, at: first)
            session.clearDrawing()

            origin = first
            localPoints = local
            viewer = viewerPoint
            outline = geometry.outline
            selectedItem = item
            measurement = CounterMeasurement(polygon: geometry.outline)
            phase = .placed
            recomputePrice()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch let error as PolygonError {
            toast = Strings.Errors.polygon(error)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        } catch {
            toast = Strings.Errors.meshFailed
        }
    }

    // MARK: Stone selection

    /// Changes the stone in place: new UV scale (texture size) + material; AR keeps running.
    func select(_ item: CatalogItem) {
        guard item != selectedItem else { return }
        selectedItem = item
        UISelectionFeedbackGenerator().selectionChanged()
        guard phase == .placed else { return }
        do {
            let geometry = try PolygonBuilder.buildCounter(
                points: localPoints,
                viewer: viewer,
                options: geometryOptions(for: item)
            )
            let mesh = try CounterMeshFactory.makeMesh(from: geometry.combined)
            let material = CounterMeshFactory.makeMaterial(texture: loadTexture(for: item))
            session.updateCounter(mesh: mesh, material: material)
        } catch {
            toast = Strings.Errors.meshFailed
        }
        recomputePrice()
    }

    private func loadTexture(for item: CatalogItem?) -> TextureResource? {
        guard let item else { return nil }
        do {
            return try catalog.texture(for: item)
        } catch {
            toast = Strings.Errors.textureFailed
            return nil
        }
    }

    private func geometryOptions(for item: CatalogItem?) -> CounterGeometryOptions {
        CounterGeometryOptions(
            textureSizeMeters: item?.textureSizeMeters ?? Float(CatalogItem.defaultTextureSizeCm / 100),
            topOffset: session.surfaceOffset,
            bandHeight: AppConfig.frontBandHeight,
            frontEdgeMinCos: AppConfig.frontEdgeMinCos
        )
    }

    // MARK: Measurement / price / quote

    private func recomputePrice() {
        guard let measurement else {
            estimate = nil
            return
        }
        estimate = Pricing.estimate(measurement: measurement, item: selectedItem, brand: theme.config)
    }

    /// wa.me link with the quote message; nil (+ toast) when not possible.
    func whatsappURL() -> URL? {
        guard let measurement, let estimate else { return nil }
        if theme.config.hasPlaceholderWhatsAppNumber {
            toast = Strings.Errors.whatsappNotConfigured
            return nil
        }
        let message = QuoteMessage(
            companyName: theme.config.companyName,
            item: selectedItem,
            measurement: measurement,
            estimate: estimate,
            isApproximate: !session.hasLiDAR
        )
        return message.whatsappURL(phone: theme.config.whatsappNumber)
    }

    /// Short-lived toast (wrong surface hint).
    private func showBriefToast(_ text: String) {
        pendingToastSeconds = AppConfig.surfaceHintDuration
        toast = text
    }

    /// Clears the current toast after a few seconds (restarted by `.task(id:)` when it changes).
    func dismissToastAfterDelay() async {
        guard let current = toast else { return }
        try? await Task.sleep(for: .seconds(toastSeconds))
        if !Task.isCancelled, toast == current { toast = nil }
    }

    // MARK: Edge labels (per frame, throttled)

    private func frameTick() {
        let now = CACurrentMediaTime()
        guard now - lastLabelUpdate >= AppConfig.labelUpdateInterval else { return }
        lastLabelUpdate = now
        let labels = computeLabels()
        if labels != labelStore.labels { labelStore.labels = labels }
    }

    private func computeLabels() -> [EdgeLabel] {
        var result: [EdgeLabel] = []
        switch phase {
        case .drawing:
            guard worldPoints.count >= 2 else { return [] }
            for i in 0..<(worldPoints.count - 1) {
                let a = worldPoints[i]
                let b = worldPoints[i + 1]
                let mid = (a + b) / 2 + SIMD3<Float>(0, AppConfig.labelLift, 0)
                let length = Double(simdDistance(a, b))
                if let p = session.screenPoint(for: mid) {
                    result.append(EdgeLabel(id: i, text: TurkishFormat.meters(length), position: p))
                }
            }
        case .placed:
            guard let origin, let measurement else { return [] }
            let mids = CounterMeasurement.edgeMidpoints(outline)
            let y = origin.y + session.surfaceOffset + AppConfig.labelLift
            for (i, mid) in mids.enumerated() where i < measurement.edgeLengths.count {
                let world = SIMD3<Float>(origin.x + mid.x, y, origin.z + mid.y)
                if let p = session.screenPoint(for: world) {
                    result.append(EdgeLabel(id: i, text: TurkishFormat.meters(measurement.edgeLengths[i]), position: p))
                }
            }
        }
        return result
    }

    private func simdDistance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let d = a - b
        return (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
    }

    // MARK: Photo / video

    func takePhoto() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        guard let image = await session.snapshot() else {
            toast = Strings.Capture.photoFailed
            return
        }
        do {
            try await PhotoSaver.save(image: image)
            toast = Strings.Capture.photoSaved
        } catch PhotoSaver.SaveError.notAuthorized {
            toast = Strings.Permission.photosDenied
        } catch {
            toast = Strings.Capture.saveFailed
        }
        shareItem = ShareItem(items: [image])
    }

    func startRecording() async {
        guard !recorder.isRecording, !isBusy else { return }
        guard recorder.isAvailable else {
            toast = Strings.Capture.recordingUnavailable
            return
        }
        do {
            try await recorder.start()
        } catch {
            toast = Strings.Capture.recordingFailed
        }
    }

    func stopRecording() async {
        guard recorder.isRecording else { return }
        isBusy = true
        defer { isBusy = false }
        let url: URL
        do {
            url = try await recorder.stop()
        } catch {
            toast = Strings.Capture.recordingStopFailed
            return
        }
        do {
            try await PhotoSaver.saveVideo(at: url)
            toast = Strings.Capture.videoSaved
        } catch PhotoSaver.SaveError.notAuthorized {
            toast = Strings.Permission.photosDenied
        } catch {
            toast = Strings.Capture.saveFailed
        }
        shareItem = ShareItem(items: [url])
    }
}
