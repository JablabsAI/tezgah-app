import AVFoundation
import UIKit

@MainActor
enum CameraPermission {
    /// True when the camera may be used; asks the first time.
    static func request() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        default:
            return false
        }
    }

    /// The app's page in the Settings app.
    static var settingsURL: URL? { URL(string: UIApplication.openSettingsURLString) }
}
