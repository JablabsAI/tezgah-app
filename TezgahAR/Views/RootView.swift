import SwiftUI

/// Routes between startup states and the AR screen.
struct RootView: View {
    @ObservedObject var appState: AppState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content
            .task {
                await appState.bootstrap()
            }
            .onChange(of: scenePhase) { _, newPhase in
                // Coming back from Settings after granting the camera permission.
                if newPhase == .active, case .cameraDenied = appState.stage {
                    Task { await appState.bootstrap() }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch appState.stage {
        case .loading:
            ZStack {
                Color.black.ignoresSafeArea()
                ProgressView()
                    .tint(appState.theme?.accent ?? .white)
            }
        case .configError(let message):
            MessageScreen(
                systemImage: "exclamationmark.triangle",
                title: Strings.Errors.configTitle,
                message: message,
                accent: appState.theme?.accent ?? .white,
                logo: appState.theme?.logo
            )
        case .unsupported:
            UnsupportedDeviceView(theme: appState.theme)
        case .cameraDenied:
            PermissionDeniedView(theme: appState.theme) {
                Task { await appState.bootstrap() }
            }
        case .ready(let viewModel):
            ARScreen(
                viewModel: viewModel,
                session: viewModel.session,
                catalog: viewModel.catalog,
                recorder: viewModel.recorder,
                labelStore: viewModel.labelStore
            )
        }
    }
}
