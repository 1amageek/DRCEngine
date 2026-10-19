public struct NativeSourceAntennaBudget: Sendable {
    public let limits: NativeSourceAntennaLimits
    public private(set) var spentWork = 0
    public private(set) var spentStorageEntries = 0
    public init(limits: NativeSourceAntennaLimits) throws(NativeSourceAntennaError) {
        guard limits.maximumInputRecords > 0, limits.maximumResults > 0, limits.maximumWork >= 0, limits.maximumStorageEntries >= 0 else {
            throw .invalid("Invalid source antenna limits.")
        }
        self.limits = limits
    }
    mutating func work(_ count: Int = 1) throws(NativeSourceAntennaError) {
        guard count >= 0, count <= limits.maximumWork - spentWork else { throw .quota("work") }
        spentWork += count
    }
    mutating func storage(_ count: Int) throws(NativeSourceAntennaError) {
        guard count >= 0, count <= limits.maximumStorageEntries - spentStorageEntries else { throw .quota("storageEntries") }
        spentStorageEntries += count
    }
    mutating func sorting(_ count: Int) throws(NativeSourceAntennaError) {
        var levels = 1, n = count
        while n > 1 { levels += 1; n = n / 2 + n % 2 }
        let cost = count.multipliedReportingOverflow(by: levels)
        guard !cost.overflow else { throw .arithmeticOverflow }
        try work(cost.partialValue)
        try storage(count)
    }
}
