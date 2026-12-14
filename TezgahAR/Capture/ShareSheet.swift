import SwiftUI
import UIKit

/// Something to share (photo or video file).
struct ShareItem: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// UIActivityViewController wrapper for `.sheet(item:)`.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
