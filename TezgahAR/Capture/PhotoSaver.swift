import Foundation
import Photos
import UIKit

/// Saves photos / videos to the Photos library with add-only permission.
enum PhotoSaver {
    enum SaveError: Error {
        case notAuthorized
    }

    /// Asks for add-only access if needed; true when saving is allowed.
    static func requestAddAccess() async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            return true
        case .notDetermined:
            let newStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            return newStatus == .authorized || newStatus == .limited
        default:
            return false
        }
    }

    // TODO(mac): Xcode 16+ may warn that the non-Sendable UIImage is captured by the
    // `performChanges` closure; a warning only in Swift 5 mode (no data race: read-only use).
    static func save(image: UIImage) async throws {
        guard await requestAddAccess() else { throw SaveError.notAuthorized }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }

    static func saveVideo(at url: URL) async throws {
        guard await requestAddAccess() else { throw SaveError.notAuthorized }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
