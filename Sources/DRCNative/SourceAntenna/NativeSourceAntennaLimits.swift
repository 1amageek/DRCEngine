public struct NativeSourceAntennaLimits: Sendable, Hashable, Codable {
    public let maximumInputRecords: Int
    public let maximumResults: Int
    public let maximumWork: Int
    public let maximumStorageEntries: Int
    public init(maximumInputRecords: Int, maximumResults: Int, maximumWork: Int, maximumStorageEntries: Int) {
        self.maximumInputRecords = maximumInputRecords; self.maximumResults = maximumResults
        self.maximumWork = maximumWork; self.maximumStorageEntries = maximumStorageEntries
    }
}
