import RealityKit
import SwiftUI
import UIKit

/// Hosts the session manager's ARView in SwiftUI and forwards taps (ARView coordinates).
struct ARContainerView: UIViewRepresentable {
    let session: ARSessionManager
    let onTap: (CGPoint) -> Void

    private static let tapName = "tezgah.tap"

    func makeCoordinator() -> Coordinator {
        Coordinator(onTap: onTap)
    }

    func makeUIView(context: Context) -> ARView {
        let view = session.arView
        // The ARView outlives this representable; never stack two tap recognizers.
        for recognizer in view.gestureRecognizers ?? [] where recognizer.name == ARContainerView.tapName {
            view.removeGestureRecognizer(recognizer)
        }
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.name = ARContainerView.tapName
        view.addGestureRecognizer(tap)
        session.start()
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.onTap = onTap
    }

    // UIKit delivers target-action calls on the main thread. Requires Xcode 16+ SDK, where
    // UIViewRepresentable (incl. makeCoordinator / makeUIView) is @MainActor.
    // TODO(mac): if an older Xcode reports an isolation error in makeCoordinator, remove @MainActor here.
    @MainActor
    final class Coordinator: NSObject {
        var onTap: (CGPoint) -> Void

        init(onTap: @escaping (CGPoint) -> Void) {
            self.onTap = onTap
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            onTap(recognizer.location(in: view))
        }
    }
}
