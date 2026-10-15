public struct NativeSourceAntennaResult: Sendable, Hashable, Codable {
    public struct NonGateComponent: Sendable, Hashable, Codable {
        public enum Reason: String, Sendable, Hashable, Codable { case noGateAtPrefix }
        public let ruleID: String
        public let stageLayerID: String
        public let netID: String
        public let componentRecordIDs: [String]
        public let terminalIDs: [String]
        public let reason: Reason
    }
    public struct Measurement: Sendable, Hashable, Codable {
        public let ruleID: String
        public let stageLayerID: String
        public let netID: String
        public let componentRecordIDs: [String]
        public let terminalIDs: [String]
        public let unionAreaDBU2: UInt64
        public let unionPerimeterDBU: UInt64
        public let numeratorSquareMicrons: Double
        public let gateAreaSquareMicrons: Double
        public let diffusionAreaSquareMicrons: Double
        public let ratio: Double
        public let limit: Double
        public var passed: Bool { ratio <= limit }
    }
    public let measurements: [Measurement]
    public let nonGateComponents: [NonGateComponent]
    public let spentWork: Int
    public let spentStorageEntries: Int
    public var passed: Bool { !measurements.isEmpty && measurements.allSatisfy(\.passed) }
}
