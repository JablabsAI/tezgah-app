import ARKit
import Combine
import Foundation
import TezgahCore

/// State of the hidden diagnostics mode (long press on the top bar). Kept apart from the session
/// manager so only the overlay re-renders when its text changes.
@MainActor
final class DiagnosticsStore: ObservableObject {
    @Published private(set) var isEnabled = false
    /// Overlay text, refreshed by the session manager (throttled).
    @Published private(set) var text = ""
    /// Last tap: chain steps and result (set by `ARSessionManager.resolveTap`).
    var lastTap = "-"
    /// Last one-tap selection: time, score, corners / rejection (set by the view model).
    var lastSam = "-"

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if !enabled { text = "" }
    }

    func update(_ newText: String) {
        if newText != text { text = newText }
    }
}

/// Diagnostics text (technical; read from screen recordings of device tests).
enum ARDiagnostics {
    /// "-0.912" (meters, 3 decimals).
    static func meters(_ value: Float) -> String {
        String(format: "%.3f", Double(value))
    }

    static func meters(optional value: Float?) -> String {
        guard let value else { return "-" }
        return meters(value)
    }

    static func describe(_ rejection: SurfaceRejection) -> String {
        switch rejection {
        case .classified(let surface):
            return "class=\(surface)"
        case .height(let height):
            return "h=" + meters(height)
        }
    }

    static func tracking(_ state: ARCamera.TrackingState) -> String {
        if case .limited(let reason) = state {
            return "limited(\(reason))"
        }
        if case .normal = state {
            return "normal"
        }
        return "notAvailable"
    }

    static func text(
        hasLiDAR: Bool,
        planeClassification: Bool,
        meshClassification: Bool,
        tracking: String,
        planes: [SurfacePlane],
        floorY: Float?,
        rememberedY: Float?,
        lastTap: String,
        lastSam: String
    ) -> String {
        let d = Strings.Diagnostics.self
        let lidar = hasLiDAR ? d.yes : d.no
        let planeClass = planeClassification ? d.yes : d.no
        let meshClass = meshClassification ? d.yes : d.no
        let floor = meters(optional: floorY)
        let counter = meters(optional: rememberedY)
        var lines: [String] = []
        lines.append("LiDAR: \(lidar) | \(d.planeClassification): \(planeClass) | \(d.meshClassification): \(meshClass)")
        lines.append("\(d.tracking): \(tracking)")
        lines.append("\(d.horizontalPlanes): \(planes.count) | \(d.floor) y: \(floor) | \(d.counter) y: \(counter)")
        let biggest = planes.sorted { $0.areaM2 > $1.areaM2 }.prefix(AppConfig.diagnosticsMaxPlanes)
        for plane in biggest {
            let surface = plane.surfaceClass.map { "\($0)" } ?? "n/a"
            let area = String(format: "%.2f", Double(plane.areaM2))
            lines.append("  y=\(meters(plane.y)) \(area) m² \(surface)")
        }
        lines.append(d.tap + ": " + lastTap)
        lines.append("SAM: " + lastSam)
        return lines.joined(separator: "\n")
    }
}

/// One-line summary of the last one-tap selection for the diagnostics overlay.
enum SamDiagnostics {
    static func summary(totalMs: Int, score: Float, outcome: SamOutcome, source: HitSource) -> String {
        let d = Strings.Diagnostics.self
        let scoreText = String(format: "%.2f", Double(score))
        var text = "\(totalMs) ms | \(d.score) \(scoreText) | \(source.rawValue)"
        if let corners = outcome.corners {
            text += " | \(d.corners) \(corners.count)"
        } else if let rejection = outcome.rejection {
            text += " | \(d.rejected) \(rejection)"
        }
        return text
    }
}
