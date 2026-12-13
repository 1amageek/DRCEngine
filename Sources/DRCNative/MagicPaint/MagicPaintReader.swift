import DRCCore
import Foundation
import LayoutCore
import LayoutTech

struct MagicPaintReader: Decodable {
    private struct Binding: Decodable {
        let technology: String
        let numerator: Int
        let denominator: Int
        let unitsPerCoordinate: Int32
        let maximumBytes: Int
        let maximumShapes: Int
        let paints: [String: [LayoutLayerID]]
    }

    private let magicPaint: Binding

    func read(_ url: URL, tech: LayoutTechDatabase) throws -> LayoutDocument {
        let profile = magicPaint
        let layers = Set(tech.layers.map(\.id))
        guard !profile.technology.isEmpty, profile.numerator > 0, profile.denominator > 0,
              profile.unitsPerCoordinate > 0, profile.maximumBytes > 0, profile.maximumBytes < Int.max,
              profile.maximumShapes > 0, !profile.paints.isEmpty, profile.paints["end"] == nil,
              profile.paints.values.allSatisfy({ ids in
                  !ids.isEmpty && Set(ids).count == ids.count && Set(ids).isSubset(of: layers)
              }) else {
            throw DRCError.invalidInput("Invalid Magic paint profile.")
        }
        let bytes = try inputBytes(url, limit: profile.maximumBytes)
        guard bytes.allSatisfy({ $0 == 9 || $0 == 10 || $0 == 13 || (32...126).contains($0) }) else {
            throw DRCError.invalidInput("Magic paint requires ASCII text.")
        }
        let text = String(decoding: bytes, as: UTF8.self)
        let name = url.deletingPathExtension().lastPathComponent
        var cell = LayoutCell(name: name)
        var section: [LayoutLayerID] = []
        var ended = false
        var record = 0
        var sectionHasPaint = false
        for (index, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            if Task.isCancelled { throw DRCError.cancelled("Magic paint read cancelled.") }
            let fields = line.split(whereSeparator: \.isWhitespace)
            if fields.isEmpty { continue }
            let invalid = DRCError.invalidInput("Invalid or unsupported Magic paint record at line \(index + 1).")
            guard !ended else { throw invalid }
            record += 1
            switch record {
            case 1:
                guard fields == ["magic"] else { throw invalid }
            case 2:
                guard fields.count == 2, fields[0] == "tech", fields[1] == profile.technology else { throw invalid }
            case 3:
                guard fields.count == 3, fields[0] == "magscale",
                      Int(fields[1]) == profile.numerator, Int(fields[2]) == profile.denominator else { throw invalid }
            case 4:
                guard fields.count == 2, fields[0] == "timestamp", UInt64(fields[1]) != nil else { throw invalid }
            default:
                if fields.count == 3, fields[0] == "<<", fields[2] == ">>" {
                    guard section.isEmpty || sectionHasPaint else { throw invalid }
                    if fields[1] == "end" {
                        ended = true
                    } else {
                        guard let ids = profile.paints[String(fields[1])] else { throw invalid }
                        section = ids
                        sectionHasPaint = false
                    }
                    continue
                }
                guard fields.count == 5, fields[0] == "rect", !section.isEmpty else { throw invalid }
                guard section.count <= profile.maximumShapes - cell.shapes.count else {
                    throw DRCError.invalidInput("Magic paint shape limit exceeded.")
                }
                func coordinate(_ field: Substring) throws -> Int32 {
                    guard let raw = Int32(field) else { throw invalid }
                    let (value, overflow) = raw.multipliedReportingOverflow(by: profile.unitsPerCoordinate)
                    guard !overflow else { throw invalid }
                    return value
                }
                let x0 = try coordinate(fields[1])
                let y0 = try coordinate(fields[2])
                let x1 = try coordinate(fields[3])
                let y1 = try coordinate(fields[4])
                guard x1 > x0, y1 > y0 else { throw invalid }
                let scale = tech.units.scale
                let rect = LayoutRect(
                    origin: LayoutPoint(x: scale.micrometers(forDatabaseUnits: Int64(x0)),
                                        y: scale.micrometers(forDatabaseUnits: Int64(y0))),
                    size: LayoutSize(width: scale.micrometers(forDatabaseUnits: Int64(x1) - Int64(x0)),
                                     height: scale.micrometers(forDatabaseUnits: Int64(y1) - Int64(y0)))
                )
                for layer in section {
                    cell.shapes.append(LayoutShape(layer: layer, geometry: .rect(rect)))
                }
                sectionHasPaint = true
            }
        }
        guard ended, !cell.shapes.isEmpty else { throw DRCError.invalidInput("Incomplete or empty Magic paint.") }
        return LayoutDocument(name: name, units: tech.units, cells: [cell], topCellID: cell.id)
    }

    private func inputBytes(_ url: URL, limit: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        var bytes = Data()
        do {
            while bytes.count <= limit {
                if Task.isCancelled { throw DRCError.cancelled("Magic paint read cancelled.") }
                let count = min(64 * 1024, limit - bytes.count + 1)
                guard let chunk = try handle.read(upToCount: count), !chunk.isEmpty else { break }
                bytes.append(chunk)
            }
        } catch {
            try handle.close()
            throw error
        }
        try handle.close()
        guard bytes.count <= limit else { throw DRCError.invalidInput("Magic paint byte limit exceeded.") }
        return bytes
    }
}
