import XCTest
import TezgahCore

final class ModelDecodingTests: XCTestCase {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    // MARK: BrandConfig

    func testBrandConfigDecoding() throws {
        let json = """
        {
          "company_name": "Örnek Firma",
          "logo": "logo.png",
          "primary_color": "#9C6B43",
          "whatsapp_number": "+90 555 123 45 67",
          "currency": "TRY",
          "default_price_per_m2": 8350
        }
        """
        let config = try BrandConfig.decode(from: data(json))
        XCTAssertEqual(config.companyName, "Örnek Firma")
        XCTAssertEqual(config.logo, "logo.png")
        XCTAssertEqual(config.primaryColor, "#9C6B43")
        XCTAssertEqual(config.currency, "TRY")
        XCTAssertEqual(config.defaultPricePerM2, 8350)
        XCTAssertEqual(config.normalizedWhatsAppNumber, "905551234567")
        XCTAssertFalse(config.hasPlaceholderWhatsAppNumber)
        XCTAssertEqual(config.validationIssues, [])
    }

    func testBrandConfigPlaceholderNumber() throws {
        let json = """
        {"company_name": "X", "logo": "logo.png", "primary_color": "#000000",
         "whatsapp_number": "900000000000", "currency": "TRY", "default_price_per_m2": 8350}
        """
        let config = try BrandConfig.decode(from: data(json))
        XCTAssertTrue(config.hasPlaceholderWhatsAppNumber)
        XCTAssertEqual(config.validationIssues, ["whatsapp_number"])
    }

    func testBrandConfigMissingFieldThrows() {
        let json = """
        {"company_name": "X", "logo": "logo.png"}
        """
        XCTAssertThrowsError(try BrandConfig.decode(from: data(json)))
    }

    // MARK: Catalog

    func testCatalogDecodingWithDefaults() throws {
        let json = """
        {
          "items": [
            {
              "id": "calisco-6666", "brand": "Calisco", "name": "Viora", "code": "6666",
              "material": "kuvars", "texture": "calisco-6666.jpg",
              "texture_size_cm": 80, "price_per_m2": 9100
            },
            {
              "id": "silestone-white-zeus", "brand": "Silestone", "name": "White Zeus",
              "material": "kuvars", "texture": "silestone-white-zeus.jpg"
            },
            {
              "id": "x", "brand": "B", "name": "N", "code": "  ", "texture": "x.jpg", "texture_size_cm": 0
            }
          ]
        }
        """
        let catalog = try Catalog.decode(from: data(json))
        XCTAssertEqual(catalog.items.count, 3)

        let full = catalog.items[0]
        XCTAssertEqual(full.id, "calisco-6666")
        XCTAssertEqual(full.code, "6666")
        XCTAssertEqual(full.textureSizeCm, 80)
        XCTAssertEqual(full.textureSizeMeters, 0.8, accuracy: 1e-6)
        XCTAssertEqual(full.pricePerM2, 9100)
        XCTAssertEqual(full.displayName, "Calisco Viora")
        XCTAssertEqual(full.displayNameWithCode, "Calisco Viora (6666)")

        let minimal = catalog.items[1]
        XCTAssertNil(minimal.code)
        XCTAssertNil(minimal.pricePerM2)
        XCTAssertEqual(minimal.textureSizeCm, 60)
        XCTAssertEqual(minimal.displayNameWithCode, "Silestone White Zeus")

        let odd = catalog.items[2]
        XCTAssertNil(odd.code, "blank code becomes nil")
        XCTAssertEqual(odd.material, "")
        XCTAssertEqual(odd.textureSizeCm, 60, "non-positive size falls back to 60 cm")
    }

    func testCatalogItemMissingTextureIsSkipped() throws {
        // QA-9: a broken item no longer throws for the whole catalog; it is skipped and reported.
        let json = """
        {"items": [{"id": "a", "brand": "B", "name": "N"}]}
        """
        XCTAssertEqual(try Catalog.decode(from: data(json)).items, [])
        let report = try Catalog.decodeReport(from: data(json))
        XCTAssertEqual(report.skipped, [SkippedCatalogItem(index: 0, id: "a", reason: "missing texture")])
    }

    func testCatalogLenientValueTypes() throws {
        let json = """
        {"items": [
          {"id": "a", "brand": "B", "name": "N", "code": 1234, "texture": "a.jpg",
           "price_per_m2": "9100", "texture_size_cm": "80"},
          {"id": "b", "brand": "B", "name": "N", "code": null, "texture": "b.jpg",
           "price_per_m2": " 9100,5 ", "texture_size_cm": null},
          {"id": "c", "brand": "B", "name": "N", "code": "C-1", "texture": "c.jpg", "price_per_m2": ""}
        ]}
        """
        let items = try Catalog.decode(from: data(json)).items
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[0].code, "1234")
        XCTAssertEqual(items[0].pricePerM2, 9100)
        XCTAssertEqual(items[0].textureSizeCm, 80)
        XCTAssertNil(items[1].code)
        XCTAssertEqual(items[1].pricePerM2 ?? 0, 9100.5, accuracy: 1e-9)
        XCTAssertEqual(items[1].textureSizeCm, 60)
        XCTAssertEqual(items[2].code, "C-1")
        XCTAssertNil(items[2].pricePerM2, "empty price = brand default")
    }

    func testCatalogSkipsBrokenItemsAndKeepsTheRest() throws {
        let json = """
        {"items": [
          {"id": "a", "brand": "B", "name": "N", "texture": "a.jpg"},
          {"id": "b", "brand": "B", "texture": "b.jpg"},
          {"id": "c", "brand": "B", "name": "N", "texture": "c.jpg", "price_per_m2": {"value": 1}},
          {"id": "a", "brand": "B2", "name": "N2", "texture": "a2.jpg"},
          "oops",
          {"id": "d", "brand": "B", "name": "N", "texture": "d.jpg", "price_per_m2": "abc"},
          {"id": "e", "brand": "B", "name": "N", "texture": "e.jpg", "price_per_m2": 7000}
        ]}
        """
        let report = try Catalog.decodeReport(from: data(json))
        XCTAssertEqual(report.catalog.items.map(\.id), ["a", "e"])
        XCTAssertEqual(report.catalog.items[0].brand, "B", "first of duplicate ids wins")
        XCTAssertEqual(report.skipped.map(\.index), [1, 2, 3, 4, 5])
        XCTAssertEqual(report.skipped[0], SkippedCatalogItem(index: 1, id: "b", reason: "missing name"))
        XCTAssertEqual(report.skipped[1], SkippedCatalogItem(index: 2, id: "c", reason: "invalid price_per_m2"))
        XCTAssertEqual(report.skipped[2], SkippedCatalogItem(index: 3, id: "a", reason: "duplicate id"))
        XCTAssertNil(report.skipped[3].id)
        XCTAssertEqual(report.skipped[4], SkippedCatalogItem(index: 5, id: "d", reason: "invalid price_per_m2"))
    }

    func testCatalogRootMustBeValid() {
        XCTAssertThrowsError(try Catalog.decode(from: data("[]")))
        XCTAssertThrowsError(try Catalog.decode(from: data("{\"products\": []}")))
        XCTAssertThrowsError(try Catalog.decode(from: data("{\"items\": 5}")))
        XCTAssertEqual(try Catalog.decode(from: data("{\"items\": []}")).items, [])
    }

    func testCatalogItemRoundTrip() throws {
        let item = CatalogItem(id: "a", brand: "B", name: "N", code: "1", material: "kuvars", texture: "a.jpg", textureSizeCm: 70, pricePerM2: 1000)
        let encoded = try JSONEncoder().encode(Catalog(items: [item]))
        let text = String(decoding: encoded, as: UTF8.self)
        XCTAssertTrue(text.contains("\"texture_size_cm\""))
        XCTAssertTrue(text.contains("\"price_per_m2\""))
        XCTAssertEqual(try Catalog.decode(from: encoded).items, [item])
    }

    // MARK: Colors

    func testHexColor() throws {
        let c = try XCTUnwrap(HexColor.parse("#9C6B43"))
        XCTAssertEqual(c.red, 156.0 / 255, accuracy: 1e-9)
        XCTAssertEqual(c.green, 107.0 / 255, accuracy: 1e-9)
        XCTAssertEqual(c.blue, 67.0 / 255, accuracy: 1e-9)
        XCTAssertEqual(c.alpha, 1)
        XCTAssertEqual(HexColor.parse("  9c6b4380 ")?.alpha ?? -1, 128.0 / 255, accuracy: 1e-9)
        XCTAssertNil(HexColor.parse("#12345"))
        XCTAssertNil(HexColor.parse("#GG0000"))
        XCTAssertNil(HexColor.parse("+12345"))
        XCTAssertNil(HexColor.parse(""))
    }

    // MARK: Bundled demo data (skipped when the repo files are not reachable, e.g. on device)

    func testBundledDemoResourcesDecode() throws {
        // .../Packages/TezgahCore/Tests/TezgahCoreTests/ThisFile.swift -> repo root (5 levels up).
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let brandURL = root.appendingPathComponent("Resources/Brand/BrandConfig.json")
        let catalogURL = root.appendingPathComponent("Resources/Catalog/catalog.json")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: catalogURL.path), "repo resources not reachable")

        let brand = try BrandConfig.decode(from: Data(contentsOf: brandURL))
        XCTAssertNotNil(HexColor.parse(brand.primaryColor))
        XCTAssertGreaterThan(brand.defaultPricePerM2, 0)

        let catalog = try Catalog.decode(from: Data(contentsOf: catalogURL))
        XCTAssertFalse(catalog.items.isEmpty)
        XCTAssertEqual(Set(catalog.items.map(\.id)).count, catalog.items.count, "ids must be unique")
        for item in catalog.items {
            let texture = root.appendingPathComponent("Resources/Catalog/Textures").appendingPathComponent(item.texture)
            XCTAssertTrue(FileManager.default.fileExists(atPath: texture.path), "missing texture \(item.texture)")
        }
    }
}
