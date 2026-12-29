public struct DRCCorpusCoverageAuditIntegrityIssue: Sendable, Hashable, Codable {
    public let code: String
    public let fieldPath: String
    public let message: String

    public init(
        code: String,
        fieldPath: String,
        message: String
    ) {
        self.code = code
        self.fieldPath = fieldPath
        self.message = message
    }

    public static func issue(
        code: String,
        fieldPath: String,
        message: String
    ) -> DRCCorpusCoverageAuditIntegrityIssue {
        DRCCorpusCoverageAuditIntegrityIssue(
            code: code,
            fieldPath: fieldPath,
            message: message
        )
    }
}
