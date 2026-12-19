import SwiftUI
import UIKit
import TezgahCore

/// Bottom drawer after "Bitti" (v4 focus layout): expanded = price card + stone strip + buttons;
/// collapsed = one row (stone, area, price, photo, WhatsApp) so the countertop stays visible.
/// Drag down / tap the handle to collapse, drag up / tap the row to expand.
struct PlacedPanelView<Controls: View>: View {
    @Binding var isExpanded: Bool
    let compact: Bool
    let item: CatalogItem?
    let thumbnail: UIImage?
    let measurement: CounterMeasurement?
    let estimate: PriceEstimate?
    let isApproximate: Bool
    let isBusy: Bool
    let catalogStrip: AnyView
    let onPhoto: () -> Void
    let onWhatsApp: () -> Void
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        VStack(spacing: compact ? 6 : 8) {
            handle
            if isExpanded {
                if let estimate, let measurement {
                    QuoteCardView(
                        item: item,
                        measurement: measurement,
                        estimate: estimate,
                        isApproximate: isApproximate,
                        compact: compact
                    )
                }
                catalogStrip
                controls()
            } else {
                collapsedRow
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 12)
                .onEnded { value in
                    let dy = value.translation.height
                    if dy > 30, isExpanded {
                        withAnimation(.easeInOut(duration: 0.2)) { isExpanded = false }
                    } else if dy < -30, !isExpanded {
                        withAnimation(.easeInOut(duration: 0.2)) { isExpanded = true }
                    }
                }
        )
    }

    private var handle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
        } label: {
            Capsule()
                .fill(Color.white.opacity(0.7))
                .frame(width: 40, height: 5)
                .frame(maxWidth: .infinity, minHeight: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isExpanded ? Strings.Button.collapse : Strings.Button.expand)
    }

    /// "12,4 m² · 103.540 TL (yaklaşık)". Built step by step: one long `+` chain with a ternary inside
    /// a ViewBuilder made the type checker time out (Xcode 26, device test 2026-12-19).
    private func summaryLine(_ estimate: PriceEstimate) -> String {
        var line: String = estimate.formattedArea
        line += " · "
        line += estimate.formattedTotal
        if isApproximate {
            line += " ("
            line += Strings.Quote.approximate
            line += ")"
        }
        return line
    }

    private var collapsedRow: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded = true }
            } label: {
                HStack(spacing: 10) {
                    Group {
                        if let thumbnail {
                            Image(uiImage: thumbnail)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.gray.opacity(0.3)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item?.name ?? "")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if let estimate {
                            Text(summaryLine(estimate))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Strings.Button.expand)

            Button(action: onPhoto) {
                Image(systemName: "camera")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .disabled(isBusy)
            .accessibilityLabel(Strings.Button.photo)

            Button(action: onWhatsApp) {
                Image(systemName: "message.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .disabled(isBusy)
            .accessibilityLabel(Strings.Button.whatsapp)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
