import Foundation
import Metal
import RealityKit
import UIKit
import TezgahCore

/// TezgahCore mesh data -> RealityKit mesh / material / entity.
@MainActor
enum CounterMeshFactory {
    /// One MeshDescriptor (positions, normals, UVs, triangles) -> MeshResource.
    /// TezgahCore guarantees (tests): one plane, every normal exactly +y, every top triangle
    /// counter-clockwise seen from above (RealityKit's front face), UVs in tile units along the
    /// stone's longest edge.
    static func makeMesh(from data: TezgahCore.MeshData) throws -> MeshResource {
        var descriptor = MeshDescriptor(name: "counter")
        descriptor.positions = MeshBuffers.Positions(data.positions)
        descriptor.normals = MeshBuffers.Normals(data.normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(data.uvs)
        descriptor.primitives = .triangles(data.indices)
        return try MeshResource.generate(from: [descriptor])
    }

    /// Stone: base color texture (mirrored tiling), roughness ~0.4, low clearcoat, metallic 0.
    /// Lighting / reflections come from RealityKit's image-based lighting (`environmentTexturing =
    /// .automatic`, ARKit light estimate); camera grain is RealityKit's default (not disabled).
    static func makeMaterial(texture: TextureResource?) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        if let texture {
            material.baseColor = PhysicallyBasedMaterial.BaseColor(
                tint: .white,
                texture: MaterialParameters.Texture(texture, sampler: mirroredSampler())
            )
        } else {
            material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: .lightGray)
        }
        material.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: AppConfig.stoneRoughness)
        material.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0)
        // TODO(mac): `PhysicallyBasedMaterial.Clearcoat(floatLiteral:)` / `ClearcoatRoughness(floatLiteral:)` /
        // `Specular(floatLiteral:)` (iOS 15+) compile like Roughness above; if not, use `.init(scale:)`.
        material.clearcoat = PhysicallyBasedMaterial.Clearcoat(floatLiteral: AppConfig.stoneClearcoat)
        material.clearcoatRoughness = PhysicallyBasedMaterial.ClearcoatRoughness(
            floatLiteral: AppConfig.stoneClearcoatRoughness
        )
        material.specular = PhysicallyBasedMaterial.Specular(floatLiteral: AppConfig.stoneSpecular)
        // The winding is consistent now (TezgahCore tests), so back faces are culled; the flag keeps the
        // old two-sided fallback one switch away.
        material.faceCulling = AppConfig.stoneCullsBackFaces ? .back : .none
        return material
    }

    /// Mirrored repeat: neighbouring tiles are mirror images, so a texture whose opposite edges do
    /// not match (most catalog photos) shows no hard seam line.
    // TODO(mac): on device (stone bigger than 60 cm, e.g. Calisco Urban Grey): no straight light/dark seam
    // line and no diagonal "step" across the stone; tile seams, if visible at all, run parallel to its edges.
    static func mirroredSampler() -> MaterialParameters.Texture.Sampler {
        let descriptor = MTLSamplerDescriptor()
        descriptor.sAddressMode = .mirrorRepeat
        descriptor.tAddressMode = .mirrorRepeat
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.mipFilter = .linear
        descriptor.maxAnisotropy = 8
        return MaterialParameters.Texture.Sampler(descriptor)
    }

    /// Countertop entity (top face [+ optional front band], one material). Positions are anchor-local.
    static func makeEntity(geometry: CounterGeometry, texture: TextureResource?) throws -> ModelEntity {
        let mesh = try makeMesh(from: geometry.combined)
        let entity = ModelEntity(mesh: mesh, materials: [makeMaterial(texture: texture)])
        entity.name = "counter"
        return entity
    }
}
