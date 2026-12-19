import Foundation
import os
import RealityKit
import UIKit
import TezgahCore

/// Stone catalog from `Catalog/catalog.json` + `Catalog/Textures/`, with thumbnail and texture caches.
@MainActor
final class CatalogStore: ObservableObject {
    enum LoadError: Error {
        case missingFile
        case empty
        case textureNotFound(String)
    }

    @Published private(set) var items: [CatalogItem] = []
    @Published private(set) var thumbnails: [String: UIImage] = [:]

    private var textures: [String: TextureResource] = [:]
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    /// Loads catalog.json. Broken items (missing field, wrong type, duplicate id) and items whose
    /// texture file is missing are skipped and logged (Console, category "Catalog"); at least one
    /// valid item is required (QA-9).
    func load() throws {
        guard let url = bundle.url(
            forResource: AppConfig.catalogName,
            withExtension: "json",
            subdirectory: AppConfig.catalogFolder
        ) else {
            throw LoadError.missingFile
        }
        let report = try Catalog.decodeReport(from: Data(contentsOf: url))
        for skipped in report.skipped {
            let id = skipped.id ?? "?"
            CatalogStore.logger.error("catalog item #\(skipped.index) (\(id, privacy: .public)) skipped: \(skipped.reason, privacy: .public)")
        }
        let available = report.catalog.items.filter { item in
            let found = textureURL(for: item) != nil
            if !found {
                CatalogStore.logger.error("catalog item \(item.id, privacy: .public) skipped: texture missing \(item.texture, privacy: .public)")
            }
            return found
        }
        guard !available.isEmpty else { throw LoadError.empty }
        items = available
        thumbnails = makeThumbnails(for: available)
    }

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "tezgahar", category: "Catalog")

    func textureURL(for item: CatalogItem) -> URL? {
        let name = (item.texture as NSString).deletingPathExtension
        let ext = (item.texture as NSString).pathExtension
        return bundle.url(
            forResource: name,
            withExtension: ext.isEmpty ? nil : ext,
            subdirectory: AppConfig.texturesFolder
        )
    }

    /// Cached RealityKit texture for a stone (loaded on first use).
    func texture(for item: CatalogItem) throws -> TextureResource {
        if let cached = textures[item.id] { return cached }
        guard let url = textureURL(for: item) else { throw LoadError.textureNotFound(item.texture) }
        // TODO(mac): `TextureResource.load(contentsOf:)` is deprecated in iOS 18 (use the async
        // `TextureResource(contentsOf:)` there) but valid on iOS 17; check it decodes JPEG as sRGB color.
        let texture: TextureResource
        if AppConfig.textureExplicitMipmaps {
            // v5: color semantic + full mipmap chain (less shimmer / blur at a distance).
            // TODO(mac): `TextureResource.CreateOptions(semantic:)` + `mipmapsMode = .allocateAndGenerateAll` and
            // `TextureResource.load(contentsOf:withName:options:)` (iOS 15+) compile; Console "Catalog" shows
            // "mipmaps=N" > 1. If not, set AppConfig.textureExplicitMipmaps = false (v4 loading).
            var options = TextureResource.CreateOptions(semantic: .color)
            options.mipmapsMode = .allocateAndGenerateAll
            texture = try TextureResource.load(contentsOf: url, withName: nil, options: options)
        } else {
            texture = try TextureResource.load(contentsOf: url)
        }
        logSharpness(item: item, texture: texture)
        textures[item.id] = texture
        return texture
    }

    /// v5 measurement (Console "Catalog"): texture pixels, px per mm on the countertop, mip levels.
    private func logSharpness(item: CatalogItem, texture: TextureResource) {
        let width = texture.width
        let height = texture.height
        let ppm = TextureScale.pixelsPerMillimeter(texturePixels: min(width, height), textureSizeCm: item.textureSizeCm)
        let text = String(format: "%.2f", ppm)
        let finishText = item.finish?.rawValue ?? "-"
        // TODO(mac): `TextureResource.width / height / mipmapLevelCount` (iOS 15+) compile; remove the log line if not.
        CatalogStore.logger.info("texture \(item.id, privacy: .public) \(width)x\(height) px, \(item.textureSizeCm) cm -> \(text, privacy: .public) px/mm, mipmaps=\(texture.mipmapLevelCount), finish=\(finishText, privacy: .public)")
    }

    private func makeThumbnails(for items: [CatalogItem]) -> [String: UIImage] {
        var result: [String: UIImage] = [:]
        for item in items {
            guard let url = textureURL(for: item), let image = UIImage(contentsOfFile: url.path) else { continue }
            result[item.id] = image.preparingThumbnail(of: AppConfig.thumbnailSize) ?? image
        }
        return result
    }
}
