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
    /// v5 diagnostics "Poligon": current outline / holes projected into the view (nil = behind / off view).
    @Published var debugOutline: [CGPoint?] = []
    @Published var debugHoles: [[CGPoint?]] = []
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
    /// Transient message (toast). Shown for `AppConfig.toastDuration` unless set via `showToast(_:seconds:)`.
    /// Every assignment (also of the same text) restarts the timer via `toastID` (QA-6).
    @Published var toast: String? {
        didSet {
            toastSeconds = pendingToastSeconds ?? AppConfig.toastDuration
            pendingToastSeconds = nil
            toastID &+= 1
        }
    }
    /// Bumped on every `toast` assignment; the view restarts the dismiss timer on change.
    @Published private(set) var toastID = 0
    /// Presented with the share sheet.
    @Published var shareItem: ShareItem?
    @Published private(set) var isBusy = false
    @Published private(set) var samState: SamState = .idle
    /// Detected mask (view-sized, translucent) shown briefly over the camera.
    @Published private(set) var samOverlay: UIImage?
    /// Models present and not failed to load.
    @Published private(set) var isSamUsable: Bool
    /// "Put a book on it" tip replaces the first-corner hint (no countertop surface for a while,
    /// or repeated "surface not found").
    @Published private(set) var showsSurfaceTip = false
    /// Measurement label "yaklaşık": no LiDAR, or a corner came from a height fallback. Set at "Bitti".
    @Published private(set) var isMeasurementApproximate = true
    /// Realistic photo result (v4): presented full screen (before / after, save, share).
    @Published var realisticPhoto: RealisticPhoto?
    /// v5 "Hariç tut": taps add corners of a hole instead of the outline.
    @Published private(set) var isExcluding = false
    /// v5 diagnostics: raw mask (all components) and simplified contour + holes of the last selection
    /// (view-sized, frozen frame of that selection).
    @Published private(set) var samDebugMask: UIImage?
    @Published private(set) var samDebugContour: UIImage?
    /// The realistic photo is being made (progress overlay).
    @Published private(set) var isPreparingPhoto = false

    let session: ARSessionManager
    let catalog: CatalogStore
    let recorder: RecordingManager
    let theme: BrandTheme
    let labelStore: EdgeLabelStore
    /// nil when one-tap selection is off or the models are not in the bundle.
    let segmenter: SamSegmenter?

    /// Tapped corners, world space, and where each came from / why it was accepted (same order / count).
    private var worldPoints: [SIMD3<Float>] = []
    private var pointQualities: [HitQuality] = []
    /// "Surface not found" taps in a row (tip after `AppConfig.surfaceTipAfterMisses`).
    private var consecutiveMisses = 0
    /// Since when no countertop surface is known while waiting for the first corner.
    private var noCounterSince: CFTimeInterval?
    /// Placed countertop: anchor origin (first corner), local corners, viewer at "Bitti".
    private var origin: SIMD3<Float>?
    private var localPoints: [Point2] = []
    private var viewer: Point2?
    private var outline: [Point2] = []
    /// Texture placement of the placed stone (shared with the realistic photo).
    private var textureFrame: TextureFrame = .identity
    /// v5: holes (world, countertop height) from one-tap selections and "Hariç tut".
    private var holePoints: [[SIMD3<Float>]] = []
    /// Corners of the hole being drawn ("Hariç tut").
    private var excludePoints: [SIMD3<Float>] = []
    /// Placed stone: hole input (anchor-local) and the holes the mesh really has (`validHoles`).
    private var localHoles: [[Point2]] = []
    private var placedHoles: [[Point2]] = []
    /// Drawing edits in order, so "Geri al" undoes a merge / hole / corner move as one step.
    private enum EditStep {
        case corner
        case hole
        case replaceOutline(points: [SIMD3<Float>], qualities: [HitQuality], holes: [[SIMD3<Float>]])
        case moveCorner(index: Int, from: SIMD3<Float>)
    }
    private var editSteps: [EditStep] = []
    /// Corner being dragged (v5) and where it started.
    private var dragIndex: Int?
    private var dragStart: SIMD3<Float>?
    /// "Step back" tip shown once after coaching (v4).
    private var didShowStepBackTip = false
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
    var canFinish: Bool { phase == .drawing && pointCount >= 3 && samState == .idle && !isExcluding }
    var canUndo: Bool { phase == .placed || pointCount > 0 || isExcluding || !holePoints.isEmpty }
    /// "Hariç tut" button: shown in the drawing phase, usable once an outline exists.
    var isExcludeAvailable: Bool { AppConfig.excludeEnabled && phase == .drawing }
    var canToggleExclude: Bool {
        isExcludeAvailable && samState == .idle && !recorder.isRecording && (isExcluding || pointCount >= 3)
    }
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
        if isExcluding {
            addExcludePoint(at: point)
            return
        }
        guard let hit = acceptedHit(at: point) else { return }
        worldPoints.append(hit.position)
        pointQualities.append(hit.quality)
        editSteps.append(.corner)
        pointCount = worldPoints.count
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        redrawMarkers()
    }

    /// Fallback chain (raycasts + v2-b surface filter + countertop-height fallbacks, see
    /// `ARSessionManager.resolveTap`); shows the hint and returns nil when the tap is not usable.
    private func acceptedHit(at point: CGPoint) -> SurfaceHit? {
        switch session.resolveTap(at: point) {
        case .accepted(let hit):
            consecutiveMisses = 0
            // The countertop is found: the "put a book on it" tip is no longer needed (QA-4).
            showsSurfaceTip = false
            return hit
        case .rejected(let rejection):
            // v2-b: floor / seat / wrong height -> short hint, no corner.
            // TODO(mac): on device: tap on the floor -> "zemin" hint (2 s), on the countertop -> corner;
            // a dining table / coffee table on a device without classification -> height hint once the floor is seen.
            showToast(Strings.Hint.wrongSurface(rejection), seconds: AppConfig.surfaceHintDuration)
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return nil
        case .notFound:
            // Only when the whole chain failed (no plane, no estimate, no known height).
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            consecutiveMisses += 1
            if consecutiveMisses >= AppConfig.surfaceTipAfterMisses {
                showsSurfaceTip = true
                showToast(Strings.Hint.whiteSurfaceTip, seconds: AppConfig.surfaceTipToastDuration)
            } else {
                toast = Strings.Hint.surfaceNotFound
            }
            return nil
        }
    }

    /// Drawing: undoes the last edit (corner, hole, merged selection, corner move; "Hariç tut": its
    /// last corner). Placed: back to editing the corners (holes kept).
    func undo() {
        if samState != .idle { cancelSam() }
        switch phase {
        case .drawing:
            if isExcluding {
                if excludePoints.isEmpty {
                    isExcluding = false
                } else {
                    excludePoints.removeLast()
                }
                redrawMarkers()
                return
            }
            switch editSteps.popLast() {
            case .corner, nil:
                guard !worldPoints.isEmpty else { return }
                worldPoints.removeLast()
                if !pointQualities.isEmpty { pointQualities.removeLast() }
            case .hole:
                if !holePoints.isEmpty { holePoints.removeLast() }
            case .replaceOutline(let points, let qualities, let holes):
                worldPoints = points
                pointQualities = qualities
                holePoints = holes
            case .moveCorner(let index, let from):
                if worldPoints.indices.contains(index) { worldPoints[index] = from }
            }
            pointCount = worldPoints.count
            updateGeometryDiagnostics()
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
        session.resetCounterHeight()
        worldPoints.removeAll()
        pointQualities.removeAll()
        holePoints.removeAll()
        excludePoints.removeAll()
        isExcluding = false
        editSteps.removeAll()
        dragIndex = nil
        dragStart = nil
        samDebugMask = nil
        samDebugContour = nil
        session.diagnostics.lastGeometry = "-"
        pointCount = 0
        clearPlacement()
        phase = .drawing
        labelStore.labels = []
        consecutiveMisses = 0
        noCounterSince = nil
        showsSurfaceTip = false
    }

    private func clearPlacement() {
        origin = nil
        localPoints = []
        viewer = nil
        outline = []
        localHoles = []
        placedHoles = []
        textureFrame = .identity
        measurement = nil
        estimate = nil
    }

    private func redrawMarkers() {
        session.showDrawing(
            points: worldPoints,
            color: theme.accentUIColor,
            closed: worldPoints.count >= 3,
            holes: holePoints,
            pendingHole: excludePoints
        )
    }

    // MARK: Holes ("Hariç tut", v5)

    /// Starts a hand-drawn hole, or closes the one being drawn (>= 3 corners inside the outline).
    func toggleExclude() {
        guard canToggleExclude else {
            if isExcludeAvailable, pointCount < 3 { toast = Strings.Hint.excludeNeedsOutline }
            return
        }
        if !isExcluding {
            if samState != .idle { cancelSam() }
            isExcluding = true
            excludePoints = []
            showToast(Strings.Hint.excluding, seconds: AppConfig.surfaceTipToastDuration)
            redrawMarkers()
            return
        }
        defer {
            isExcluding = false
            excludePoints = []
            redrawMarkers()
        }
        guard excludePoints.count >= 3, let planeY = PolygonBuilder.planeHeight(worldPoints.map { $0.y }),
              let first = worldPoints.first else {
            if !excludePoints.isEmpty { toast = Strings.Hint.holeInvalid }
            return
        }
        let origin = SIMD3<Float>(first.x, planeY, first.z)
        let outline2D = PolygonBuilder.projectToHorizontalPlane(worldPoints, origin: origin)
        let hole2D = PolygonBuilder.projectToHorizontalPlane(excludePoints, origin: origin)
        guard !PolygonBuilder.validHoles([hole2D], in: outline2D).isEmpty else {
            toast = Strings.Hint.holeInvalid
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        holePoints.append(excludePoints.map { SIMD3<Float>($0.x, planeY, $0.z) })
        editSteps.append(.hole)
        updateGeometryDiagnostics()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// A tap while drawing a hole: same fallback chain as corners.
    private func addExcludePoint(at point: CGPoint) {
        guard let hit = acceptedHit(at: point) else { return }
        excludePoints.append(hit.position)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        redrawMarkers()
    }

    // MARK: Corner drag (v5)

    /// Screen positions of the corners (nil = behind the camera / off view).
    private func screenCorners() -> [Point2?] {
        worldPoints.map { p in session.screenPoint(for: p).map { Point2(Float($0.x), Float($0.y)) } }
    }

    /// The pan gesture may start only on a corner (elsewhere taps / panning stay untouched).
    func canDragCorner(at point: CGPoint) -> Bool {
        guard AppConfig.cornerDragEnabled, phase == .drawing, samState == .idle, !isExcluding,
              !recorder.isRecording, !worldPoints.isEmpty else { return false }
        return PolygonEditing.nearestCorner(
            screenCorners(), to: Point2(Float(point.x), Float(point.y)), maxDistance: AppConfig.cornerDragRadius
        ) != nil
    }

    func handleDrag(state: UIGestureRecognizer.State, at point: CGPoint) {
        switch state {
        case .began:
            guard canDragCorner(at: point), let index = PolygonEditing.nearestCorner(
                screenCorners(), to: Point2(Float(point.x), Float(point.y)), maxDistance: AppConfig.cornerDragRadius
            ) else { return }
            dragIndex = index
            dragStart = worldPoints[index]
            UISelectionFeedbackGenerator().selectionChanged()
        case .changed:
            guard let index = dragIndex, worldPoints.indices.contains(index) else { return }
            let y = worldPoints[index].y
            guard let world = session.worldPoint(through: point, planeY: y) else { return }
            let outline2D = worldPoints.map { Point2($0.x, $0.z) }
            guard PolygonEditing.moveCorner(outline2D, index: index, to: Point2(world.x, world.z)) != nil else { return }
            worldPoints[index] = SIMD3<Float>(world.x, y, world.z)
            redrawMarkers()
        default:
            if let index = dragIndex, let start = dragStart, worldPoints.indices.contains(index),
               worldPoints[index] != start {
                editSteps.append(.moveCorner(index: index, from: start))
                updateGeometryDiagnostics()
            }
            dragIndex = nil
            dragStart = nil
        }
    }

    /// Diagnostics line "geometri": corners, holes, outline area on the plane.
    private func updateGeometryDiagnostics(placedArea: Double? = nil, keptHoles: Int? = nil) {
        let d = Strings.Diagnostics.self
        let local = worldPoints.map { Point2($0.x, $0.z) }
        let area = placedArea ?? PolygonBuilder.area(local)
        var text = "\(worldPoints.count) \(d.corners), \(String(format: "%.2f", area)) m², \(d.holes) \(holePoints.count)"
        if let keptHoles { text += " (\(keptHoles) mesh)" }
        session.diagnostics.lastGeometry = text
    }

    /// v5 diagnostics A/B: occlusion off / on (restored when diagnostics close).
    func setOcclusionSuppressed(_ suppressed: Bool) {
        session.diagnostics.suppressesOcclusion = suppressed
        session.setOcclusionSuppressed(suppressed)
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
        // Countertop height from the fallback chain (plane / estimate / remembered / assumed height).
        let planeY = hit.position.y
        let tapWorld = hit.position
        let quality = hit.quality
        let source = quality.source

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
                // v5 diagnostics: raw mask (every component) + simplified contour / holes, frozen frame.
                let rawMask = MaskOps.threshold(
                    mask.logits, width: SamCoords.maskSize, height: SamCoords.maskSize, threshold: settings.maskThreshold
                )
                let debugMask = SamOverlayRenderer.makeImage(
                    region: rawMask, maskToView: geometry.maskToView, viewSize: viewSize, color: .systemYellow, alpha: 0.4
                )
                let debugContour = SamOverlayRenderer.makeContourImage(
                    outline: outcome.outline, holes: outcome.holeOutlines,
                    maskToView: geometry.maskToView, viewSize: viewSize, color: color
                )
                let totalMs = SamLog.ms(since: started)
                SamLog.logger.info("SAM contour \(pipelineMs) ms, total \(totalMs) ms, score \(mask.score), corners \(outcome.corners?.count ?? 0), source \(source.rawValue, privacy: .public)")
                guard let self, generation == self.samGeneration else { return }
                self.samDebugMask = debugMask
                self.samDebugContour = debugContour
                self.session.diagnostics.lastSam = SamDiagnostics.summary(
                    totalMs: totalMs, score: mask.score, outcome: outcome, source: source
                )
                await self.presentSam(outcome, overlay: overlay, quality: quality, generation: generation)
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
    private func presentSam(_ outcome: SamOutcome, overlay: UIImage?, quality: HitQuality, generation: Int) async {
        if let overlay {
            samOverlay = overlay
            samState = .showingMask
            try? await Task.sleep(for: .seconds(AppConfig.samMaskShowSeconds))
            guard generation == samGeneration else { return }
            samOverlay = nil
        }
        guard let corners = outcome.corners, corners.count >= 3 else {
            samFailed(reason: outcome.rejection.map { String(describing: $0) } ?? "no corners", recordDiagnostics: false)
            return
        }
        // v4: corners replace the current outline. v5 (`samMultiRegion`): with an outline already there,
        // both are merged on the countertop plane (one frame only sees part of a long countertop).
        // All lie on the tapped countertop height, so they share the tap's source / acceptance.
        let previous = EditStep.replaceOutline(points: worldPoints, qualities: pointQualities, holes: holePoints)
        let wasApproximate = pointQualities.first { $0.isApproximate }
        var newPoints = corners
        var newHoles = outcome.holes
        var message = Strings.Sam.cornersReady
        if AppConfig.samMultiRegion, worldPoints.count >= 3,
           let merged = mergeSelection(corners: corners, holes: outcome.holes) {
            newPoints = merged.points
            newHoles = merged.holes
            message = merged.pieces > 1 ? Strings.Sam.separatePieces : Strings.Sam.merged(corners: newPoints.count)
        }
        worldPoints = newPoints
        var qualities = Array(repeating: quality, count: newPoints.count)
        if let wasApproximate, !qualities.isEmpty { qualities[0] = wasApproximate }
        pointQualities = qualities
        holePoints = newHoles
        editSteps.append(previous)
        pointCount = newPoints.count
        updateGeometryDiagnostics()
        redrawMarkers()
        samTask = nil
        samState = .idle
        if !newHoles.isEmpty { message += " " + Strings.Sam.holesKept(newHoles.count) }
        showToast(message, seconds: AppConfig.surfaceTipToastDuration)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Union of the current outline and a new selection (with all holes) on the countertop plane.
    private func mergeSelection(
        corners: [SIMD3<Float>],
        holes: [[SIMD3<Float>]]
    ) -> (points: [SIMD3<Float>], holes: [[SIMD3<Float>]], pieces: Int)? {
        guard let first = worldPoints.first,
              let planeY = PolygonBuilder.planeHeight(worldPoints.map { $0.y } + corners.map { $0.y }) else { return nil }
        let origin = SIMD3<Float>(first.x, planeY, first.z)
        func local(_ points: [SIMD3<Float>]) -> [Point2] {
            PolygonBuilder.projectToHorizontalPlane(points, origin: origin)
        }
        func world(_ points: [Point2]) -> [SIMD3<Float>] {
            points.map { SIMD3<Float>(origin.x + $0.x, planeY, origin.z + $0.y) }
        }
        guard let union = RegionUnion.union(
            [local(worldPoints), local(corners)],
            holes: (holePoints + holes).map(local),
            cellSize: AppConfig.unionCellSize,
            tolerance: AppConfig.unionTolerance,
            maxVertices: AppConfig.unionMaxCorners
        ) else { return nil }
        let text = "\(Strings.Diagnostics.union): \(union.outline.count) \(Strings.Diagnostics.corners), "
            + "\(Strings.Diagnostics.pieces) \(union.componentCount), \(Strings.Diagnostics.holes) \(union.holes.count)"
        SamLog.logger.info("\(text, privacy: .public)")
        return (world(union.outline), union.holes.map(world), union.componentCount)
    }

    private func samFailed(reason: String, recordDiagnostics: Bool = true) {
        SamLog.logger.info("SAM rejected: \(reason, privacy: .public)")
        if recordDiagnostics {
            session.diagnostics.lastSam = Strings.Diagnostics.failed + ": " + reason
        }
        samTask = nil
        samOverlay = nil
        samState = .idle
        toast = Strings.Sam.failed
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    // MARK: Place the stone

    /// "Bitti": project the corners onto ONE horizontal plane at the corners' median height (corners
    /// from different sources can differ by a few cm; the stone must stay flat), triangulate, build the
    /// mesh and anchor it to the world.
    func finish() {
        guard phase == .drawing, samState == .idle, worldPoints.count >= 3, let firstCorner = worldPoints.first,
              let planeY = PolygonBuilder.planeHeight(worldPoints.map { $0.y }) else { return }
        let first = SIMD3<Float>(firstCorner.x, planeY, firstCorner.z)
        let local = PolygonBuilder.projectToHorizontalPlane(worldPoints, origin: first)
        let holesLocal = holePoints.map { PolygonBuilder.projectToHorizontalPlane($0, origin: first) }
        let camera = session.cameraPosition
        let viewerPoint = Point2(camera.x - first.x, camera.z - first.z)
        let item = selectedItem ?? catalog.items.first

        do {
            let geometry = try PolygonBuilder.buildCounter(
                points: local,
                holes: holesLocal,
                viewer: viewerPoint,
                options: geometryOptions(for: item)
            )
            let texture = loadTexture(for: item)
            let entity = try CounterMeshFactory.makeEntity(geometry: geometry, texture: texture, finish: item?.finish)
            session.placeCounter(entity, at: first)
            session.clearDrawing()

            origin = first
            localPoints = local
            localHoles = holesLocal
            placedHoles = geometry.holes
            viewer = viewerPoint
            outline = geometry.outline
            textureFrame = geometry.textureFrame
            selectedItem = item
            // The slab is priced on the outline: a sink / cooktop cut-out is part of the slab.
            measurement = CounterMeasurement(polygon: geometry.outline)
            updateGeometryDiagnostics(placedArea: PolygonBuilder.area(geometry.outline), keptHoles: geometry.holes.count)
            isMeasurementApproximate = CounterHeight.isMeasurementApproximate(
                hasLiDAR: session.hasLiDAR,
                hits: pointQualities
            )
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
                holes: localHoles,
                viewer: viewer,
                options: geometryOptions(for: item)
            )
            let mesh = try CounterMeshFactory.makeMesh(from: geometry.combined)
            let material = CounterMeshFactory.makeMaterial(texture: loadTexture(for: item), finish: item.finish)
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
            // v4: band off by default (looked like a slab on top). TODO later: per-edge band, free edges only.
            bandHeight: AppConfig.frontBandEnabled ? AppConfig.frontBandHeight : 0,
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
            isApproximate: isMeasurementApproximate
        )
        return message.whatsappURL(phone: theme.config.whatsappNumber)
    }

    /// Toast with its own duration (wrong surface hint: short; white countertop tip: long).
    private func showToast(_ text: String, seconds: Double) {
        pendingToastSeconds = seconds
        toast = text
    }

    // MARK: Diagnostics

    /// Long press on the top bar: hidden diagnostics on / off.
    func toggleDiagnostics() {
        let enabled = !session.diagnostics.isEnabled
        session.setDiagnosticsEnabled(enabled)
        toast = enabled ? Strings.Diagnostics.enabled : Strings.Diagnostics.disabled
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Clears the current toast after a few seconds (restarted by `.task(id: toastID)` on every
    /// assignment, so the same text shown again gets its full time, QA-6).
    func dismissToastAfterDelay() async {
        guard toast != nil else { return }
        let id = toastID
        try? await Task.sleep(for: .seconds(toastSeconds))
        if !Task.isCancelled, toastID == id { toast = nil }
    }

    // MARK: Edge labels (per frame, throttled)

    private func frameTick() {
        let now = CACurrentMediaTime()
        updateSurfaceTip(now: now)
        showStepBackTipIfNeeded()
        guard now - lastLabelUpdate >= AppConfig.labelUpdateInterval else { return }
        lastLabelUpdate = now
        let labels = computeLabels()
        if labels != labelStore.labels { labelStore.labels = labels }
        updateDebugPolygon()
    }

    /// v5 diagnostics "Poligon": the outline / holes as they are now (drawing: corners; placed: the
    /// mesh outline and its holes at the stone height), projected every label update.
    private func updateDebugPolygon() {
        guard session.diagnostics.isEnabled, session.diagnostics.showsPolygon else {
            if !labelStore.debugOutline.isEmpty { labelStore.debugOutline = [] }
            if !labelStore.debugHoles.isEmpty { labelStore.debugHoles = [] }
            return
        }
        switch phase {
        case .drawing:
            labelStore.debugOutline = worldPoints.map { session.screenPoint(for: $0) }
            labelStore.debugHoles = holePoints.map { hole in hole.map { session.screenPoint(for: $0) } }
        case .placed:
            guard let origin else { return }
            let y = origin.y + session.surfaceOffset
            func world(_ p: Point2) -> SIMD3<Float> { SIMD3<Float>(origin.x + p.x, y, origin.z + p.y) }
            labelStore.debugOutline = outline.map { session.screenPoint(for: world($0)) }
            labelStore.debugHoles = placedHoles.map { hole in hole.map { session.screenPoint(for: world($0)) } }
        }
    }

    /// Once, when tracking first runs without coaching: AR has no 0.5x (world tracking uses the wide
    /// camera only), so stepping back is the way to fit the whole countertop.
    private func showStepBackTipIfNeeded() {
        guard !didShowStepBackTip, !session.isCoachingActive, session.isTrackingNormal, phase == .drawing,
              !recorder.isRecording else { return }
        didShowStepBackTip = true
        showToast(Strings.Hint.stepBack, seconds: AppConfig.stepBackTipDuration)
    }

    /// Tip when no countertop surface is known `AppConfig.surfaceTipDelay` seconds after coaching,
    /// while waiting for the first corner.
    private func updateSurfaceTip(now: CFTimeInterval) {
        // Countertop surface known now (plane / remembered height): tip and miss count reset (QA-4).
        if session.isCounterSurfaceKnown {
            if showsSurfaceTip { showsSurfaceTip = false }
            consecutiveMisses = 0
        }
        let waiting = phase == .drawing && pointCount == 0 && samState == .idle
            && !session.isCoachingActive && !session.isCounterSurfaceKnown
        guard waiting else {
            noCounterSince = nil
            return
        }
        guard let since = noCounterSince else {
            noCounterSince = now
            return
        }
        if !showsSurfaceTip, now - since >= AppConfig.surfaceTipDelay {
            showsSurfaceTip = true
        }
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

    /// "Fotoğraf": realistic photo (v4) when possible, else the screen photo (snapshot) as before.
    func takePhoto() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        var fallbackNote: String?
        if AppConfig.realisticPhotoEnabled, phase == .placed {
            isPreparingPhoto = true
            let outcome = await makeRealisticPhoto()
            isPreparingPhoto = false
            switch outcome {
            case .success(let photo):
                realisticPhoto = photo
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                return
            case .failure(let failure):
                PhotoLog.logger.error("realistic photo failed: \(String(describing: failure), privacy: .public)")
                fallbackNote = Strings.Capture.realisticFallback(failure.planError)
            }
        }
        await saveSnapshot(note: fallbackNote)
    }

    /// Old photo path (kept as the fallback): rendered AR view -> Photos -> share sheet.
    private func saveSnapshot(note: String?) async {
        guard let image = await session.snapshot() else {
            toast = Strings.Capture.photoFailed
            return
        }
        do {
            try await PhotoSaver.save(image: image)
            toast = note ?? Strings.Capture.photoSaved
        } catch PhotoSaver.SaveError.notAuthorized {
            toast = Strings.Permission.photosDenied
        } catch {
            toast = Strings.Capture.saveFailed
        }
        shareItem = ShareItem(items: [image])
    }

    /// Result screen "Kaydet": add-only Photos; returns the message to show there.
    func saveToPhotos(_ image: UIImage) async -> String {
        do {
            try await PhotoSaver.save(image: image)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return Strings.Capture.photoSaved
        } catch PhotoSaver.SaveError.notAuthorized {
            return Strings.Permission.photosDenied
        } catch {
            return Strings.Capture.saveFailed
        }
    }

    // MARK: Realistic photo (v4)

    enum PhotoFailure: Error, CustomStringConvertible {
        case noStone
        case noFrame
        case plan(PhotoPlanError)
        case render(Error)

        var planError: PhotoPlanError? {
            if case .plan(let error) = self { return error }
            return nil
        }

        var description: String {
            switch self {
            case .noStone: return "no stone / texture"
            case .noFrame: return "no camera frame"
            case .plan(let error): return "plan: \(error)"
            case .render(let error): return "render: \(error)"
            }
        }
    }

    /// Frame -> plan (TezgahCore) -> optional SAM mask on the same frame -> Core Image composite
    /// in the background.
    private func makeRealisticPhoto() async -> Result<RealisticPhoto, PhotoFailure> {
        guard let origin, let item = selectedItem, let url = catalog.textureURL(for: item), outline.count >= 3 else {
            return .failure(.noStone)
        }
        guard let capture = await session.capturePhotoFrame() else { return .failure(.noFrame) }
        PhotoLog.logger.info("frame \(capture.width)x\(capture.height) highRes=\(capture.isHighResolution)")
        let plan: PhotoPlan
        do {
            plan = try PhotoGeometry.plan(
                outline: outline,
                stoneFrame: textureFrame,
                origin: origin,
                camera: capture.camera,
                imageWidth: Float(capture.width),
                imageHeight: Float(capture.height),
                near: AppConfig.photoNearClip,
                padding: AppConfig.photoTexturePadding
            )
        } catch let error as PhotoPlanError {
            return .failure(.plan(error))
        } catch {
            return .failure(.plan(.degenerate))
        }

        var region: BinaryMask?
        if AppConfig.photoUsesSam, isSamUsable, let segmenter, let inner = plan.interiorPixel {
            region = await photoSamRegion(segmenter: segmenter, capture: capture, plan: plan, prompt: inner)
        }
        let maskToImage = Affine2D.scale(
            Float(SamCoords.modelSize) / Float(SamCoords.maskSize),
            Float(SamCoords.modelSize) / Float(SamCoords.maskSize)
        ).then(capture.geometry.modelToImage)

        var exposure: Float = 1
        if AppConfig.photoUsesLightEstimate, let ambient = capture.ambientIntensity, ambient > 0 {
            exposure = min(max(ambient / 1000, AppConfig.photoExposureMin), AppConfig.photoExposureMax)
        }
        // v5: holes stay camera image (only holes fully in front of the camera).
        var holePixels: [[Point2]] = []
        if AppConfig.photoUsesHoles {
            for hole in placedHoles {
                let pixels = hole.compactMap { p in
                    capture.camera.project(Point3(origin.x + p.x, origin.y, origin.z + p.y), near: AppConfig.photoNearClip)?.pixel
                }
                if pixels.count == hole.count, pixels.count >= 3 { holePixels.append(pixels) }
            }
        }
        let input = RealisticPhotoInput(
            pixelBuffer: capture.pixelBuffer,
            width: capture.width,
            height: capture.height,
            turns: capture.geometry.turns,
            plan: plan,
            textureURL: url,
            textureSizeMeters: item.textureSizeMeters,
            samRegion: region,
            maskToImage: region == nil ? nil : maskToImage,
            exposure: exposure,
            holePolygons: holePixels
        )
        do {
            let photo = try await Task.detached(priority: .userInitiated) {
                try RealisticPhotoRenderer.render(input)
            }.value
            return .success(photo)
        } catch {
            return .failure(.render(error))
        }
    }

    /// One-tap model on the photo frame, prompted inside the countertop. The region keeps the holes of
    /// things standing on the counter (they stay in front of the stone); dropped when it covers too
    /// little of the countertop (it selected something else) or scores low.
    private func photoSamRegion(
        segmenter: SamSegmenter,
        capture: PhotoCapture,
        plan: PhotoPlan,
        prompt: Point2
    ) async -> BinaryMask? {
        let geometry = capture.geometry
        do {
            let input = try segmenter.makeModelInput(from: capture.pixelBuffer, turns: geometry.turns)
            let mask = try await segmenter.segment(input: input, modelPoint: geometry.imageToModel.apply(prompt))
            guard mask.score >= AppConfig.samMinScore else {
                PhotoLog.logger.info("photo SAM skipped: score \(mask.score)")
                return nil
            }
            let n = SamCoords.maskSize
            guard let region = PhotoGeometry.objectAwareRegion(
                logits: mask.logits,
                width: n,
                height: n,
                prompt: geometry.imageToMask(prompt),
                threshold: AppConfig.samMaskThreshold,
                searchRadius: AppConfig.samTapSearchRadius
            ) else { return nil }
            let polygonInMask = plan.imagePolygon.map { geometry.imageToMask($0) }
            let coverage = PhotoGeometry.coverage(of: region, inside: polygonInMask) ?? 0
            guard coverage >= AppConfig.photoSamMinCoverage else {
                PhotoLog.logger.info("photo SAM skipped: coverage \(coverage)")
                return nil
            }
            return region
        } catch {
            PhotoLog.logger.info("photo SAM failed: \(String(describing: error), privacy: .public)")
            return nil
        }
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
