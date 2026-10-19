/// Source-complete numerical input. The caller rejects unknown or missing required gate facts.
public struct NativeSourceAntennaInput: Sendable, Hashable, Codable {
    public struct Layer: Sendable, Hashable, Codable {
        public enum Kind: Sendable, Hashable, Codable {
            case routing
            case cut(lowerLayerID: String, upperLayerID: String)
        }
        public let id: String
        public let kind: Kind
        public init(id: String, kind: Kind) { self.id = id; self.kind = kind }
    }
    public struct Rectangle: Sendable, Hashable, Codable {
        public let id: String
        public let layerID: String
        public let netID: String?
        public let minX: Int64
        public let minY: Int64
        public let maxX: Int64
        public let maxY: Int64
        public init(id: String, layerID: String, netID: String?, minX: Int64, minY: Int64, maxX: Int64, maxY: Int64) {
            self.id = id; self.layerID = layerID; self.netID = netID
            self.minX = minX; self.minY = minY; self.maxX = maxX; self.maxY = maxY
        }
    }
    public struct Terminal: Sendable, Hashable, Codable {
        public let id: String
        public let netID: String
        public let portRecordIDs: [String]
        /// Nil denotes a caller-established non-gate terminal, not unknown source coverage.
        public let gateAreaSquareMicrons: Double?
        public let diffusionAreaSquareMicrons: Double
        public init(id: String, netID: String, portRecordIDs: [String], gateAreaSquareMicrons: Double?, diffusionAreaSquareMicrons: Double) {
            self.id = id; self.netID = netID; self.portRecordIDs = portRecordIDs
            self.gateAreaSquareMicrons = gateAreaSquareMicrons; self.diffusionAreaSquareMicrons = diffusionAreaSquareMicrons
        }
    }
    public struct PWLPoint: Sendable, Hashable, Codable {
        public let diffusionAreaSquareMicrons: Double
        public let ratio: Double
        public init(diffusionAreaSquareMicrons: Double, ratio: Double) { self.diffusionAreaSquareMicrons = diffusionAreaSquareMicrons; self.ratio = ratio }
    }
    public enum RatioLimit: Sendable, Hashable, Codable {
        case scalar(Double)
        case pwl([PWLPoint])
    }
    public struct Rule: Sendable, Hashable, Codable {
        public enum Basis: String, Sendable, Hashable, Codable { case surface, sidewall, cutArea }
        public let id: String
        public let layerID: String
        public let basis: Basis
        public let thicknessMicrons: Double?
        public let limit: RatioLimit
        public let oxide: String
        public init(id: String, layerID: String, basis: Basis, thicknessMicrons: Double? = nil, limit: RatioLimit, oxide: String = "OXIDE1") {
            self.id = id; self.layerID = layerID; self.basis = basis; self.thicknessMicrons = thicknessMicrons; self.limit = limit; self.oxide = oxide
        }
    }
    public let unitsPerMicron: UInt64
    public let layers: [Layer]
    public let rectangles: [Rectangle]
    public let terminals: [Terminal]
    public let targetNetIDs: [String]
    public let rules: [Rule]
    public init(unitsPerMicron: UInt64, layers: [Layer], rectangles: [Rectangle], terminals: [Terminal], targetNetIDs: [String], rules: [Rule]) {
        self.unitsPerMicron = unitsPerMicron; self.layers = layers; self.rectangles = rectangles
        self.terminals = terminals; self.targetNetIDs = targetNetIDs; self.rules = rules
    }
}
