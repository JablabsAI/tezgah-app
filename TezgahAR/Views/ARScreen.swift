import SwiftUI
import UIKit
import TezgahCore

/// Main screen: full-screen camera + translucent controls.
struct ARScreen: View {
    @ObservedObject var viewModel: CounterViewModel
    @ObservedObject var session: ARSessionManager
    @ObservedObject var catalog: CatalogStore
    @ObservedObject var recorder: RecordingManager
    let labelStore: EdgeLabelStore

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    /// Placed-stone drawer expanded (v4); collapses to one row so the countertop stays visible.
    @State private var isPanelExpanded = true

    private var theme: BrandTheme { viewModel.theme }

    var body: some View {
        ZStack {
            ARContainerView(
                session: session,
                onTap: { point in viewModel.handleTap(at: point) },
                canStartDrag: { point in viewModel.canDragCorner(at: point) },
                onDrag: { state, point in viewModel.handleDrag(state: state, at: point) }
            )
            .ignoresSafeArea()

            // v5 diagnostic views (raw mask / contour / live polygon); nothing unless switched on.
            DiagnosticLayersView(store: session.diagnostics, viewModel: viewModel, labelStore: labelStore)

            // v3: detected countertop mask, shown for a moment (view-sized image, same frame as the ARView).
            if let overlay = viewModel.samOverlay {
                Image(uiImage: overlay)
                    .resizable()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if recorder.isRecording {
                RecordingOverlayView(startedAt: recorder.startedAt) {
                    Task { await viewModel.stopRecording() }
                }
            } else {
                EdgeLabelsView(store: labelStore, accent: theme.accent)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                GeometryReader { proxy in
                    controls(compact: proxy.size.height < AppConfig.compactLayoutMaxHeight)
                }
            }

            if viewModel.isPreparingPhoto {
                PreparingPhotoView()
                    .transition(.opacity)
            }
        }
        .tint(theme.accent)
        .sheet(item: $viewModel.shareItem) { item in
            ShareSheet(items: item.items)
                .ignoresSafeArea()
        }
        .fullScreenCover(item: $viewModel.realisticPhoto) { photo in
            RealisticPhotoView(
                photo: photo,
                accent: theme.accent,
                onSave: { image in await viewModel.saveToPhotos(image) },
                onClose: { viewModel.realisticPhoto = nil }
            )
        }
        .onChange(of: viewModel.phase) { _, newPhase in
            // Every new stone starts with the full drawer (stone strip + price).
            if newPhase == .placed { isPanelExpanded = true }
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Leaving the app while recording: stop and save safely.
            // TODO(mac): verify on device that the file is still written when backgrounding
            // (ReplayKit may stop by itself; then stopRecording reports an error and a toast shows).
            if newPhase == .background, recorder.isRecording {
                Task { await viewModel.stopRecording() }
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: Controls

    /// v4 focus layout: thin top bar, the camera in the middle, one compact panel at the bottom.
    private func controls(compact: Bool) -> some View {
        VStack(spacing: compact ? 6 : 10) {
            TopBar(theme: theme, hint: session.isCoachingActive ? nil : hintText, toast: viewModel.toast, compact: compact) {
                viewModel.toggleDiagnostics()
            }

            // Hidden diagnostics (long press on the top bar); renders nothing while off.
            DiagnosticsOverlayView(store: session.diagnostics, compact: compact)
            DiagnosticTogglesView(store: session.diagnostics, compact: compact) { suppressed in
                viewModel.setOcclusionSuppressed(suppressed)
            }

            Spacer(minLength: 0)

            if !session.isCoachingActive {
                switch viewModel.phase {
                case .drawing:
                    controlPanel(compact: compact)
                case .placed:
                    PlacedPanelView(
                        isExpanded: $isPanelExpanded,
                        compact: compact,
                        item: viewModel.selectedItem,
                        thumbnail: viewModel.selectedItem.flatMap { catalog.thumbnails[$0.id] },
                        measurement: viewModel.measurement,
                        estimate: viewModel.estimate,
                        isApproximate: viewModel.isMeasurementApproximate,
                        isBusy: viewModel.isBusy,
                        catalogStrip: AnyView(
                            CatalogStripView(
                                items: catalog.items,
                                thumbnails: catalog.thumbnails,
                                selectedID: viewModel.selectedItem?.id,
                                accent: theme.accent,
                                compact: compact
                            ) { item in
                                viewModel.select(item)
                            }
                        ),
                        onPhoto: { Task { await viewModel.takePhoto() } },
                        onWhatsApp: { openWhatsApp() }
                    ) {
                        controlPanel(compact: compact)
                    }
                }
            }
        }
        .padding(.horizontal, compact ? 8 : 12)
        .padding(.bottom, compact ? 4 : 8)
        .animation(.easeInOut(duration: 0.2), value: viewModel.samState)
        .task(id: viewModel.toastID) {
            await viewModel.dismissToastAfterDelay()
        }
    }

    private func controlPanel(compact: Bool) -> some View {
        ControlPanelView(
            phase: viewModel.phase,
            canUndo: viewModel.canUndo,
            canFinish: viewModel.canFinish,
            isBusy: viewModel.isBusy || viewModel.isSamBusy,
            samMode: samMode,
            excludeMode: excludeMode,
            compact: compact,
            onSam: { viewModel.startSam() },
            onSamCancel: { viewModel.cancelSam() },
            onUndo: { viewModel.undo() },
            onReset: { viewModel.reset() },
            onFinish: { viewModel.finish() },
            onExclude: { viewModel.toggleExclude() },
            onPhoto: { Task { await viewModel.takePhoto() } },
            onVideo: { Task { await viewModel.startRecording() } },
            onWhatsApp: { openWhatsApp() }
        )
    }

    /// v3 button: hidden without models, disabled until a horizontal surface is known.
    private var samMode: ControlPanelView.SamMode {
        guard viewModel.isSamUsable, viewModel.phase == .drawing else { return .hidden }
        switch viewModel.samState {
        case .idle: return .available(enabled: viewModel.canStartSam)
        case .awaitingTap: return .awaitingTap
        case .detecting, .showingMask: return .detecting
        }
    }

    /// v5 "Hariç tut" button.
    private var excludeMode: ControlPanelView.ExcludeMode {
        guard viewModel.isExcludeAvailable else { return .hidden }
        if viewModel.isExcluding { return .active }
        return .available(enabled: viewModel.canToggleExclude)
    }

    private var hintText: String {
        if viewModel.isExcluding { return Strings.Hint.excluding }
        switch viewModel.samState {
        case .awaitingTap: return Strings.Sam.tapOnce
        case .detecting, .showingMask: return Strings.Sam.detecting
        case .idle: break
        }
        if !session.isTrackingNormal && viewModel.phase == .drawing {
            return Strings.Hint.moveSlowly
        }
        switch viewModel.phase {
        case .drawing:
            switch viewModel.pointCount {
            case 0:
                // White / glossy countertop ARKit cannot see: suggest putting something textured on it.
                if viewModel.showsSurfaceTip { return Strings.Hint.whiteSurfaceTip }
                // v2-b: ARKit classified a plane as table -> tell the user the countertop is found.
                return session.isTableDetected ? Strings.Hint.counterFound : Strings.Hint.tapFirstCorner
            case 1, 2: return Strings.Hint.tapNextCorner
            default: return Strings.Hint.tapMoreOrFinish
            }
        case .placed:
            return Strings.Hint.pickStone
        }
    }

    private func openWhatsApp() {
        guard let url = viewModel.whatsappURL() else { return }
        // wa.me opens WhatsApp when installed, otherwise Safari.
        openURL(url)
    }
}

/// Logo + current hint / toast. A 2 s long press toggles the hidden diagnostics mode.
private struct TopBar: View {
    let theme: BrandTheme
    let hint: String?
    let toast: String?
    var compact = false
    let onLongPress: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: compact ? 8 : 10) {
            if let logo = theme.logo {
                Image(uiImage: logo)
                    .resizable()
                    .scaledToFit()
                    .frame(width: compact ? 26 : 36, height: compact ? 26 : 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityLabel(Strings.Accessibility.logo)
            }
            if let text = toast ?? hint {
                Text(text)
                    .font((compact ? Font.footnote : Font.subheadline).weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(compact ? 2 : 3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
                    .id(text)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, compact ? 10 : 12)
        .padding(.vertical, compact ? 6 : 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onLongPressGesture(minimumDuration: AppConfig.diagnosticsLongPress, perform: onLongPress)
        .animation(.easeInOut(duration: 0.2), value: toast ?? hint)
    }
}

/// Hidden diagnostics text (monospaced, readable in screen recordings). Nothing while off.
private struct DiagnosticsOverlayView: View {
    @ObservedObject var store: DiagnosticsStore
    /// Small screens: smaller text, at most 14 lines (the camera must stay visible in test videos).
    var compact = false

    var body: some View {
        if store.isEnabled {
            Text(store.text)
                .font(.system(size: compact ? 9 : 12, weight: .regular, design: .monospaced))
                .lineLimit(compact ? 14 : nil)
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .allowsHitTesting(false)
        }
    }
}

/// v5 diagnostics switches (only while diagnostics are on): raw mask, contour, live polygon, occlusion A/B.
private struct DiagnosticTogglesView: View {
    @ObservedObject var store: DiagnosticsStore
    var compact = false
    let onOcclusion: (Bool) -> Void

    var body: some View {
        if store.isEnabled {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    toggle(Strings.Diagnostics.toggleMask, isOn: store.showsRawMask) { store.showsRawMask.toggle() }
                    toggle(Strings.Diagnostics.toggleContour, isOn: store.showsContour) { store.showsContour.toggle() }
                    toggle(Strings.Diagnostics.togglePolygon, isOn: store.showsPolygon) { store.showsPolygon.toggle() }
                    toggle(Strings.Diagnostics.toggleOcclusion, isOn: store.suppressesOcclusion) {
                        onOcclusion(!store.suppressesOcclusion)
                    }
                }
                if store.showsRawMask || store.showsContour {
                    Text(Strings.Diagnostics.frozenFrameNote)
                        .font(.system(size: compact ? 9 : 11))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func toggle(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: compact ? 11 : 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
                .frame(minHeight: 36)
                .foregroundStyle(isOn ? Color.black : Color.white)
                .background(isOn ? Color.yellow : Color.black.opacity(0.55), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// v5 diagnostic layers over the camera. Raw mask / contour: the last selection's frozen frame (they
/// slide when the phone moves). Polygon: the current outline (accent) and holes (red) projected live.
private struct DiagnosticLayersView: View {
    @ObservedObject var store: DiagnosticsStore
    @ObservedObject var viewModel: CounterViewModel
    @ObservedObject var labelStore: EdgeLabelStore

    var body: some View {
        ZStack {
            if store.isEnabled, store.showsRawMask, let image = viewModel.samDebugMask {
                Image(uiImage: image).resizable()
            }
            if store.isEnabled, store.showsContour, let image = viewModel.samDebugContour {
                Image(uiImage: image).resizable()
            }
            if store.isEnabled, store.showsPolygon {
                PolygonDebugShape(points: labelStore.debugOutline)
                    .stroke(viewModel.theme.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 4]))
                ForEach(Array(labelStore.debugHoles.enumerated()), id: \.offset) { _, hole in
                    PolygonDebugShape(points: hole)
                        .stroke(Color.red, style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Closed polyline through view points; a nil point (behind the camera / off view) breaks the line.
private struct PolygonDebugShape: Shape {
    let points: [CGPoint?]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let n = points.count
        guard n >= 2 else { return path }
        for i in 0..<n {
            guard let a = points[i], let b = points[(i + 1) % n] else { continue }
            if n == 2, i == 1 { break }
            path.move(to: a)
            path.addLine(to: b)
            path.addEllipse(in: CGRect(x: a.x - 4, y: a.y - 4, width: 8, height: 8))
        }
        return path
    }
}

/// Full-screen dim + spinner while the realistic photo is made (a second or two).
private struct PreparingPhotoView: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(Strings.Capture.preparingPhoto)
                    .font(.subheadline.weight(.medium))
            }
            .padding(20)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}
