import Foundation
import Metal
import RealityKit
import UIKit
import TezgahCore

/// TezgahCore mesh data -> RealityKit mesh / material / entity.
@MainActor
enum CounterMeshFactory {
    /// One MeshDescriptor (positions, normals, UVs, triangles) -> MeshResource.
    static func makeMesh(from data: TezgahCore.MeshData) throws -> MeshResource {
        var descriptor = MeshDescriptor(name: "counter")
        descriptor.positions = MeshBuffers.Positions(data.positions)
        descriptor.normals = MeshBuffers.Normals(data.normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(data.uvs)
        descriptor.primitives = .triangles(data.indices)
        // TODO(mac): verify the stone is visible from above. If the top face is culled
        // (RealityKit front-face convention differs from CCW / right-hand rule), flip the
        // triangle order in TezgahCore `MeshData.appendTriangle` (tests define the convention).
        return try MeshResource.generate(from: [descriptor])
    }

    /// Polished stone: base color texture (repeat sampler), roughness ~0.25, metallic 0.
    static func makeMaterial(texture: TextureResource?) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        if let texture {
            // TODO(mac): confirm `MaterialParameters.Texture(_:sampler:)` + `Sampler(MTLSamplerDescriptor)`
            // compile as written and that UVs > 1 tile (repeat) instead of clamping.
            material.baseColor = PhysicallyBasedMaterial.BaseColor(
                tint: .white,
                texture: MaterialParameters.Texture(texture, sampler: repeatSampler())
            )
        } else {
            material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: .lightGray)
        }
        // TODO(mac): if `Roughness(floatLiteral:)` / `Metallic(floatLiteral:)` do not accept a Float
        // variable, use `.init(scale: AppConfig.stoneRoughness)` instead.
        material.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: AppConfig.stoneRoughness)
        material.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0)
        // Safety net for the winding TODO above: draw both sides so the slab is never invisible
        // (normals are explicit, so lighting stays correct on the visible side).
        material.faceCulling = .none
        return material
    }

    static func repeatSampler() -> MaterialParameters.Texture.Sampler {
        let descriptor = MTLSamplerDescriptor()
        descriptor.sAddressMode = .repeat
        descriptor.tAddressMode = .repeat
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.mipFilter = .linear
        descriptor.maxAnisotropy = 8
        return MaterialParameters.Texture.Sampler(descriptor)
    }

    /// Countertop entity (top face + front band, one material). Positions are anchor-local.
    static func makeEntity(geometry: CounterGeometry, texture: TextureResource?) throws -> ModelEntity {
        let mesh = try makeMesh(from: geometry.combined)
        let entity = ModelEntity(mesh: mesh, materials: [makeMaterial(texture: texture)])
        entity.name = "counter"
        return entity
    }
}
