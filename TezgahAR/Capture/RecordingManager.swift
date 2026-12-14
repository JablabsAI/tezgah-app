import Foundation
import ReplayKit

/// Screen recording of the app (ReplayKit), microphone off. The file is written with
/// `stopRecording(withOutput:)` to a temporary URL.
@MainActor
final class RecordingManager: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var startedAt: Date?

    private let recorder = RPScreenRecorder.shared()

    var isAvailable: Bool { recorder.isAvailable }

    func start() async throws {
        guard !isRecording else { return }
        recorder.isMicrophoneEnabled = false
        recorder.isCameraEnabled = false
        let recorder = self.recorder
        // First use shows the system "allow screen recording" prompt; declining throws here.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            recorder.startRecording { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        isRecording = true
        startedAt = Date()
    }

    /// Stops and returns the movie file URL (temporary directory).
    func stop() async throws -> URL {
        // TODO(mac): confirm ReplayKit writes a playable file for the ".mp4" extension
        // (if not, switch to ".mov"); both can be added to Photos.
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tezgah-\(UUID().uuidString)")
            .appendingPathExtension("mp4")
        let recorder = self.recorder
        defer {
            isRecording = recorder.isRecording
            if !isRecording { startedAt = nil }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            recorder.stopRecording(withOutput: url) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        return url
    }
}
