import DRCCore
import DRCRuntime
import Foundation
import LayoutCore
import LayoutIO
import LayoutTech
import Testing
@testable import DRCNative

@Suite("Flat Magic paint")
struct MagicPaintReaderTests {
    private let input = """
    magic
    tech process
    magscale 1 2
    timestamp 0
    << cut >>
    rect -10 0 20 40
    << end >>
    """

    private func deck(maximumBytes: Int, maximumShapes: Int) throws -> Data {
        let ids = ["MET", "CUT"].map { LayoutLayerID(name: $0, purpose: "drawing") }
        let tech = LayoutTechDatabase(
            grid: 0.005,
            layers: ids.enumerated().map { i, layer in
                LayoutLayerDefinition(id: layer, displayName: layer.name, gdsLayer: i, gdsDatatype: 0, color: .gray)
            },
            vias: [],
            layerRules: ids.map {
                LayoutLayerRuleSet(layerID: $0, minWidth: 0.14, minSpacing: 0, minArea: 0, minDensity: 0, maxDensity: 1)
            }
        )
        let bytes = try JSONEncoder().encode(tech)
        let json = try JSONSerialization.jsonObject(with: bytes)
        var object = try #require(json as? [String: Any])
        object["magicPaint"] = [
            "technology": "process", "numerator": 1, "denominator": 2, "unitsPerCoordinate": 5,
            "maximumBytes": maximumBytes, "maximumShapes": maximumShapes,
            "paints": ["cut": ids.map { ["name": $0.name, "purpose": $0.purpose] }],
        ] as [String: Any]
        return try JSONSerialization.data(withJSONObject: object)
    }

    @Test func exactByteAndExpansionBoundsAndSignedCoordinates() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mag")
        try Data(input.utf8).write(to: url)
        defer { remove(url) }
        let bytes = try deck(maximumBytes: input.utf8.count, maximumShapes: 2)
        let tech = try JSONDecoder().decode(LayoutTechDatabase.self, from: bytes)
        let reader = try JSONDecoder().decode(MagicPaintReader.self, from: bytes)
        let document = try reader.read(url, tech: tech)
        let cell = try #require(document.cells.first)
        #expect(cell.shapes.map(\.layer.name) == ["MET", "CUT"])
        let rectangle = LayoutRect(origin: .init(x: -0.05, y: 0), size: .init(width: 0.15, height: 0.2))
        #expect(cell.shapes.allSatisfy { $0.geometry == .rect(rectangle) })
        for (limit, shapes) in [(input.utf8.count - 1, 2), (input.utf8.count, 1)] {
            let data = try deck(maximumBytes: limit, maximumShapes: shapes)
            let bounded = try JSONDecoder().decode(MagicPaintReader.self, from: data)
            #expect(throws: DRCError.self) { try bounded.read(url, tech: tech) }
        }
    }

    @Test func nativeRunRejectsInvalidRecordsAndWrongTopCell() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { remove(directory) }
        let url = directory.appending(path: "cell.mag")
        let profile = directory.appending(path: "profile.json")
        let bytes = try deck(maximumBytes: 4096, maximumShapes: 10)
        try bytes.write(to: profile)
        func run(_ top: String, format: DRCLayoutFormat = .auto) async throws -> DRCExecutionResult {
            let request = DRCRequest(
                layoutURL: url, topCell: top, layoutFormat: format, technologyURL: profile,
                backendSelection: .init(backendID: "native-gds")
            )
            return try await LayoutGDSDRCBackend().run(request)
        }
        try Data(input.utf8).write(to: url)
        let inferred = try await run("cell")
        #expect(inferred.result.passed)
        await #expect(throws: DRCError.self) { try await run("wrong") }
        for (from, to) in [
            ("tech process", "tech other"), ("1 2", "2 1"), ("<< cut >>", "<< unknown >>"),
            ("rect", "tri"), ("-10", "2147483647"), ("-10", "21"), ("-10", "20"),
            ("<< end >>", ""), ("<< end >>", "<< end >>\nuse child instance"),
            ("rect", "use child instance\nrect"), ("timestamp 0", "timestamp bad"),
        ] {
            let modified = input.replacingOccurrences(of: from, with: to)
            try Data(modified.utf8).write(to: url)
            await #expect(throws: DRCError.self) { try await run("cell", format: .magicLayout) }
        }
        try Data(input.utf8).write(to: url)
        let unbound = try JSONDecoder().decode(LayoutTechDatabase.self, from: bytes)
        let unboundData = try JSONEncoder().encode(unbound)
        try unboundData.write(to: profile)
        await #expect(throws: DRCError.self) { try await run("cell") }
    }

    @Test func paintRulesCannotQualifyRawGDS() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { remove(directory) }
        let url = directory.appending(path: "cell.gds")
        let profile = directory.appending(path: "profile.json")
        let bytes = try deck(maximumBytes: 4096, maximumShapes: 10)
        let tech = try JSONDecoder().decode(LayoutTechDatabase.self, from: bytes)
        let layer = try #require(tech.layers.last)
        let rectangle = LayoutRect(origin: .init(x: 0, y: 0), size: .init(width: 0.2, height: 0.2))
        let shape = LayoutShape(layer: layer.id, geometry: .rect(rectangle))
        let cell = LayoutCell(name: "cell", shapes: [shape])
        let document = LayoutDocument(name: "cell", units: tech.units, cells: [cell], topCellID: cell.id)
        try MaskDataFormatConverter(tech: tech).exportDocument(document, to: url, format: .gds)
        let request = DRCRequest(layoutURL: url, topCell: "cell", layoutFormat: .gds, technologyURL: profile)
        let raw = try JSONEncoder().encode(tech)
        try raw.write(to: profile)
        let accepted = try await LayoutGDSDRCBackend().run(request)
        #expect(accepted.result.passed)
        try bytes.write(to: profile)
        await #expect(throws: DRCError.invalidInput("A magicPaint technology deck requires Magic paint input.")) {
            try await LayoutGDSDRCBackend().run(request)
        }
    }

    private func remove(_ url: URL) {
        do { try FileManager.default.removeItem(at: url) }
        catch { Issue.record("Failed to remove test fixture: \(error)") }
    }
}
