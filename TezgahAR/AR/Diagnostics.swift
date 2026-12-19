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
    /// v5: current outline / holes / union (set by the view model).
    var lastGeometry = "-"

    // v5 diagnostic views (only while diagnostics are on; never change the normal behaviour).
    /// Raw SAM mask of the last selection (all components, frozen frame) + holes.
    @Published var showsRawMask = false
    /// Simplified contour of the last selection (frozen frame) + corner count.
    @Published var showsContour = false
    /// Current outline / holes projected into the live camera view every frame.
    @Published var showsPolygon = false
    /// Occlusion switched off (A/B test of hypothesis (d)); restored when diagnostics close.
    @Published var suppressesOcclusion = false

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if !enabled {
            text = ""
            showsRawMask = false
            showsContour = false
            showsPolygon = false
            suppressesOcclusion = false
        }
    }

    func update(_ newText: String) {
        if newText != text { text = newText }
    }
}

/// Which build runs on the device (QA-P1): git commit written into the built Info.plist by the
/// "Git commit -> Info.plist" build phase (project.yml), "?" when unknown. A trailing "+" means the
/// working tree had uncommitted changes when it was built.
enum BuildInfo {
    static let commitKey = "TezgahGitCommit"

    static var commit: String {
        let value = Bundle.main.object(forInfoDictionaryKey: commitKey) as? String
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "?" : trimmed
    }

    /// "1.0.0 (1)"
    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }

    /// First line of the diagnostics overlay: "sürüm a1b2c3d | 1.0.0 (1)".
    static var summary: String { "\(Strings.Diagnostics.build) \(commit) | \(version)" }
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
        case .cameraDrop(let drop):
            return "\(Strings.Diagnostics.belowCamera)=" + meters(drop)
        }
    }

    /// "-1.302 (floor)" / "- (yok: en derin 0.620 m < 1.10)" ... (why the floor is unknown, QA-3).
    static func describe(_ floor: FloorEvidence) -> String {
        let d = Strings.Diagnostics.self
        switch floor {
        case .classifiedFloor(let y):
            return meters(y) + " (\(d.floorClassified))"
        case .bigLowPlane(let y):
            return meters(y) + " (\(d.floorBigLowPlane))"
        case .missing(let reason):
            switch reason {
            case .noCandidates:
                return "- (\(d.floorNoCandidates))"
            case .notFarBelowCamera(let deepestDrop):
                let limit = String(format: "%.2f", Double(AppConfig.floorMinCameraDrop))
                return "- (\(d.floorNotFarBelow) \(meters(deepestDrop)) m < \(limit))"
            case .tooSmall(let biggestArea):
                let area = String(format: "%.2f", Double(biggestArea))
                let limit = String(format: "%.2f", Double(AppConfig.floorMinArea))
                return "- (\(d.floorTooSmall) \(area) m² < \(limit))"
            }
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
        build: String,
        hasLiDAR: Bool,
        planeClassification: Bool,
        meshClassification: Bool,
        tracking: String,
        cameraY: Float?,
        planes: [SurfacePlane],
        hiddenPlanes: Int,
        floor: FloorEvidence,
        rememberedY: Float?,
        lastTap: String,
        lastSam: String,
        geometry: String = "-"
    ) -> String {
        let d = Strings.Diagnostics.self
        let lidar = hasLiDAR ? d.yes : d.no
        let planeClass = planeClassification ? d.yes : d.no
        let meshClass = meshClassification ? d.yes : d.no
        let camera = meters(optional: cameraY)
        let counter = meters(optional: rememberedY)
        var lines: [String] = []
        // First line: which build is on the device (screen recordings, QA-P1).
        lines.append(build)
        lines.append("LiDAR: \(lidar) | \(d.planeClassification): \(planeClass) | \(d.meshClassification): \(meshClass)")
        lines.append("\(d.tracking): \(tracking) | \(d.camera) y: \(camera)")
        lines.append("\(d.horizontalPlanes): \(planes.count) (+\(hiddenPlanes) \(d.abovePlanes)) | \(d.counter) y: \(counter)")
        lines.append("\(d.floor) y: " + describe(floor))
        let biggest = planes.sorted { $0.areaM2 > $1.areaM2 }.prefix(AppConfig.diagnosticsMaxPlanes)
        for plane in biggest {
            let surface = plane.surfaceClass.map { "\($0)" } ?? "n/a"
            let area = String(format: "%.2f", Double(plane.areaM2))
            let drop = cameraY.map { " ↓" + meters($0 - plane.y) } ?? ""
            lines.append("  y=\(meters(plane.y))\(drop) \(area) m² \(surface)")
        }
        lines.append(d.tap + ": " + lastTap)
        lines.append("SAM: " + lastSam)
        lines.append(d.geometry + ": " + geometry)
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
        // v5: mask cells, components, holes kept / dropped, contour coverage, plane area.
        let coverage = String(format: "%.2f", Double(outcome.outlineCoverage))
        let area = String(format: "%.2f", Double(outcome.areaM2))
        text += "\n  \(d.maskCells) \(outcome.maskCells) | \(d.components) \(outcome.componentCount)"
            + " | \(d.holes) \(outcome.holes.count) (-\(outcome.droppedHoles))"
            + " | \(d.contour) \(outcome.outline.count) \(d.points), \(d.coverage) \(coverage) | \(area) m²"
        return text
    }
}
