import ARKit
import AVFoundation
import Combine
import CoreVideo
import Foundation
import os
import QuartzCore
import RealityKit
import simd
import TezgahCore
import UIKit

/// A tapped point on a horizontal surface.
struct SurfaceHit {
    let position: SIMD3<Float>
    /// Class of the ARPlaneAnchor that was hit; nil for estimated planes / height fallbacks or
    /// without classification support.
    let planeClass: SurfaceClass?
    /// Which step of the fallback chain produced the point and why the filter accepted it
    /// ("yaklaşık" for height fallbacks and unchecked heights).
    let quality: HitQuality

    var source: HitSource { quality.source }
}

/// Horizontal planes + floor + camera height of one frame (shared by the tap chain, the tip state
/// and the diagnostics overlay).
private struct SurfaceContext {
    /// All horizontal planes (diagnostics).
    let allPlanes: [SurfacePlane]
    /// Planes below the camera, no ceiling (QA-3): the only ones that may be countertop or floor.
    let planes: [SurfacePlane]
    let floor: FloorEvidence
    let cameraY: Float?

    var floorY: Float? { floor.y }

    static let empty = SurfaceContext(allPlanes: [], planes: [], floor: .missing(.noCandidates), cameraY: nil)
}

/// Outcome of the tap fallback chain (`ARSessionManager.resolveTap`).
enum TapResolution {
    case accepted(SurfaceHit)
    /// The surface filter rejected what the ray met and no fallback applied.
    case rejected(SurfaceRejection)
    /// Nothing at all along the ray (no plane, no estimate, no known height).
    case notFound
}

/// AR logging (Console: subsystem = bundle id, category "AR"): every tap with its chain steps.
enum SessionLog {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "tezgahar", category: "AR")
}

/// One camera frame frozen for the one-tap selection (v3): camera image + how its pixels map to the
/// view and to world rays. Keep it only briefly (the pixel buffer belongs to ARKit's pool).
struct SamCapture {
    let pixelBuffer: CVPixelBuffer
    let geometry: SamFrameGeometry
    let camera: PinholeCamera
}

/// One camera frame for the realistic photo (v4): full-resolution image + pinhole camera + the image <->
/// view / SAM mapping of that frame + ARKit's ambient light estimate.
struct PhotoCapture {
    let pixelBuffer: CVPixelBuffer
    let width: Int
    let height: Int
    let geometry: SamFrameGeometry
    let camera: PinholeCamera
    /// `ARLightEstimate.ambientIntensity` (lumen, 1000 = neutral); nil without estimate.
    let ambientIntensity: Float?
    /// True when ARKit delivered a high-resolution still (`captureHighResolutionFrame`).
    let isHighResolution: Bool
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
    /// Something looks like the countertop (table plane / plane at countertop height / remembered
    /// height). Staying false for a while shows the "put a book on it" tip.
    @Published private(set) var isCounterSurfaceKnown = false

    /// Hidden diagnostics overlay (long press on the top bar; also in Release builds).
    let diagnostics: DiagnosticsStore
    /// World height of the first accepted tap on a measured surface: the countertop height for the
    /// fallback chain. Cleared by "Sıfırla".
    private(set) var rememberedCounterY: Float?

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
        diagnostics = DiagnosticsStore()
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
        // v4: users asked for 0.5x. World tracking video formats come from the wide camera only
        // (no ultra wide); logged once so a device run confirms it.
        // TODO(mac): Console (category "AR"): every "video format" line shows AVCaptureDeviceTypeBuiltInWideAngleCamera.
        for format in ARWorldTrackingConfiguration.supportedVideoFormats {
            let size = format.imageResolution
            SessionLog.logger.info("video format \(format.captureDeviceType.rawValue, privacy: .public) \(Int(size.width))x\(Int(size.height)) @\(format.framesPerSecond)")
        }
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

    /// Throttled: any horizontal plane below the camera yet (v3) / countertop surface known (tip) /
    /// a plausible plane classified as table (v2-b) / diagnostics text.
    private func refreshSurfaceState() {
        let now = CACurrentMediaTime()
        guard now - lastTableCheck >= AppConfig.tableCheckInterval else { return }
        lastTableCheck = now
        guard let frame = arView.session.currentFrame else { return }
        let context = surfaceContext(frame: frame)
        let hasPlane = !context.planes.isEmpty
        if hasPlane != hasHorizontalPlane { hasHorizontalPlane = hasPlane }

        let settings = AppConfig.surfaceFilterSettings
        let counterKnown = CounterHeight.isCounterSurfaceKnown(
            rememberedY: rememberedCounterY,
            planes: context.planes,
            floorY: context.floorY,
            cameraY: context.cameraY,
            settings: settings
        )
        if counterKnown != isCounterSurfaceKnown { isCounterSurfaceKnown = counterKnown }

        if diagnostics.isEnabled {
            diagnostics.update(ARDiagnostics.text(
                build: BuildInfo.summary,
                hasLiDAR: hasLiDAR,
                planeClassification: ARPlaneAnchor.isClassificationSupported,
                meshClassification: isMeshClassificationActive,
                tracking: ARDiagnostics.tracking(frame.camera.trackingState),
                cameraY: context.cameraY,
                planes: context.planes,
                hiddenPlanes: context.allPlanes.count - context.planes.count,
                floor: context.floor,
                rememberedY: rememberedCounterY,
                lastTap: diagnostics.lastTap,
                lastSam: diagnostics.lastSam,
                geometry: diagnostics.lastGeometry
            ))
        }

        guard AppConfig.surfaceFilterEnabled, ARPlaneAnchor.isClassificationSupported else { return }
        // "Tezgah bulundu" only for a table at countertop height (not a dining / coffee table, QA-2).
        let tables = context.planes.filter { $0.surfaceClass == .table }
        let found = CounterHeight.planeCandidateY(
            planes: tables,
            floorY: context.floorY,
            cameraY: context.cameraY,
            settings: settings
        ) != nil
        if found != isTableDetected { isTableDetected = found }
    }

    /// Planes, floor and camera height of a frame (empty without a frame).
    private func surfaceContext(frame: ARFrame?) -> SurfaceContext {
        guard let frame else { return .empty }
        let all = SurfaceClassifier.horizontalPlanes(in: frame)
        let cameraY = frame.camera.transform.columns.3.y
        let planes = SurfaceFilter.planesBelowCamera(all, cameraY: cameraY, minDrop: AppConfig.planeMinBelowCamera)
        let floor = SurfaceFilter.floorEvidence(planes: planes, cameraY: cameraY, settings: AppConfig.surfaceFilterSettings)
        return SurfaceContext(allPlanes: all, planes: planes, floor: floor, cameraY: cameraY)
    }

    // MARK: Diagnostics

    /// Hidden diagnostics: ARKit debug drawing (feature points, plane geometry / origins, LiDAR mesh)
    /// + text overlay (see `ARDiagnostics.text`).
    // TODO(mac): `ARView.DebugOptions` members `.showFeaturePoints / .showAnchorGeometry / .showAnchorOrigins /
    // .showSceneUnderstanding` compile; on device a 2 s long press on the top bar toggles yellow feature
    // points + plane outlines and the text overlay (readable in a screen recording).
    func setDiagnosticsEnabled(_ enabled: Bool) {
        diagnostics.setEnabled(enabled)
        if enabled {
            var options: ARView.DebugOptions = [.showFeaturePoints, .showAnchorGeometry, .showAnchorOrigins]
            if hasLiDAR {
                options.insert(.showSceneUnderstanding)
            }
            arView.debugOptions = options
            lastTableCheck = 0
        } else {
            arView.debugOptions = []
            setOcclusionSuppressed(false)
        }
    }

    // MARK: Tap -> countertop point (fallback chain)

    /// Countertop point under a screen point. Chain (first acceptable result wins, each raycast's
    /// results nearest first, v2-b surface filter on every raycast result):
    /// 1. `.existingPlaneGeometry` (inside a detected plane, with its class),
    /// 2. `.estimatedPlane` (feature points; LiDAR depth),
    /// 3. `.existingPlaneInfinite` (a detected plane extended; height-checked, tables too, max distance),
    /// 4. remembered countertop height (first verified tap, or the table / countertop-height plane),
    /// 5. floor + `AppConfig.assumedCounterHeight` (floor known, or a low plane that may be the floor),
    /// 6. floor unknown: camera y - `AppConfig.assumedCameraAboveCounter`.
    /// 4-6 intersect the camera ray with a horizontal plane: the point is "approximate".
    /// Floor unknown: points must lie in the countertop band below the camera (QA-1).
    /// A rejection of a really observed surface (plane extent, LiDAR estimate) stops the chain;
    /// a rejection only from the infinite plane ends as "not found" (QA-5).
    func resolveTap(at point: CGPoint) -> TapResolution {
        let frame = arView.session.currentFrame
        let settings = AppConfig.surfaceFilterSettings
        let context = surfaceContext(frame: frame)
        let camera = cameraPosition
        var steps: [String] = []
        var firstRejection: SurfaceRejection?

        // TODO(mac): `ARRaycastQuery.Target.existingPlaneInfinite` with `alignment: .horizontal` returns
        // hits on detected horizontal planes extended without bounds (results sorted nearest first).
        let raycasts: [(target: ARRaycastQuery.Target, source: HitSource)] = [
            (target: .existingPlaneGeometry, source: .plane),
            (target: .estimatedPlane, source: .estimated),
            (target: .existingPlaneInfinite, source: .infinitePlane),
        ]
        for step in raycasts {
            let results = arView.raycast(from: point, allowing: step.target, alignment: .horizontal)
            if results.isEmpty {
                steps.append(step.source.rawValue + ": -")
                continue
            }
            for result in results {
                let column = result.worldTransform.columns.3
                let position = SIMD3<Float>(column.x, column.y, column.z)
                if step.source == .infinitePlane, simd_distance(position, camera) > AppConfig.fallbackMaxDistance {
                    steps.append(step.source.rawValue + ": " + Strings.Diagnostics.tooFar + " y=" + ARDiagnostics.meters(position.y))
                    continue
                }
                var planeClass: SurfaceClass?
                if let plane = result.anchor as? ARPlaneAnchor {
                    planeClass = SurfaceClassifier.surfaceClass(of: plane)
                }
                let decision = evaluateSurface(
                    position: position,
                    planeClass: planeClass,
                    source: step.source,
                    frame: frame,
                    context: context
                )
                switch decision {
                case .accepted(let acceptance):
                    steps.append(step.source.rawValue + ": ok \(acceptance) y=" + ARDiagnostics.meters(position.y))
                    let hit = SurfaceHit(
                        position: position,
                        planeClass: planeClass,
                        quality: HitQuality(source: step.source, acceptance: acceptance)
                    )
                    return finishTap(.accepted(hit), steps: steps, point: point, context: context)
                case .rejected(let rejection):
                    steps.append(step.source.rawValue + ": red " + ARDiagnostics.describe(rejection) + " y=" + ARDiagnostics.meters(position.y))
                    if firstRejection == nil, CounterHeight.reportsRejection(source: step.source) {
                        firstRejection = rejection
                    }
                    if AppConfig.observedRejectionStopsChain,
                       CounterHeight.isRejectionFinal(source: step.source, hasDepth: hasLiDAR) {
                        return finishTap(.rejected(rejection), steps: steps, point: point, context: context)
                    }
                }
            }
        }

        // 4-6: the camera ray through the tap meets the countertop height.
        if let fallback = CounterHeight.fallbackPlane(
            rememberedY: rememberedCounterY,
            planes: context.planes,
            floorY: context.floorY,
            cameraY: context.cameraY,
            settings: settings,
            assumedHeight: AppConfig.assumedCounterHeight,
            floorCandidateMinDrop: AppConfig.floorCandidateMinDrop,
            assumedCameraAboveCounter: AppConfig.assumedCameraAboveCounter
        ) {
            // TODO(mac): `ARView.ray(through:)` -> `(origin: SIMD3<Float>, direction: SIMD3<Float>)?` in world
            // space (RealityKit, iOS 13+); direction normalized. Check a remembered-height corner lands on the
            // countertop edge (diagnostics: source "rememberedHeight").
            if let ray = arView.ray(through: point),
               let position = CounterHeight.intersect(
                   origin: ray.origin,
                   direction: ray.direction,
                   planeY: fallback.y,
                   maxDistance: AppConfig.fallbackMaxDistance
               ) {
                steps.append(fallback.source.rawValue + ": ok y=" + ARDiagnostics.meters(fallback.y))
                let hit = SurfaceHit(
                    position: position,
                    planeClass: nil,
                    quality: HitQuality(source: fallback.source, acceptance: .unverified)
                )
                return finishTap(.accepted(hit), steps: steps, point: point, context: context)
            }
            steps.append(fallback.source.rawValue + ": " + Strings.Diagnostics.rayMissed + " y=" + ARDiagnostics.meters(fallback.y))
        } else {
            steps.append(Strings.Diagnostics.heightUnknown)
        }
        if let firstRejection {
            return finishTap(.rejected(firstRejection), steps: steps, point: point, context: context)
        }
        return finishTap(.notFound, steps: steps, point: point, context: context)
    }

    /// Remembers the countertop height (first verified measured tap; replaced when a known floor says
    /// the remembered one is not at countertop height), logs the tap, feeds diagnostics.
    private func finishTap(
        _ resolution: TapResolution,
        steps: [String],
        point: CGPoint,
        context: SurfaceContext
    ) -> TapResolution {
        let summary: String
        switch resolution {
        case .accepted(let hit):
            if hit.quality.isRememberable {
                let settings = AppConfig.surfaceFilterSettings
                let rememberedIsValid = rememberedCounterY.map { y in
                    SurfaceFilter.isHeightAllowed(
                        pointY: y,
                        floorY: context.floorY,
                        minHeight: settings.minHeight,
                        maxHeight: settings.maxHeight
                    )
                } ?? false
                if !rememberedIsValid {
                    rememberedCounterY = hit.position.y
                }
            }
            summary = Strings.Diagnostics.accepted + " " + hit.source.rawValue
        case .rejected(let rejection):
            summary = Strings.Diagnostics.rejected + " " + ARDiagnostics.describe(rejection)
        case .notFound:
            summary = Strings.Diagnostics.notFound
        }
        let floorText = ARDiagnostics.describe(context.floor)
        let cameraText = ARDiagnostics.meters(optional: context.cameraY)
        let line = steps.joined(separator: " | ") + " => " + summary
            + " [\(Strings.Diagnostics.camera) y=\(cameraText), \(Strings.Diagnostics.floor) \(floorText)]"
        SessionLog.logger.info("tap (\(Int(point.x)), \(Int(point.y))): \(line, privacy: .public)")
        diagnostics.lastTap = line
        lastTableCheck = 0
        return resolution
    }

    /// "Sıfırla": forget the remembered countertop height.
    func resetCounterHeight() {
        rememberedCounterY = nil
    }

    /// v2-b: may this point be a countertop corner? Plane class, LiDAR mesh class around the point,
    /// the height above the floor and, while the floor is unknown, the countertop band below the camera
    /// (TezgahCore `SurfaceFilter`). Infinite planes are height-checked even when unclassified or
    /// classified as table (`CounterHeight.filterSettings`).
    private func evaluateSurface(
        position: SIMD3<Float>,
        planeClass: SurfaceClass?,
        source: HitSource,
        frame: ARFrame?,
        context: SurfaceContext
    ) -> SurfaceDecision {
        guard AppConfig.surfaceFilterEnabled else { return .accepted(.unverified) }
        let settings = CounterHeight.filterSettings(for: source, base: AppConfig.surfaceFilterSettings)
        var meshClass: SurfaceClass?
        if isMeshClassificationActive, let frame {
            meshClass = SurfaceClassifier.meshClass(
                near: position,
                in: frame,
                radius: AppConfig.meshClassRadius,
                minShare: AppConfig.meshClassMinShare
            )
        }
        return SurfaceFilter.decide(
            pointY: position.y,
            planeClass: planeClass,
            meshClass: meshClass,
            floorY: context.floorY,
            cameraY: context.cameraY,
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
        return makeSamCapture(frame: frame)
    }

    /// Camera image + pinhole camera + view mapping of any ARFrame (current or high-resolution).
    private func makeSamCapture(frame: ARFrame) -> SamCapture? {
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

    // MARK: Realistic photo (v4)

    /// A frame for the realistic photo: a high-resolution still when ARKit offers one (iOS 16+;
    /// `AppConfig.realisticPhotoHighResolution`), else the current video frame.
    func capturePhotoFrame() async -> PhotoCapture? {
        var frame: ARFrame?
        var isHighResolution = false
        if AppConfig.realisticPhotoHighResolution {
            // TODO(mac): `ARSession.captureHighResolutionFrame(completion:)` (iOS 16) works without changing the
            // session's video format and returns an image bigger than 1920x1440 with matching intrinsics
            // (Console "Photo": "frame WxH highRes=true"); if it errors, the current frame is used (fine).
            frame = await withCheckedContinuation { (continuation: CheckedContinuation<ARFrame?, Never>) in
                arView.session.captureHighResolutionFrame { captured, error in
                    if let error {
                        PhotoLog.logger.info("high-resolution frame failed: \(String(describing: error), privacy: .public)")
                    }
                    continuation.resume(returning: captured)
                }
            }
            isHighResolution = frame != nil
        }
        if frame == nil { frame = arView.session.currentFrame }
        guard let frame, let capture = makeSamCapture(frame: frame) else { return nil }
        let buffer = frame.capturedImage
        return PhotoCapture(
            pixelBuffer: buffer,
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            geometry: capture.geometry,
            camera: capture.camera,
            ambientIntensity: frame.lightEstimate.map { Float($0.ambientIntensity) },
            isHighResolution: isHighResolution
        )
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

    /// Shows corner markers and the lines between them (closing line when `closed`); v5: closed hole
    /// outlines and the hole being drawn ("Hariç tut") in `holeColor`.
    func showDrawing(
        points: [SIMD3<Float>],
        color: UIColor,
        closed: Bool,
        holes: [[SIMD3<Float>]] = [],
        pendingHole: [SIMD3<Float>] = [],
        holeColor: UIColor = .systemRed
    ) {
        clearDrawing()
        addPolyline(points, material: UnlitMaterial(color: color), closed: closed)
        let holeMaterial = UnlitMaterial(color: holeColor)
        for hole in holes {
            addPolyline(hole, material: holeMaterial, closed: true)
        }
        addPolyline(pendingHole, material: holeMaterial, closed: false)
    }

    private func addPolyline(_ points: [SIMD3<Float>], material: UnlitMaterial, closed: Bool) {
        guard !points.isEmpty else { return }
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

    /// v5 corner drag: where the camera ray through a screen point meets the horizontal plane y = `planeY`.
    func worldPoint(through point: CGPoint, planeY: Float) -> SIMD3<Float>? {
        guard let ray = arView.ray(through: point) else { return nil }
        return CounterHeight.intersect(
            origin: ray.origin,
            direction: ray.direction,
            planeY: planeY,
            maxDistance: AppConfig.fallbackMaxDistance
        )
    }

    // MARK: Diagnostics: occlusion A/B (v5)

    /// Diagnostics only: switches scene occlusion (LiDAR) and people occlusion off / back on, to see
    /// whether occlusion hides part of the stone. Restored when diagnostics close; never persisted.
    // TODO(mac): `ARView.RenderOptions.disablePersonOcclusion` compiles (iOS 13.4+); with "Oklüzyon kapalı" a
    // hand over the stone is no longer in front of it, and on a LiDAR device cups on the counter are covered.
    func setOcclusionSuppressed(_ suppressed: Bool) {
        if isSceneOcclusionActive {
            if suppressed {
                arView.environment.sceneUnderstanding.options.remove(.occlusion)
            } else {
                arView.environment.sceneUnderstanding.options.insert(.occlusion)
            }
        }
        if suppressed {
            arView.renderOptions.insert(.disablePersonOcclusion)
        } else {
            arView.renderOptions.remove(.disablePersonOcclusion)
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
