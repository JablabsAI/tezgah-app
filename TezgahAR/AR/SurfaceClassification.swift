import ARKit
import Metal
import simd
import TezgahCore

// ARKit plane / mesh classification -> TezgahCore `SurfaceClass` (v2-b).

extension SurfaceClass {
    /// nil when the device cannot classify (`.none(.notAvailable)`); "not decided yet" -> `.unknown`.
    // TODO(mac): confirm the iOS 17 SDK shape of `ARPlaneAnchor.Classification`:
    // `.none(ARPlaneAnchor.Classification.Status)` with Status `.notAvailable / .undetermined / .unknown`,
    // plus `.wall, .floor, .ceiling, .table, .seat, .window, .door`. If the compiler warns that
    // `@unknown default` is never executed (frozen enum), delete those lines.
    init?(plane classification: ARPlaneAnchor.Classification) {
        switch classification {
        case .none(let status):
            switch status {
            case .notAvailable:
                return nil
            case .undetermined, .unknown:
                self = .unknown
            @unknown default:
                self = .unknown
            }
        case .wall:
            self = .wall
        case .floor:
            self = .floor
        case .ceiling:
            self = .ceiling
        case .table:
            self = .table
        case .seat:
            self = .seat
        case .window:
            self = .window
        case .door:
            self = .door
        @unknown default:
            self = .unknown
        }
    }

    init(mesh classification: ARMeshClassification) {
        switch classification {
        case .none:
            self = .unknown
        case .wall:
            self = .wall
        case .floor:
            self = .floor
        case .ceiling:
            self = .ceiling
        case .table:
            self = .table
        case .seat:
            self = .seat
        case .window:
            self = .window
        case .door:
            self = .door
        @unknown default:
            self = .unknown
        }
    }
}

enum SurfaceClassifier {
    /// Plane class, or nil when the device cannot classify planes.
    static func surfaceClass(of plane: ARPlaneAnchor) -> SurfaceClass? {
        guard ARPlaneAnchor.isClassificationSupported else { return nil }
        return SurfaceClass(plane: plane.classification)
    }

    /// Horizontal planes of the frame as TezgahCore planes (world height, area, class).
    static func horizontalPlanes(in frame: ARFrame) -> [SurfacePlane] {
        frame.anchors.compactMap { anchor -> SurfacePlane? in
            guard let plane = anchor as? ARPlaneAnchor, plane.alignment == .horizontal else { return nil }
            // Boundary is in anchor space; area does not depend on the anchor's yaw.
            let boundary = plane.geometry.boundaryVertices.map { Point2($0.x, $0.z) }
            return SurfacePlane(
                y: plane.transform.columns.3.y,
                areaM2: Float(PolygonBuilder.area(boundary)),
                surfaceClass: surfaceClass(of: plane)
            )
        }
    }

    /// True if any horizontal plane is classified as table.
    static func hasTablePlane(in frame: ARFrame) -> Bool {
        guard ARPlaneAnchor.isClassificationSupported else { return false }
        return frame.anchors.contains { anchor in
            guard let plane = anchor as? ARPlaneAnchor, plane.alignment == .horizontal else { return false }
            if case .table = plane.classification { return true }
            return false
        }
    }

    /// LiDAR (`sceneReconstruction = .meshWithClassification`): majority class of the mesh faces whose
    /// centroid lies within `radius` of `world`; nil without classified mesh data or a clear majority.
    /// Brute force over all mesh anchors: runs once per tap (a few ms for a room-sized mesh).
    // TODO(mac): check on a LiDAR device that the vote returns .table on the countertop and .floor on the
    // floor (log the result while testing); if it is slow with a big mesh, skip anchors far from the tap.
    static func meshClass(near world: SIMD3<Float>, in frame: ARFrame, radius: Float, minShare: Float) -> SurfaceClass? {
        let radiusSquared = radius * radius
        var votes: [SurfaceClass] = []
        for anchor in frame.anchors {
            guard let meshAnchor = anchor as? ARMeshAnchor else { continue }
            let geometry = meshAnchor.geometry
            guard let classification = geometry.classification else { continue }
            let faces = geometry.faces
            let vertices = geometry.vertices
            guard faces.indexCountPerPrimitive == 3,
                  faces.bytesPerIndex == MemoryLayout<UInt32>.size,
                  vertices.format == .float3,
                  classification.format == .uchar
            else { continue }

            let inverse = meshAnchor.transform.inverse
            let local4 = inverse * SIMD4<Float>(world.x, world.y, world.z, 1)
            let local = SIMD3<Float>(local4.x, local4.y, local4.z)

            let indexPointer = UnsafeRawPointer(faces.buffer.contents())
            let vertexPointer = UnsafeRawPointer(vertices.buffer.contents())
            let classPointer = UnsafeRawPointer(classification.buffer.contents())

            for face in 0..<faces.count {
                var centroid = SIMD3<Float>(0, 0, 0)
                for corner in 0..<3 {
                    let index = indexPointer.load(
                        fromByteOffset: (face * 3 + corner) * MemoryLayout<UInt32>.size,
                        as: UInt32.self
                    )
                    // float3 is packed (12 bytes): read three Floats instead of SIMD3<Float> (16 bytes).
                    let base = vertices.offset + vertices.stride * Int(index)
                    centroid += SIMD3<Float>(
                        vertexPointer.load(fromByteOffset: base, as: Float.self),
                        vertexPointer.load(fromByteOffset: base + 4, as: Float.self),
                        vertexPointer.load(fromByteOffset: base + 8, as: Float.self)
                    )
                }
                centroid /= 3
                guard simd_length_squared(centroid - local) <= radiusSquared else { continue }
                let raw = classPointer.load(
                    fromByteOffset: classification.offset + classification.stride * face,
                    as: UInt8.self
                )
                if let meshClassification = ARMeshClassification(rawValue: Int(raw)) {
                    votes.append(SurfaceClass(mesh: meshClassification))
                }
            }
        }
        return SurfaceFilter.dominantClass(votes, minShare: minShare)
    }
}
