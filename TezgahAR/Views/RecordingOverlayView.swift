import SwiftUI

/// Recording mode: every control hidden, only a small stop button with elapsed time.
struct RecordingOverlayView: View {
    let startedAt: Date?
    let onStop: () -> Void

    var body: some View {
        VStack {
            Spacer()
            Button(action: onStop) {
                HStack(spacing: 8) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.red)
                    TimelineView(.periodic(from: startedAt ?? Date(), by: 1)) { context in
                        Text(elapsed(at: context.date))
                            .font(.footnote.weight(.semibold).monospacedDigit())
                    }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(.ultraThinMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Strings.Button.stop)
            .accessibilityHint(Strings.Capture.recording)
            .padding(.bottom, 12)
        }
    }

    private func elapsed(at date: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(startedAt ?? date)))
        let minutesPart = seconds / 60
        let secondsPart = seconds % 60
        return String(format: "%d:%02d", minutesPart, secondsPart)
    }
}
