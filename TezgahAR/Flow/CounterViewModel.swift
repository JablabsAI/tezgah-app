import Foundation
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

    let session: ARSessionManager
    let catalog: CatalogStore
    let recorder: RecordingManager
    let theme: BrandTheme
    let labelStore: EdgeLabelStore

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

    init(session: ARSessionManager, catalog: CatalogStore, recorder: RecordingManager, theme: BrandTheme) {
        self.session = session
        self.catalog = catalog
        self.recorder = recorder
        self.theme = theme
        self.labelStore = EdgeLabelStore()
        self.selectedItem = catalog.items.first
        session.onFrameUpdate = { [weak self] in
            self?.frameTick()
        }
    }

    var hasLiDAR: Bool { session.hasLiDAR }
    var canFinish: Bool { phase == .drawing && pointCount >= 3 }
    var canUndo: Bool { phase == .placed || pointCount > 0 }

    // MARK: Drawing

    func handleTap(at point: CGPoint) {
        guard phase == .drawing, !session.isCoachingActive, !recorder.isRecording else { return }
        guard let hit = session.raycastHorizontal(at: point) else {
            toast = Strings.Hint.surfaceNotFound
            return
        }
        // v2-b: floor / seat / wrong height -> short hint, no corner.
        // TODO(mac): on device: tap on the floor -> "zemin" hint (2 s), on the countertop -> corner;
        // a dining table / coffee table on a device without classification -> height hint once the floor is seen.
        if case .rejected(let rejection) = session.evaluateSurface(hit) {
            showBriefToast(Strings.Hint.wrongSurface(rejection))
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        worldPoints.append(hit.position)
        pointCount = worldPoints.count
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        redrawMarkers()
    }

    /// Drawing: removes the last corner. Placed: back to editing the corners.
    func undo() {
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

    // MARK: Place the stone

    /// "Bitti": project corners onto the horizontal plane at the first corner's height,
    /// triangulate, build the mesh and anchor it to the world.
    func finish() {
        guard phase == .drawing, worldPoints.count >= 3, let first = worldPoints.first else { return }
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
