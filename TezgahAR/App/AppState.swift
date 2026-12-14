import Foundation
import TezgahCore

/// Startup: brand + catalog -> AR support -> camera permission -> main screen.
@MainActor
final class AppState: ObservableObject {
    enum Stage {
        case loading
        case configError(String)
        case unsupported
        case cameraDenied
        case ready(CounterViewModel)
    }

    @Published private(set) var stage: Stage = .loading
    @Published private(set) var theme: BrandTheme?

    private var catalog: CatalogStore?
    private var isBootstrapping = false

    func bootstrap() async {
        guard !isBootstrapping else { return }
        if case .ready = stage { return }
        isBootstrapping = true
        defer { isBootstrapping = false }

        let theme: BrandTheme
        if let loaded = self.theme {
            theme = loaded
        } else {
            do {
                theme = try BrandLoader.load()
                self.theme = theme
            } catch {
                #if DEBUG
                print("[App] brand config error: \(error)")
                #endif
                stage = .configError(Strings.Errors.brandConfig)
                return
            }
        }

        let catalog: CatalogStore
        if let loaded = self.catalog {
            catalog = loaded
        } else {
            catalog = CatalogStore()
            do {
                try catalog.load()
                self.catalog = catalog
            } catch {
                #if DEBUG
                print("[App] catalog error: \(error)")
                #endif
                stage = .configError(Strings.Errors.catalog)
                return
            }
        }

        guard ARSessionManager.isSupported else {
            stage = .unsupported
            return
        }

        guard await CameraPermission.request() else {
            stage = .cameraDenied
            return
        }

        let viewModel = CounterViewModel(
            session: ARSessionManager(),
            catalog: catalog,
            recorder: RecordingManager(),
            theme: theme,
            segmenter: SamSegmenter.makeIfAvailable()
        )
        stage = .ready(viewModel)
    }
}
