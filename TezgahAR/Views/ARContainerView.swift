import RealityKit
import SwiftUI
import UIKit

/// Hosts the session manager's ARView in SwiftUI and forwards taps (ARView coordinates) and, v5,
/// corner drags (a pan that starts on a corner; elsewhere it never begins, so taps stay unchanged).
struct ARContainerView: UIViewRepresentable {
    let session: ARSessionManager
    let onTap: (CGPoint) -> Void
    var canStartDrag: (CGPoint) -> Bool = { _ in false }
    var onDrag: (UIGestureRecognizer.State, CGPoint) -> Void = { _, _ in }

    private static let tapName = "tezgah.tap"
    private static let dragName = "tezgah.drag"

    func makeCoordinator() -> Coordinator {
        Coordinator(onTap: onTap, canStartDrag: canStartDrag, onDrag: onDrag)
    }

    func makeUIView(context: Context) -> ARView {
        let view = session.arView
        // The ARView outlives this representable; never stack two recognizers of a kind.
        for recognizer in view.gestureRecognizers ?? []
        where recognizer.name == ARContainerView.tapName || recognizer.name == ARContainerView.dragName {
            view.removeGestureRecognizer(recognizer)
        }
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.name = ARContainerView.tapName
        view.addGestureRecognizer(tap)
        let drag = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDrag(_:)))
        drag.name = ARContainerView.dragName
        drag.maximumNumberOfTouches = 1
        drag.delegate = context.coordinator
        view.addGestureRecognizer(drag)
        session.start()
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.canStartDrag = canStartDrag
        context.coordinator.onDrag = onDrag
    }

    // UIKit delivers target-action calls on the main thread. Requires Xcode 16+ SDK, where
    // UIViewRepresentable (incl. makeCoordinator / makeUIView) is @MainActor.
    // TODO(mac): if an older Xcode reports an isolation error in makeCoordinator, remove @MainActor here.
    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTap: (CGPoint) -> Void
        var canStartDrag: (CGPoint) -> Bool
        var onDrag: (UIGestureRecognizer.State, CGPoint) -> Void

        init(
            onTap: @escaping (CGPoint) -> Void,
            canStartDrag: @escaping (CGPoint) -> Bool,
            onDrag: @escaping (UIGestureRecognizer.State, CGPoint) -> Void
        ) {
            self.onTap = onTap
            self.canStartDrag = canStartDrag
            self.onDrag = onDrag
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            onTap(recognizer.location(in: view))
        }

        @objc func handleDrag(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            onDrag(recognizer.state, recognizer.location(in: view))
        }

        // TODO(mac): `UIGestureRecognizerDelegate` conformance of this @MainActor class compiles without
        // isolation errors (Swift 5 mode: at most warnings). A drag must only start on a corner marker.
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer is UIPanGestureRecognizer, let view = gestureRecognizer.view else { return true }
            return canStartDrag(gestureRecognizer.location(in: view))
        }
    }
}
