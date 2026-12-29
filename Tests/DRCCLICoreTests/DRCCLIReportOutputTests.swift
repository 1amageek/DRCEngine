import Foundation
import Testing
import DRCCore
import DRCCLICore
import DRCNative
import LayoutCore
import LayoutTech


extension DRCCLIOptionsTests {
    @Test func currentCorpusReportFixtureDecodesAndValidatesEvidence() throws {
        let fixtureURL = try #require(Bundle.module.url(
            forResource: "drc-corpus-report-v2",
            withExtension: "json",
            subdirectory: "Fixtures/Contracts"
        ))
        let report = try JSONDecoder().decode(
            DRCCorpusReport.self,
            from: Data(contentsOf: fixtureURL)
        )

        #expect(report.schemaVersion == DRCCorpusReport.currentSchemaVersion)
        #expect(report.assessment.meetsCriteria)
        try report.validateEvidence()
    }

    @Test func corpusReportRejectsMissingEvidenceProjections() {
        let data = Data("""
        {
          "schemaVersion" : 1,
          "passed" : true,
          "caseCount" : 0,
          "matchedCaseCount" : 0,
          "budgetExceededCaseCount" : 0,
          "totalDurationSeconds" : 0,
          "caseResults" : []
        }
        """.utf8)

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(DRCCorpusReport.self, from: data)
        }
    }

    @Test func cliOutputIncludesStructuredDiagnostics() throws {
        let diagnostic = DRCDiagnostic(
            severity: .error,
            message: "Minimum width violation",
            ruleID: "met1.width",
            kind: "minimumWidth",
            layer: "met1",
            measured: 0.1,
            required: 0.5,
            unit: "micrometer",
            region: DRCRegion(x: 0, y: 0, width: 0.1, height: 1),
            relatedShapeIDs: ["thin"],
            rawLine: "MIN_WIDTH layer=met1 id=thin"
        )
        let output = DRCCLIOutput(result: try DRCExecutionResult.inProcess(
            request: DRCRequest(layoutURL: URL(filePath: "/tmp/layout.json"), topCell: "inv"),
            result: DRCResult(
                backendID: "native",
                toolName: "NativeDRC",
                success: true,
                completed: true,
                logPath: "",
                diagnostics: [diagnostic]
            ),
            waiverReport: DRCWaiverApplicationReport(
                waivedDiagnosticCount: 0,
                appliedWaivers: [],
                unusedWaiverIDs: ["unused"]
            )
        ))

        #expect(output.status == "failed")
        #expect(output.diagnosticSummary.errorCount == 1)
        #expect(output.runSummary.activeViolationCount == 1)
        #expect(output.runSummary.waivedViolationCount == 0)
        #expect(output.runSummary.violationBuckets.first?.ruleID == "met1.width")
        #expect(output.runSummary.violationBuckets.first?.representativeRegion == DRCRegion(x: 0, y: 0, width: 0.1, height: 1))
        #expect(output.runSummary.violationBuckets.first?.relatedShapeIDs == ["thin"])
        #expect(output.diagnostics == [diagnostic])
        #expect(output.waiverReport?.unusedWaiverIDs == ["unused"])
    }

    @Test func cliOutputUsesRunSummaryForWaivedDiagnostics() throws {
        let diagnostic = DRCDiagnostic(
            severity: .error,
            message: "Waived minimum width violation",
            ruleID: "met1.width",
            kind: "minimumWidth",
            layer: "met1",
            measured: 0.1,
            required: 0.5,
            unit: "micrometer",
            relatedShapeIDs: ["thin"],
            waiverID: "waive-thin",
            waiverReason: "Fixture waiver",
            rawLine: "MIN_WIDTH layer=met1 id=thin"
        )
        let output = DRCCLIOutput(result: try DRCExecutionResult.inProcess(
            request: DRCRequest(layoutURL: URL(filePath: "/tmp/layout.json"), topCell: "inv"),
            result: DRCResult(
                backendID: "native",
                toolName: "NativeDRC",
                success: true,
                completed: true,
                logPath: "",
                diagnostics: [diagnostic]
            ),
            waiverReport: DRCWaiverApplicationReport(
                waivedDiagnosticCount: 1,
                appliedWaivers: [
                    DRCAppliedWaiver(
                        waiverID: "waive-thin",
                        ruleID: "met1.width",
                        diagnosticMessage: "Waived minimum width violation"
                    ),
                ],
                unusedWaiverIDs: []
            )
        ))

        #expect(output.status == output.runSummary.status)
        #expect(output.status == "passed")
        #expect(output.diagnosticSummary == output.runSummary.diagnosticSummary)
        #expect(output.diagnosticSummary.errorCount == 0)
        #expect(output.diagnosticSummary.waivedErrorCount == 1)
        #expect(output.runSummary.activeViolationCount == 0)
        #expect(output.runSummary.waivedViolationCount == 1)
        #expect(output.diagnostics == [diagnostic])
        #expect(output.waiverReport?.waivedDiagnosticCount == 1)
    }

    @Test func summarizeReportCLIReadsSavedReportAndEmitsRunSummary() async throws {
        let root = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(root) }
        let reportURL = root.appending(path: "drc-report.json")
        try writeJSON(try DRCExecutionResult.inProcess(
            request: DRCRequest(layoutURL: URL(filePath: "/tmp/layout.json"), topCell: "inv"),
            result: DRCResult(
                backendID: "native",
                toolName: "NativeDRC",
                success: true,
                completed: true,
                logPath: "",
                diagnostics: [
                    DRCDiagnostic(
                        severity: .error,
                        message: "Minimum width violation",
                        ruleID: "met1.width",
                        kind: "minimumWidth",
                        layer: "met1",
                        measured: 0.1,
                        required: 0.5,
                        unit: "micrometer",
                        relatedShapeIDs: ["thin"],
                        rawLine: "MIN_WIDTH layer=met1 id=thin"
                    ),
                ]
            )
        ), to: reportURL)

        let result = await DRCCLI.invoke(arguments: [
            "--summarize-report", reportURL.path(percentEncoded: false),
            "--json",
        ])
        let data = try #require(result.standardOutput.data(using: .utf8))
        let report = try JSONDecoder().decode(CLIRunSummaryReport.self, from: data)

        #expect(result.exitCode == 0)
        #expect(report.summary.status == "failed")
        #expect(report.summary.activeViolationCount == 1)
        #expect(report.summary.violationBuckets.first?.ruleID == "met1.width")
        #expect(report.reportURL == reportURL)
    }

    private struct CLIRunSummaryReport: Decodable {
        let reportURL: URL?
        let summary: Summary

        struct Summary: Decodable {
            let status: String
            let activeViolationCount: Int
            let violationBuckets: [Bucket]
        }

        struct Bucket: Decodable {
            let ruleID: String?
        }
    }
}
