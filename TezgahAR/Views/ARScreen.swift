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

                controls
            }
        }
        .tint(theme.accent)
        .sheet(item: $viewModel.shareItem) { item in
            ShareSheet(items: item.items)
                .ignoresSafeArea()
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

    private var controls: some View {
        VStack(spacing: 10) {
            TopBar(theme: theme, hint: session.isCoachingActive ? nil : hintText, toast: viewModel.toast)

            Spacer(minLength: 0)

            if !session.isCoachingActive {
                if viewModel.phase == .placed {
                    if let estimate = viewModel.estimate, let measurement = viewModel.measurement {
                        QuoteCardView(
                            item: viewModel.selectedItem,
                            measurement: measurement,
                            estimate: estimate,
                            isApproximate: !viewModel.hasLiDAR
                        )
                    }
                    CatalogStripView(
                        items: catalog.items,
                        thumbnails: catalog.thumbnails,
                        selectedID: viewModel.selectedItem?.id,
                        accent: theme.accent
                    ) { item in
                        viewModel.select(item)
                    }
                }
                ControlPanelView(
                    phase: viewModel.phase,
                    canUndo: viewModel.canUndo,
                    canFinish: viewModel.canFinish,
                    isBusy: viewModel.isBusy || viewModel.isSamBusy,
                    samMode: samMode,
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
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .animation(.easeInOut(duration: 0.2), value: viewModel.samState)
        .task(id: viewModel.toast) {
            await viewModel.dismissToastAfterDelay()
        }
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

/// Logo + current hint / toast.
private struct TopBar: View {
    let theme: BrandTheme
    let hint: String?
    let toast: String?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if let logo = theme.logo {
                Image(uiImage: logo)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityLabel(Strings.Accessibility.logo)
            }
            if let text = toast ?? hint {
                Text(text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
                    .id(text)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .animation(.easeInOut(duration: 0.2), value: toast ?? hint)
    }
}
