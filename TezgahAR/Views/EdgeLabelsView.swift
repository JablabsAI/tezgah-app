import SwiftUI

/// Edge length labels positioned at the projected edge midpoints (ARView coordinates;
/// this view must fill the same full-screen frame as the ARView).
struct EdgeLabelsView: View {
    @ObservedObject var store: EdgeLabelStore
    let accent: Color

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(store.labels) { label in
                Text(label.text)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .overlay(Capsule().stroke(accent, lineWidth: 1))
                    .fixedSize()
                    .position(label.position)
                    .accessibilityLabel(Strings.Accessibility.edgeLabel(label.id, label.text))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
