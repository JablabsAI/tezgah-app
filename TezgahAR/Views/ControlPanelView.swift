import SwiftUI

/// Bottom control panel. Drawing: [Tek dokunuşla seç] + Geri al / Sıfırla / Bitti. Placed: Geri al /
/// Sıfırla / Fotoğraf / Video + WhatsApp quote button.
struct ControlPanelView: View {
    /// One-tap selection button (v3).
    enum SamMode: Equatable {
        case hidden
        case available(enabled: Bool)
        case awaitingTap
        case detecting
    }

    let phase: CounterViewModel.Phase
    let canUndo: Bool
    let canFinish: Bool
    let isBusy: Bool
    let samMode: SamMode
    let onSam: () -> Void
    let onSamCancel: () -> Void
    let onUndo: () -> Void
    let onReset: () -> Void
    let onFinish: () -> Void
    let onPhoto: () -> Void
    let onVideo: () -> Void
    let onWhatsApp: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if phase == .drawing {
                samRow
            }
            HStack(spacing: 8) {
                PanelButton(title: Strings.Button.undo, systemImage: "arrow.uturn.backward", action: onUndo)
                    .disabled(!canUndo || isBusy)
                PanelButton(title: Strings.Button.reset, systemImage: "arrow.counterclockwise", action: onReset)
                    .disabled(!canUndo || isBusy)
                switch phase {
                case .drawing:
                    PanelButton(title: Strings.Button.done, systemImage: "checkmark", prominent: true, action: onFinish)
                        .disabled(!canFinish || isBusy)
                case .placed:
                    PanelButton(title: Strings.Button.photo, systemImage: "camera", action: onPhoto)
                        .disabled(isBusy)
                    PanelButton(title: Strings.Button.video, systemImage: "record.circle", action: onVideo)
                        .disabled(isBusy)
                }
            }
            if phase == .placed {
                Button(action: onWhatsApp) {
                    Label(Strings.Button.whatsapp, systemImage: "message.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .disabled(isBusy)
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private var samRow: some View {
        switch samMode {
        case .hidden:
            EmptyView()
        case .available(let enabled):
            Button(action: onSam) {
                Label(Strings.Button.oneTap, systemImage: "wand.and.stars")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .disabled(!enabled)
        case .awaitingTap:
            Button(action: onSamCancel) {
                Label(Strings.Button.cancel, systemImage: "xmark")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 14))
        case .detecting:
            HStack(spacing: 12) {
                ProgressView()
                Text(Strings.Sam.detecting)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Button(Strings.Button.cancel, action: onSamCancel)
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 48)
        }
    }
}

/// Large (>= 44 pt) icon + caption button.
private struct PanelButton: View {
    let title: String
    let systemImage: String
    var prominent = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(PanelButtonStyle(prominent: prominent))
        .opacity(isEnabled ? 1 : 0.4)
    }
}

private struct PanelButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(prominent ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.08)))
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
