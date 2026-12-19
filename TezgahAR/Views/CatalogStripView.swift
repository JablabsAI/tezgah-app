import SwiftUI
import UIKit
import TezgahCore

/// Horizontal stone picker: thumbnail + brand + name. Tapping swaps the material in place.
struct CatalogStripView: View {
    let items: [CatalogItem]
    let thumbnails: [String: UIImage]
    let selectedID: String?
    let accent: Color
    /// Small screens (v4): smaller cells, lower strip.
    var compact = false
    let onSelect: (CatalogItem) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(items) { item in
                        Button {
                            onSelect(item)
                        } label: {
                            StoneCell(
                                item: item,
                                thumbnail: thumbnails[item.id],
                                isSelected: item.id == selectedID,
                                accent: accent,
                                compact: compact
                            )
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, compact ? 6 : 8)
            }
            .onAppear {
                if let selectedID { proxy.scrollTo(selectedID, anchor: .center) }
            }
        }
        .frame(height: compact ? 92 : 124)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct StoneCell: View {
    let item: CatalogItem
    let thumbnail: UIImage?
    let isSelected: Bool
    let accent: Color
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Group {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.gray.opacity(0.3)
                }
            }
            .frame(width: compact ? 60 : 72, height: compact ? 44 : 60)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? accent : Color.white.opacity(0.15), lineWidth: isSelected ? 3 : 1)
            )
            if !compact {
                Text(item.brand)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(item.name)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .frame(width: compact ? 64 : 76)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
