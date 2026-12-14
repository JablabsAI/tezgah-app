import ARKit
import Combine
import CoreVideo
import QuartzCore
import RealityKit
import simd
import TezgahCore
import UIKit

/// Result of a tap raycast on a horizontal surface.
struct SurfaceHit {
    let position: SIMD3<Float>
    /// Class of the ARPlaneAnchor that was hit; nil for estimated planes or without classification support.
    let planeClass: SurfaceClass?
}

/// One camera frame frozen for the one-tap selection (v3): camera image + how its pixels map to the
/// view and to world rays. Keep it only briefly (the pixel buffer belongs to ARKit's pool).
struct SamCapture {
    let pixelBuffer: CVPixelBuffer
    let geometry: SamFrameGeometry
    let camera: PinholeCamera
}

/// Owns the ARView: session configuration (LiDAR / plane detection / occlusion), coaching overlay,
/// raycasts + surface filter, drawing markers, the anchored countertop entity, projection and snapshots.
@MainActor
final class ARSessionManager: ObservableObject {
    /// AR world tracking available (false on old devices and in the simulator).
    static var isSupported: Bool { ARWorldTrackingConfiguration.isSupported }

    /// Coaching overlay currently shown (our UI hides while it is).
    @Published private(set) var isCoachingActive = false
    /// Camera tracking is `.normal`.
    @Published private(set) var isTrackingNormal = false
    /// A horizontal plane is classified as table (countertop found).
    @Published private(set) var isTableDetected = false
    /// At least one horizontal plane is known (the one-tap selection needs a surface).
    @Published private(set) var hasHorizontalPlane = false

    /// Device has LiDAR (scene reconstruction); measurements are then more precise.
    let hasLiDAR: Bool
    /// LiDAR scene mesh hides the stone behind real objects (v2-a).
    let isSceneOcclusionActive: Bool
    /// LiDAR mesh faces carry a class (table / floor ...) used by the surface filter.
    let isMeshClassificationActive: Bool
    let arView: ARView

    /// Called on every rendered frame (main thread).
    var onFrameUpdate: (() -> Void)?

    private let coachingOverlay: ARCoachingOverlayView
    private let drawingAnchor: AnchorEntity
    private var counterAnchorEntity: AnchorEntity?
    private var counterARAnchor: ARAnchor?
    private(set) var counterEntity: ModelEntity?
    // TODO(mac): RealityKit's `Scene.subscribe` returns `Cancellable` (Combine). If the compiler
    // reports an ambiguity, change the type to `Combine.Cancellable?`.
    private var updateSubscription: Cancellable?
    private var isRunning = false
    private var lastTableCheck: CFTimeInterval = 0

    init() {
        let lidar = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
        hasLiDAR = lidar
        isSceneOcclusionActive = lidar && AppConfig.occlusionEnabled
        isMeshClassificationActive = AppConfig.surfaceFilterEnabled
            && ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
        arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        coachingOverlay = ARCoachingOverlayView()
        drawingAnchor = AnchorEntity(world: SIMD3<Float>(0, 0, 0))
        configureView()
    }

    private func configureView() {
        // v2-a: with LiDAR the reconstructed scene mesh occludes virtual content, so objects on the
        // counter stay in front of the stone. No physics / collision from the scene mesh.
        // Without LiDAR there is no scene mesh: scene occlusion stays (silently) off.
        // Snapshot + ReplayKit capture the rendered (occluded) frame, so photo / video match the screen.
        // TODO(mac): on a LiDAR device, objects on the counter appear in front of the stone, and the
        // photo / video contain the same occlusion.
        arView.environment.sceneUnderstanding.options = []
        if isSceneOcclusionActive {
            arView.environment.sceneUnderstanding.options.insert(.occlusion)
        }
        arView.scene.addAnchor(drawingAnchor)

        coachingOverlay.session = arView.session
        coachingOverlay.goal = .horizontalPlane
        coachingOverlay.activatesAutomatically = true
        coachingOverlay.translatesAutoresizingMaskIntoConstraints = false
        arView.addSubview(coachingOverlay)
        NSLayoutConstraint.activate([
            coachingOverlay.topAnchor.constraint(equalTo: arView.topAnchor),
            coachingOverlay.bottomAnchor.constraint(equalTo: arView.bottomAnchor),
            coachingOverlay.leadingAnchor.constraint(equalTo: arView.leadingAnchor),
            coachingOverlay.trailingAnchor.constraint(equalTo: arView.trailingAnchor),
        ])

        updateSubscription = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            self?.frameUpdated()
        }
    }

    // MARK: Session

    func start() {
        guard !isRunning, ARSessionManager.isSupported else { return }
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = [.horizontal]
        configuration.environmentTexturing = .automatic
        if hasLiDAR {
            // Classified mesh feeds the surface filter (table / floor near the tap); occlusion works with both.
            configuration.sceneReconstruction = isMeshClassificationActive ? .meshWithClassification : .mesh
        }
        var semantics: ARConfiguration.FrameSemantics = []
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            semantics.insert(.sceneDepth)
        }
        // People occlusion (hands in front of the stone): A12+ devices, LiDAR not required.
        // Only added when the combination with scene depth is supported.
        // TODO(mac): check hands occlude the stone, and the session does not fail with
        // "unsupported configuration" on LiDAR devices (sceneDepth + personSegmentationWithDepth).
        if AppConfig.occlusionEnabled {
            let withPeople = semantics.union(.personSegmentationWithDepth)
            if ARWorldTrackingConfiguration.supportsFrameSemantics(withPeople) {
                semantics = withPeople
            }
        }
        configuration.frameSemantics = semantics
        arView.session.run(configuration)
        isRunning = true
    }

    func pause() {
        guard isRunning else { return }
        arView.session.pause()
        isRunning = false
    }

    private func frameUpdated() {
        let coaching = coachingOverlay.isActive
        if coaching != isCoachingActive { isCoachingActive = coaching }

        var normal = false
        if let frame = arView.session.currentFrame, case .normal = frame.camera.trackingState {
            normal = true
        }
        if normal != isTrackingNormal { isTrackingNormal = normal }

        refreshSurfaceState()
        onFrameUpdate?()
    }

    /// Throttled: any horizontal plane yet (v3) / a plane classified as table (v2-b).
    private func refreshSurfaceState() {
        let now = CACurrentMediaTime()
        guard now - lastTableCheck >= AppConfig.tableCheckInterval else { return }
        lastTableCheck = now
        guard let frame = arView.session.currentFrame else { return }
        let hasPlane = frame.anchors.contains { anchor in
            guard let plane = anchor as? ARPlaneAnchor else { return false }
            return plane.alignment == .horizontal
        }
        if hasPlane != hasHorizontalPlane { hasHorizontalPlane = hasPlane }

        guard AppConfig.surfaceFilterEnabled, ARPlaneAnchor.isClassificationSupported else { return }
        let found = SurfaceClassifier.hasTablePlane(in: frame)
        if found != isTableDetected { isTableDetected = found }
    }

    // MARK: Raycast

    /// Surface under a screen point: existing plane geometry first (with its plane class), then an
    /// estimated plane (LiDAR depth makes the estimate precise).
    func raycastHorizontal(at point: CGPoint) -> SurfaceHit? {
        let targets: [ARRaycastQuery.Target] = [.existingPlaneGeometry, .estimatedPlane]
        for target in targets {
            if let result = arView.raycast(from: point, allowing: target, alignment: .horizontal).first {
                let column = result.worldTransform.columns.3
                var planeClass: SurfaceClass?
                if let plane = result.anchor as? ARPlaneAnchor {
                    planeClass = SurfaceClassifier.surfaceClass(of: plane)
                }
                return SurfaceHit(position: SIMD3<Float>(column.x, column.y, column.z), planeClass: planeClass)
            }
        }
        return nil
    }

    /// v2-b: may this hit be a countertop corner? Plane class, LiDAR mesh class around the point and,
    /// as a fallback, the height above the floor (TezgahCore `SurfaceFilter`).
    func evaluateSurface(_ hit: SurfaceHit) -> SurfaceDecision {
        guard AppConfig.surfaceFilterEnabled else { return .accepted(.unverified) }
        let settings = AppConfig.surfaceFilterSettings
        guard let frame = arView.session.currentFrame else {
            return SurfaceFilter.decide(
                pointY: hit.position.y, planeClass: hit.planeClass, meshClass: nil, floorY: nil, settings: settings
            )
        }
        var meshClass: SurfaceClass?
        if isMeshClassificationActive {
            meshClass = SurfaceClassifier.meshClass(
                near: hit.position,
                in: frame,
                radius: AppConfig.meshClassRadius,
                minShare: AppConfig.meshClassMinShare
            )
        }
        let floorY = SurfaceFilter.floorY(
            planes: SurfaceClassifier.horizontalPlanes(in: frame),
            cameraY: frame.camera.transform.columns.3.y,
            settings: settings
        )
        return SurfaceFilter.decide(
            pointY: hit.position.y,
            planeClass: hit.planeClass,
            meshClass: meshClass,
            floorY: floorY,
            settings: settings
        )
    }

    /// Stone top face lift above the drawn plane: higher with scene occlusion (see AppConfig).
    var surfaceOffset: Float {
        isSceneOcclusionActive ? AppConfig.occlusionSurfaceOffset : AppConfig.surfaceOffset
    }

    // MARK: One-tap selection (v3)

    /// Freezes the current frame: camera image, image <-> view mapping (`displayTransform`) and the
    /// pinhole camera (intrinsics scaled to the image buffer, pose in world space).
    func captureSamFrame() -> SamCapture? {
        guard let frame = arView.session.currentFrame else { return nil }
        let viewSize = arView.bounds.size
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }
        let buffer = frame.capturedImage
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)

        // Normalized image (0...1, y down) -> normalized view coordinates, as ARView draws the camera
        // feed (aspect fill). The app is portrait-only.
        // TODO(mac): the mask overlay must lie exactly on the countertop; if it is rotated /
        // mirrored, the displayTransform convention differs (check `SamFrameGeometry.turns` == 1 in portrait).
        let orientation = arView.window?.windowScene?.interfaceOrientation ?? .portrait
        let t = frame.displayTransform(for: orientation, viewportSize: viewSize)
        let display = Affine2D(
            a: Float(t.a), b: Float(t.b), c: Float(t.c), d: Float(t.d), tx: Float(t.tx), ty: Float(t.ty)
        )
        guard let geometry = SamFrameGeometry(
            imageWidth: Float(width),
            imageHeight: Float(height),
            viewWidth: Float(viewSize.width),
            viewHeight: Float(viewSize.height),
            displayTransform: display
        ) else { return nil }

        let camera = frame.camera
        // Intrinsics refer to `imageResolution` (normally the captured image size). Ray convention
        // (TezgahCore `PinholeCamera`): image u -> camera +x, image v -> camera -y, looking down -z.
        // TODO(mac): the suggested corners must sit on the real countertop corners (not mirrored /
        // shifted); if they are mirrored left-right or up-down, flip the sign in `rayDirection`.
        let resolution = camera.imageResolution
        let sx: Float = resolution.width > 0 ? Float(width) / Float(resolution.width) : 1
        let sy: Float = resolution.height > 0 ? Float(height) / Float(resolution.height) : 1
        let k = camera.intrinsics
        let m = camera.transform
        let pinhole = PinholeCamera(
            fx: k.columns.0.x * sx,
            fy: k.columns.1.y * sy,
            cx: k.columns.2.x * sx,
            cy: k.columns.2.y * sy,
            right: SIMD3<Float>(m.columns.0.x, m.columns.0.y, m.columns.0.z),
            up: SIMD3<Float>(m.columns.1.x, m.columns.1.y, m.columns.1.z),
            back: SIMD3<Float>(m.columns.2.x, m.columns.2.y, m.columns.2.z),
            position: SIMD3<Float>(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        )
        return SamCapture(pixelBuffer: buffer, geometry: geometry, camera: pinhole)
    }

    // MARK: Camera / projection

    var cameraPosition: SIMD3<Float> { arView.cameraTransform.translation }

    /// Screen point (ARView coordinates) of a world point, nil when behind the camera / off view.
    func screenPoint(for world: SIMD3<Float>) -> CGPoint? {
        let matrix = arView.cameraTransform.matrix
        let forward = -SIMD3<Float>(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z)
        let toPoint = world - arView.cameraTransform.translation
        guard simd_dot(forward, toPoint) > 0.05 else { return nil }
        guard let point = arView.project(world) else { return nil }
        let bounds = arView.bounds.insetBy(dx: -40, dy: -40)
        return bounds.contains(point) ? point : nil
    }

    // MARK: Drawing markers

    /// Shows corner markers and the lines between them (closing line when `closed`).
    func showDrawing(points: [SIMD3<Float>], color: UIColor, closed: Bool) {
        clearDrawing()
        guard !points.isEmpty else { return }
        let material = UnlitMaterial(color: color)
        let sphere = MeshResource.generateSphere(radius: AppConfig.markerRadius)
        // With scene occlusion the (noisy) counter mesh would hide the thin lines: lift them like the stone.
        let lift = SIMD3<Float>(0, isSceneOcclusionActive ? AppConfig.occlusionSurfaceOffset : 0, 0)
        let lifted = points.map { $0 + lift }
        for p in lifted {
            let marker = ModelEntity(mesh: sphere, materials: [material])
            marker.position = p
            drawingAnchor.addChild(marker)
        }
        guard lifted.count >= 2 else { return }
        for i in 0..<(lifted.count - 1) {
            if let line = makeLine(from: lifted[i], to: lifted[i + 1], material: material) {
                drawingAnchor.addChild(line)
            }
        }
        if closed, lifted.count >= 3, let first = lifted.first, let last = lifted.last,
           let line = makeLine(from: last, to: first, material: material) {
            drawingAnchor.addChild(line)
        }
    }

    func clearDrawing() {
        for child in Array(drawingAnchor.children) {
            child.removeFromParent()
        }
    }

    private func makeLine(from a: SIMD3<Float>, to b: SIMD3<Float>, material: UnlitMaterial) -> ModelEntity? {
        let delta = b - a
        let length = simd_length(delta)
        guard length > 0.002 else { return nil }
        let t = AppConfig.lineThickness
        let mesh = MeshResource.generateBox(size: SIMD3<Float>(t, t, length))
        let line = ModelEntity(mesh: mesh, materials: [material])
        line.position = (a + b) / 2
        line.orientation = simd_quatf(from: SIMD3<Float>(0, 0, 1), to: delta / length)
        return line
    }

    // MARK: Countertop

    /// Anchors the countertop at `origin` (world): ARAnchor (world-locked) + AnchorEntity.
    func placeCounter(_ entity: ModelEntity, at origin: SIMD3<Float>) {
        removeCounter()
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4<Float>(origin.x, origin.y, origin.z, 1)
        let anchor = ARAnchor(name: "counter", transform: transform)
        arView.session.add(anchor: anchor)
        let anchorEntity = AnchorEntity(anchor: anchor)
        anchorEntity.addChild(entity)
        arView.scene.addAnchor(anchorEntity)
        counterARAnchor = anchor
        counterAnchorEntity = anchorEntity
        counterEntity = entity
    }

    /// Swaps the countertop mesh + material in place (AR session keeps running).
    func updateCounter(mesh: MeshResource, material: RealityKit.Material) {
        counterEntity?.model = ModelComponent(mesh: mesh, materials: [material])
    }

    func removeCounter() {
        if let anchorEntity = counterAnchorEntity {
            arView.scene.removeAnchor(anchorEntity)
        }
        if let anchor = counterARAnchor {
            arView.session.remove(anchor: anchor)
        }
        counterAnchorEntity = nil
        counterARAnchor = nil
        counterEntity = nil
    }

    // MARK: Snapshot

    /// Camera image + virtual content (no SwiftUI overlays).
    // TODO(mac): check the snapshot includes the stone and is not mirrored / black on device.
    func snapshot() async -> UIImage? {
        await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            arView.snapshot(saveToHDR: false) { image in
                continuation.resume(returning: image)
            }
        }
    }
}
