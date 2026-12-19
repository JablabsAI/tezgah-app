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
            ARContainerView(session: session) { point in
                viewModel.handleTap(at: point)
            }
            .ignoresSafeArea()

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
            compact: compact,
            onSam: { viewModel.startSam() },
            onSamCancel: { viewModel.cancelSam() },
            onUndo: { viewModel.undo() },
            onReset: { viewModel.reset() },
            onFinish: { viewModel.finish() },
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

    private var hintText: String {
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
