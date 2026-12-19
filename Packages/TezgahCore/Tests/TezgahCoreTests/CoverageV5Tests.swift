import XCTest
import TezgahCore

/// v5: holes, separate regions, union of several selections, corner editing, UV scale, finish.
/// Expected values: by hand + `D:\tezgah-app\qa-scratch\v5_expected.py` / `v5_holes.py` (python -I).
final class CoverageV5Tests: XCTestCase {
    // MARK: Helpers

    private func area2D(_ points: [Point2], _ indices: [UInt32]) -> Double {
        PolygonBuilder.triangulatedArea(points, indices)
    }

    private func topArea(_ geometry: CounterGeometry) -> Double {
        let points = geometry.top.positions.map { Point2($0.x, $0.z) }
        // Top triangles are CCW seen from +y = clockwise in (x, z): signed area is negative.
        return abs(PolygonBuilder.triangulatedArea(points, geometry.top.indices))
    }

    private func allCounterClockwise(_ points: [Point2], _ indices: [UInt32]) -> Bool {
        var t = 0
        while t + 2 < indices.count {
            let a = points[Int(indices[t])]
            let b = points[Int(indices[t + 1])]
            let c = points[Int(indices[t + 2])]
            let cross = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            if cross <= 0 { return false }
            t += 3
        }
        return true
    }

    // MARK: Triangulation with holes

    func testSquareWithSquareHole() {
        let outer = [Point2(0, 0), Point2(4, 0), Point2(4, 4), Point2(0, 4)]
        let hole = [Point2(1, 1), Point2(3, 1), Point2(3, 3), Point2(1, 3)]
        let result = PolygonBuilder.triangulate(outline: outer, holes: [hole])
        // n + 2h - 2 = 8 + 2 - 2 triangles; area 16 - 4.
        XCTAssertEqual(result.indices.count / 3, 8)
        XCTAssertEqual(area2D(result.points, result.indices), 12, accuracy: 1e-9)
        XCTAssertTrue(allCounterClockwise(result.points, result.indices))
    }

    func testCounterWithSinkAndCooktop() {
        let outer = [Point2(0, 0), Point2(3, 0), Point2(3, 0.6), Point2(0, 0.6)]
        let sink = [Point2(0.4, 0.1), Point2(0.9, 0.1), Point2(0.9, 0.5), Point2(0.4, 0.5)]
        let cooktop = [Point2(2.0, 0.1), Point2(2.6, 0.1), Point2(2.6, 0.5), Point2(2.0, 0.5)]
        let result = PolygonBuilder.triangulate(outline: outer, holes: [sink, cooktop])
        XCTAssertEqual(result.indices.count / 3, 14)
        // 1.8 - 0.2 - 0.24
        XCTAssertEqual(area2D(result.points, result.indices), 1.36, accuracy: 1e-5)
        XCTAssertTrue(allCounterClockwise(result.points, result.indices))
    }

    func testLShapeWithHoleAndClockwiseInput() {
        let outer = [Point2(0, 0), Point2(3, 0), Point2(3, 0.6), Point2(0.6, 0.6), Point2(0.6, 2), Point2(0, 2)]
        let hole = [Point2(0.1, 1.0), Point2(0.5, 1.0), Point2(0.5, 1.5), Point2(0.1, 1.5)]
        let result = PolygonBuilder.triangulate(outline: Array(outer.reversed()), holes: [hole])
        XCTAssertEqual(result.indices.count / 3, 10)
        XCTAssertEqual(area2D(result.points, result.indices), 2.44, accuracy: 1e-5)
    }

    func testBuildCounterCutsHolesAndDropsInvalidOnes() throws {
        let outer = [Point2(0, 0), Point2(3, 0), Point2(3, 0.6), Point2(0, 0.6)]
        let sink = [Point2(0.4, 0.1), Point2(0.9, 0.1), Point2(0.9, 0.5), Point2(0.4, 0.5)]
        let outside = [Point2(4, 0), Point2(5, 0), Point2(5, 1)]
        let crumb = [Point2(2, 0.3), Point2(2.01, 0.3), Point2(2.01, 0.31)] // 0.00005 m² < 0.002
        let crossing = [Point2(2.8, 0.2), Point2(3.2, 0.2), Point2(3.2, 0.4), Point2(2.8, 0.4)]
        let geometry = try PolygonBuilder.buildCounter(points: outer, holes: [sink, outside, crumb, crossing], viewer: nil)
        XCTAssertEqual(geometry.holes.count, 1)
        XCTAssertEqual(topArea(geometry), 1.8 - 0.2, accuracy: 1e-5)
        // Every normal still +y, every vertex on one plane.
        XCTAssertTrue(geometry.top.normals.allSatisfy { $0 == Point3(0, 1, 0) })
        XCTAssertEqual(Set(geometry.top.positions.map { $0.y }).count, 1)
        // The measurement (price) uses the outline: a sink cut-out is part of the slab.
        XCTAssertEqual(CounterMeasurement(polygon: geometry.outline).area, 1.8, accuracy: 1e-5)
    }

    func testBuildCounterWithoutHolesIsUnchanged() throws {
        let outer = [Point2(0, 0), Point2(2, 0), Point2(2, 0.6), Point2(0, 0.6)]
        let a = try PolygonBuilder.buildCounter(points: outer, viewer: nil)
        let b = try PolygonBuilder.buildCounter(points: outer, holes: [], viewer: nil)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.top.vertexCount, 4)
        XCTAssertEqual(a.top.triangleCount, 2)
    }

    // MARK: Mask holes / separate regions

    private func mask(_ n: Int, rects: [(Int, Int, Int, Int)], cuts: [(Int, Int, Int, Int)] = []) -> [Float] {
        var logits = [Float](repeating: -5, count: n * n)
        for (x0, y0, x1, y1) in rects {
            for y in y0..<y1 { for x in x0..<x1 { logits[y * n + x] = 4 } }
        }
        for (x0, y0, x1, y1) in cuts {
            for y in y0..<y1 { for x in x0..<x1 { logits[y * n + x] = -4 } }
        }
        return logits
    }

    func testExtractKeepsBigHoleDropsSmallHoleCountsComponents() throws {
        let n = 128
        // Region 60 x 40 at (10, 10); 10 x 10 hole (100 cells) and a 2 x 2 speck (4 cells); a separate blob.
        let logits = mask(n, rects: [(10, 10, 70, 50), (90, 90, 100, 100)], cuts: [(30, 20, 40, 30), (55, 40, 57, 42)])
        let ex = try XCTUnwrap(MaskOps.extract(
            logits: logits, width: n, height: n, tap: Point2(15, 15), thresholdLogit: 0, searchRadius: 3,
            tolerance: 1, minVertices: 4, maxVertices: 12, holeMinCells: 20
        ))
        XCTAssertEqual(ex.componentCount, 2)
        XCTAssertEqual(ex.maskCells, 2400 - 104 + 100)
        XCTAssertEqual(ex.componentCells, 2400 - 104)
        XCTAssertEqual(ex.cellCount, 2400) // filled region (v3/v4 outline unchanged)
        XCTAssertEqual(ex.holes.count, 1)
        XCTAssertEqual(ex.droppedHoles, 1)
        // Hole traced through its cell centers 30.5...39.5: 9 x 9.
        XCTAssertEqual(PolygonBuilder.area(try XCTUnwrap(ex.holes.first)), 81, accuracy: 1e-3)
    }

    func testExtractWithoutHoleKeepingIsTheOldBehaviour() throws {
        let n = 128
        let logits = mask(n, rects: [(10, 10, 70, 50)], cuts: [(30, 20, 40, 30)])
        let ex = try XCTUnwrap(MaskOps.extract(
            logits: logits, width: n, height: n, tap: Point2(15, 15), thresholdLogit: 0, searchRadius: 3,
            tolerance: 1, minVertices: 4, maxVertices: 12
        ))
        XCTAssertTrue(ex.holes.isEmpty)
        XCTAssertTrue(ex.region[35, 25]) // filled
    }

    func testSimplificationDoesNotCropTheRegion() throws {
        // Rectangle 20 x 10: outline through cell centers 19 x 9 = 171 of 200 cells.
        let small = try XCTUnwrap(MaskOps.extract(
            logits: mask(64, rects: [(10, 10, 30, 20)]), width: 64, height: 64, tap: Point2(15, 15),
            thresholdLogit: 0, searchRadius: 3, tolerance: 2.5, minVertices: 4, maxVertices: 12
        ))
        XCTAssertEqual(small.outlineCoverage, 0.855, accuracy: 1e-4)
        // Countertop-sized L (21000 cells): 6 corners, outline 20591 cells = 0.9805.
        let n = 256
        let l = try XCTUnwrap(MaskOps.extract(
            logits: mask(n, rects: [(10, 10, 210, 70), (10, 70, 70, 220)]), width: n, height: n, tap: Point2(100, 40),
            thresholdLogit: 0, searchRadius: 3, tolerance: 2.5, minVertices: 4, maxVertices: 12
        ))
        XCTAssertEqual(l.outline.count, 6)
        XCTAssertEqual(l.outlineCoverage, 20591.0 / 21000.0, accuracy: 1e-3)
        XCTAssertGreaterThan(l.outlineCoverage, 0.95)
    }

    // MARK: Union of selections

    func testUnionOfOverlappingSelections() throws {
        let a = [Point2(0, 0), Point2(1, 0), Point2(1, 0.6), Point2(0, 0.6)]
        let b = [Point2(0.8, 0), Point2(2, 0), Point2(2, 0.6), Point2(0.8, 0.6)]
        let u = try XCTUnwrap(RegionUnion.union([a, b], cellSize: 0.01, tolerance: 0.008))
        XCTAssertEqual(u.componentCount, 1)
        XCTAssertEqual(u.outline.count, 4)
        // Cell centers 0.005 ... 1.995 x 0.005 ... 0.595.
        XCTAssertEqual(PolygonBuilder.area(u.outline), 1.1741, accuracy: 2e-3)
        XCTAssertTrue(u.holes.isEmpty)
    }

    func testUnionKeepsTheBiggestPieceAndReportsTheOthers() throws {
        let a = [Point2(0, 0), Point2(1, 0), Point2(1, 0.6), Point2(0, 0.6)]
        let c = [Point2(1.5, 0), Point2(1.8, 0), Point2(1.8, 0.6), Point2(1.5, 0.6)]
        let u = try XCTUnwrap(RegionUnion.union([a, c], cellSize: 0.01))
        XCTAssertEqual(u.componentCount, 2)
        XCTAssertEqual(PolygonBuilder.area(u.outline), 0.5841, accuracy: 2e-3)
    }

    func testUnionSubtractsHoles() throws {
        let a = [Point2(0, 0), Point2(1, 0), Point2(1, 0.6), Point2(0, 0.6)]
        let sink = [Point2(0.3, 0.2), Point2(0.5, 0.2), Point2(0.5, 0.4), Point2(0.3, 0.4)]
        let u = try XCTUnwrap(RegionUnion.union([a], holes: [sink], cellSize: 0.01))
        XCTAssertEqual(u.holes.count, 1)
        XCTAssertEqual(PolygonBuilder.area(try XCTUnwrap(u.holes.first)), 0.0361, accuracy: 2e-3)
        // Usable as a countertop with that hole.
        let geometry = try PolygonBuilder.buildCounter(points: u.outline, holes: u.holes, viewer: nil)
        XCTAssertEqual(geometry.holes.count, 1)
    }

    func testUnionOfNothing() {
        XCTAssertNil(RegionUnion.union([]))
        XCTAssertNil(RegionUnion.union([[Point2(0, 0), Point2(1, 0)]]))
    }

    // MARK: Corner editing

    func testMoveCorner() throws {
        let square = [Point2(0, 0), Point2(1, 0), Point2(1, 1), Point2(0, 1)]
        let moved = try XCTUnwrap(PolygonEditing.moveCorner(square, index: 2, to: Point2(1.5, 1.2)))
        XCTAssertEqual(moved[2], Point2(1.5, 1.2))
        XCTAssertEqual(PolygonBuilder.area(moved), 1.35, accuracy: 1e-6) // shoelace by hand
        // Corner 3 dragged past the edge (1,0)-(1,1): edge (2,0.5)-(0,0) crosses it at (1, 0.25).
        XCTAssertNil(PolygonEditing.moveCorner(square, index: 3, to: Point2(2, 0.5)))
        XCTAssertNil(PolygonEditing.moveCorner(square, index: 7, to: Point2(0, 0)))
    }

    func testNearestCorner() {
        let corners: [Point2?] = [Point2(0, 0), nil, Point2(100, 0), Point2(100, 100)]
        XCTAssertEqual(PolygonEditing.nearestCorner(corners, to: Point2(90, 5), maxDistance: 44), 2)
        XCTAssertNil(PolygonEditing.nearestCorner(corners, to: Point2(50, 50), maxDistance: 44))
    }

    // MARK: SAM holes on the plane

    func testSamOutcomeKeepsHolesOnThePlane() throws {
        let n = SamCoords.maskSize
        var logits = [Float](repeating: -6, count: n * n)
        for y in 64..<192 { for x in 64..<192 { logits[y * n + x] = 5 } }
        for y in 112..<144 { for x in 112..<144 { logits[y * n + x] = -6 } }
        let geometry = try XCTUnwrap(SamFrameGeometry(
            imageWidth: 400, imageHeight: 300, viewWidth: 300, viewHeight: 400,
            displayTransform: SamCoordsTests.portraitDisplay
        ))
        func run(_ settings: SamSettings) -> SamOutcome {
            SamPipeline.evaluate(
                // Mask cell (80, 80) = image (125, 206.25) = world (-0.25, 0, 0.1875): solid part, not the hole.
                logits: logits, score: 0.9, geometry: geometry, tapImage: Point2(125, 206.25),
                camera: SamCoordsTests.downCamera, planeY: 0, tapWorld: Point3(-0.25, 0, 0.1875), settings: settings
            )
        }
        // Default: holes filled (v3/v4).
        let old = run(SamSettings())
        XCTAssertNotNil(old.corners)
        XCTAssertTrue(old.holes.isEmpty)
        XCTAssertEqual(old.componentCount, 1)
        // Hole keeping: one hole, 0.16146 x 0.12109 m = 0.019552 m².
        let kept = run(SamSettings(holeMinCells: 16, holeMinAreaM2: 0.001))
        XCTAssertNotNil(kept.corners)
        XCTAssertEqual(kept.holes.count, 1)
        let hole = try XCTUnwrap(kept.holes.first)
        XCTAssertEqual(PolygonBuilder.area(hole.map { Point2($0.x, $0.z) }), 0.019552, accuracy: 1e-4)
        XCTAssertTrue(hole.allSatisfy { $0.y == 0 })
        // A hole below the area threshold is dropped.
        let dropped = run(SamSettings(holeMinCells: 16, holeMinAreaM2: 0.05))
        XCTAssertTrue(dropped.holes.isEmpty)
        XCTAssertEqual(dropped.droppedHoles, 1)
    }

    // MARK: UV scale / material

    func testTextureSizeSetsTheUVScale() throws {
        let item = CatalogItem(id: "x", brand: "B", name: "N", texture: "x.jpg", textureSizeCm: 120)
        XCTAssertEqual(item.textureSizeMeters, 1.2, accuracy: 1e-6)
        let outline = [Point2(0, 0), Point2(2.4, 0), Point2(2.4, 0.6), Point2(0, 0.6)]
        let geometry = try PolygonBuilder.buildCounter(
            points: outline, viewer: nil, options: CounterGeometryOptions(textureSizeMeters: item.textureSizeMeters, topOffset: 0, bandHeight: 0)
        )
        // u along the 2.4 m edge: 2 tiles; v across 0.6 m: half a tile.
        let maxU = geometry.top.uvs.map { $0.x }.max() ?? 0
        let maxV = geometry.top.uvs.map { $0.y }.max() ?? 0
        XCTAssertEqual(maxU, 2, accuracy: 1e-5)
        XCTAssertEqual(maxV, 0.5, accuracy: 1e-5)
    }

    func testFinishDecodingAndMaterialMapping() throws {
        let json = """
        {"items": [
          {"id": "a", "brand": "B", "name": "A", "texture": "a.jpg", "finish": " Honed "},
          {"id": "b", "brand": "B", "name": "B", "texture": "b.jpg", "finish": "satin", "normal_texture": "b_n.png"},
          {"id": "c", "brand": "B", "name": "C", "texture": "c.jpg"}
        ]}
        """
        let catalog = try Catalog.decode(from: Data(json.utf8))
        XCTAssertEqual(catalog.items.count, 3) // unknown finish keeps the item
        XCTAssertEqual(catalog.items[0].finish, .honed)
        XCTAssertNil(catalog.items[1].finish)
        XCTAssertEqual(catalog.items[1].normalTexture, "b_n.png")
        XCTAssertNil(catalog.items[2].finish)
        XCTAssertNil(catalog.items[2].normalTexture)

        XCTAssertEqual(StoneMaterialParameters.forFinish(.honed).roughness, 0.55)
        XCTAssertEqual(StoneMaterialParameters.forFinish(.polished).roughness, 0.25)
        XCTAssertEqual(StoneMaterialParameters.forFinish(.leather).clearcoat, 0)
        // No finish, or finish mapping switched off: the v4 values.
        XCTAssertEqual(StoneMaterialParameters.forFinish(nil), .v4Default)
        XCTAssertEqual(StoneMaterialParameters.forFinish(.polished, enabled: false), .v4Default)
        XCTAssertEqual(StoneMaterialParameters.v4Default.roughness, 0.4)
    }

    func testTextureSharpnessNumbers() {
        // Demo catalog: 1012 px and 473 px per 60 cm tile.
        XCTAssertEqual(TextureScale.pixelsPerMillimeter(texturePixels: 1012, textureSizeCm: 60), 1.686667, accuracy: 1e-5)
        XCTAssertEqual(TextureScale.pixelsPerMillimeter(texturePixels: 473, textureSizeCm: 60), 0.788333, accuracy: 1e-5)
        // Focal 1500 screen px at 0.5 m: 3 px per mm needed.
        XCTAssertEqual(TextureScale.requiredPixelsPerMillimeter(focalPixels: 1500, distance: 0.5), 3, accuracy: 1e-9)
        XCTAssertEqual(TextureScale.pixelsPerMillimeter(texturePixels: 0, textureSizeCm: 60), 0)
    }
}
