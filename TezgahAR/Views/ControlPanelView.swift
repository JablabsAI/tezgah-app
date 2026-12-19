import SwiftUI

/// Bottom control panel. Drawing: [Tek dokunuşla seç] + Geri al / Sıfırla / Bitti. Placed: Geri al /
/// Sıfırla / Fotoğraf / Video + WhatsApp quote button.
/// Compact (small screens, v4): one row of 44 pt icon buttons (captions only as accessibility labels),
/// so the camera keeps most of the screen while corners are marked.
struct ControlPanelView: View {
    /// One-tap selection button (v3).
    enum SamMode: Equatable {
        case hidden
        case available(enabled: Bool)
        case awaitingTap
        case detecting
    }

    /// "Hariç tut" button (v5): draw a hole by hand.
    enum ExcludeMode: Equatable {
        case hidden
        case available(enabled: Bool)
        /// Drawing a hole: the button closes it.
        case active
    }

    let phase: CounterViewModel.Phase
    let canUndo: Bool
    let canFinish: Bool
    let isBusy: Bool
    let samMode: SamMode
    var excludeMode: ExcludeMode = .hidden
    var compact = false
    let onSam: () -> Void
    let onSamCancel: () -> Void
    let onUndo: () -> Void
    let onReset: () -> Void
    let onFinish: () -> Void
    var onExclude: () -> Void = {}
    let onPhoto: () -> Void
    let onVideo: () -> Void
    let onWhatsApp: () -> Void

    var body: some View {
        VStack(spacing: compact ? 6 : 10) {
            if phase == .drawing, !(compact && isSamIdleOrHidden) {
                samRow
            }
            HStack(spacing: compact ? 6 : 8) {
                if compact, phase == .drawing, case .available(let enabled) = samMode {
                    PanelButton(title: Strings.Button.oneTapShort, systemImage: "wand.and.stars", compact: true,
                                showsTitle: true, accessibility: Strings.Button.oneTap, action: onSam)
                        .disabled(!enabled || isBusy)
                }
                PanelButton(title: Strings.Button.undo, systemImage: "arrow.uturn.backward", compact: compact, action: onUndo)
                    .disabled(!canUndo || isBusy)
                PanelButton(title: Strings.Button.reset, systemImage: "arrow.counterclockwise", compact: compact, action: onReset)
                    .disabled(!canUndo || isBusy)
                switch phase {
                case .drawing:
                    excludeButton
                    PanelButton(title: Strings.Button.done, systemImage: "checkmark", prominent: true, compact: compact,
                                showsTitle: true, action: onFinish)
                        .disabled(!canFinish || isBusy)
                case .placed:
                    PanelButton(title: Strings.Button.photo, systemImage: "camera", compact: compact, action: onPhoto)
                        .disabled(isBusy)
                    PanelButton(title: Strings.Button.video, systemImage: "record.circle", compact: compact, action: onVideo)
                        .disabled(isBusy)
                }
            }
            if phase == .placed {
                Button(action: onWhatsApp) {
                    Label(Strings.Button.whatsapp, systemImage: "message.fill")
                        .font(compact ? .subheadline.weight(.semibold) : .headline)
                        .frame(maxWidth: .infinity, minHeight: compact ? 44 : 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .disabled(isBusy)
            }
        }
        .padding(compact ? 6 : 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: compact ? 18 : 22, style: .continuous))
    }

    @ViewBuilder
    private var excludeButton: some View {
        switch excludeMode {
        case .hidden:
            EmptyView()
        case .available(let enabled):
            PanelButton(title: Strings.Button.exclude, systemImage: "scissors", compact: compact, action: onExclude)
                .disabled(!enabled || isBusy)
        case .active:
            PanelButton(title: Strings.Button.excludeDone, systemImage: "checkmark.circle", prominent: true,
                        compact: compact, action: onExclude)
                .disabled(isBusy)
        }
    }

    /// Compact layout puts the idle SAM button into the button row; only the cancel / progress row stays.
    private var isSamIdleOrHidden: Bool {
        switch samMode {
        case .hidden, .available: return true
        case .awaitingTap, .detecting: return false
        }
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
                    .frame(maxWidth: .infinity, minHeight: compact ? 44 : 48)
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
            .frame(minHeight: compact ? 44 : 48)
        }
    }
}

/// Large (>= 44 pt) icon + caption button. Compact: icon only (caption as accessibility label),
/// unless `showsTitle` (the main action keeps its word).
struct PanelButton: View {
    let title: String
    let systemImage: String
    var prominent = false
    var compact = false
    var showsTitle = false
    var accessibility: String?
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Group {
                if compact {
                    HStack(spacing: 6) {
                        Image(systemName: systemImage)
                            .font(.system(size: 18, weight: .semibold))
                        if showsTitle {
                            Text(title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: systemImage)
                            .font(.system(size: 20, weight: .semibold))
                        Text(title)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PanelButtonStyle(prominent: prominent))
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(accessibility ?? title)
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
