import SwiftUI
import TezgahCore

/// Measurement + price card: area, edges, estimated price (with "yaklaşık" without LiDAR).
struct QuoteCardView: View {
    let item: CatalogItem?
    let measurement: CounterMeasurement
    let estimate: PriceEstimate
    let isApproximate: Bool
    /// Small screens (v4): no edge list, tighter padding.
    var compact = false

    /// Kept out of the ViewBuilder: long `+` chains with closures slow the type checker (Xcode 26).
    private var edgesLine: String {
        let parts: [String] = measurement.edgeLengths.map { TurkishFormat.meters($0) }
        return Strings.Quote.edges + ": " + parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Strings.Quote.area)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(estimate.formattedArea)
                            .font((compact ? Font.headline : Font.title3).weight(.semibold).monospacedDigit())
                        if isApproximate {
                            Text(Strings.Quote.approximate)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.orange.opacity(0.25)))
                        }
                    }
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Strings.Quote.estimatedPrice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(estimate.formattedTotal)
                        .font((compact ? Font.headline : Font.title3).weight(.bold).monospacedDigit())
                        .foregroundStyle(.tint)
                }
            }
            HStack(spacing: 6) {
                if let item {
                    Text(item.displayNameWithCode)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(Strings.Quote.unitPrice(estimate.formattedUnitPrice))
                    .monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if !compact {
                Text(edgesLine)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(compact ? 8 : 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
