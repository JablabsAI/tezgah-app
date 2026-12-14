import SwiftUI
import UIKit

/// Full-screen message (errors, unsupported device, permission).
struct MessageScreen<Actions: View>: View {
    let systemImage: String
    let title: String
    let message: String
    let accent: Color
    let logo: UIImage?
    let actions: Actions

    init(
        systemImage: String,
        title: String,
        message: String,
        accent: Color,
        logo: UIImage?,
        @ViewBuilder actions: () -> Actions
    ) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.accent = accent
        self.logo = logo
        self.actions = actions()
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                if let logo {
                    Image(uiImage: logo)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .accessibilityLabel(Strings.Accessibility.logo)
                }
                Image(systemName: systemImage)
                    .font(.system(size: 44, weight: .regular))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                actions
            }
            .padding(32)
            .frame(maxWidth: 480)
        }
        .tint(accent)
    }
}

extension MessageScreen where Actions == EmptyView {
    init(systemImage: String, title: String, message: String, accent: Color, logo: UIImage?) {
        self.init(systemImage: systemImage, title: title, message: message, accent: accent, logo: logo) {
            EmptyView()
        }
    }
}

/// ARKit world tracking not available (old device / simulator).
struct UnsupportedDeviceView: View {
    let theme: BrandTheme?

    var body: some View {
        MessageScreen(
            systemImage: "arkit",
            title: Strings.Unsupported.title,
            message: Strings.Unsupported.body,
            accent: theme?.accent ?? .white,
            logo: theme?.logo
        )
    }
}

/// Camera permission denied: explain + open Settings.
struct PermissionDeniedView: View {
    let theme: BrandTheme?
    let onRetry: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        MessageScreen(
            systemImage: "camera.fill",
            title: Strings.Permission.cameraTitle,
            message: Strings.Permission.cameraBody,
            accent: theme?.accent ?? .white,
            logo: theme?.logo
        ) {
            VStack(spacing: 12) {
                Button {
                    if let url = CameraPermission.settingsURL { openURL(url) }
                } label: {
                    Text(Strings.Button.openSettings)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)

                Button(action: onRetry) {
                    Text(Strings.Button.retry)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 8)
        }
    }
}
