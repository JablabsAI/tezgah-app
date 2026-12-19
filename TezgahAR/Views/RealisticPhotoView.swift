import SwiftUI
import UIKit

/// Realistic photo result (v4): before / after slider, "Kaydet" (Photos, add-only) and "Paylaş"
/// (share sheet: WhatsApp, Messages, …).
struct RealisticPhotoView: View {
    let photo: RealisticPhoto
    let accent: Color
    /// Saves to Photos; returns the message to show.
    let onSave: (UIImage) async -> String
    let onClose: () -> Void

    /// Share of the width that shows the "before" image (from the left).
    @State private var split: CGFloat = 0.5
    @State private var message: String?
    @State private var shareItem: ShareItem?
    @State private var isSaving = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 12) {
                header
                comparison
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let message {
                    Text(message)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }
                buttons
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .tint(accent)
        .sheet(item: $shareItem) { item in
            ShareSheet(items: item.items)
                .ignoresSafeArea()
        }
    }

    private var header: some View {
        HStack {
            Text(Strings.Capture.realisticTitle)
                .font(.headline)
                .foregroundStyle(.white)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .accessibilityLabel(Strings.Button.close)
        }
        .padding(.top, 4)
    }

    /// Both images at the same aspect-fit size; the "before" image is clipped to the left part.
    private var comparison: some View {
        GeometryReader { proxy in
            let size = fittedSize(image: photo.after.size, in: proxy.size)
            ZStack(alignment: .leading) {
                Image(uiImage: photo.after)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                Image(uiImage: photo.before)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: size.width * split)
                    }
                // Divider + handle.
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: size.height)
                    .offset(x: size.width * split - 1)
                Circle()
                    .fill(Color.white)
                    .frame(width: 32, height: 32)
                    .overlay(
                        Image(systemName: "arrow.left.and.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.black)
                    )
                    .offset(x: size.width * split - 16)
                labels(width: size.width)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard size.width > 0 else { return }
                        split = min(max(value.location.x / size.width, 0), 1)
                    }
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func labels(width: CGFloat) -> some View {
        VStack {
            HStack {
                tag(Strings.Capture.before)
                Spacer()
                tag(Strings.Capture.after)
            }
            Spacer()
        }
        .padding(8)
        .frame(width: width)
        .allowsHitTesting(false)
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.5), in: Capsule())
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button {
                guard !isSaving else { return }
                isSaving = true
                Task {
                    let text = await onSave(photo.after)
                    withAnimation { message = text }
                    isSaving = false
                }
            } label: {
                Label(Strings.Button.save, systemImage: "square.and.arrow.down")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .disabled(isSaving)

            Button {
                shareItem = ShareItem(items: [photo.after])
            } label: {
                Label(Strings.Button.share, systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .accessibilityHint(Strings.Capture.shareHint)
        }
    }

    private func fittedSize(image: CGSize, in container: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0, container.width > 0, container.height > 0 else { return .zero }
        let scale = min(container.width / image.width, container.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }
}
