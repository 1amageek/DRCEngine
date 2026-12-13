import Foundation
import Testing
import DRCCore

@Suite("DRC corpus report combiner")
struct DRCCorpusReportCombinerTests {
    @Test func mixedEvidenceKindsAndDuplicateCaseIDsFailAssessment() {
        let primary = report(evidenceKind: .regression, caseID: "same")
        let included = report(evidenceKind: .independentCorrelation, caseID: "same")

        let combined = DRCCorpusReportCombiner().combine(
            primaryReport: primary,
            includedReports: [included]
        )

        #expect(combined.evidenceKind == .regression)
        #expect(!combined.assessment.meetsCriteria)
        #expect(combined.assessment.findings.contains { $0.code == "mixed_evidence_kinds" })
        #expect(combined.assessment.findings.contains { $0.code == "duplicate_case_ids" })
    }

    @Test func homogeneousIndependentEvidenceKeepsItsAssessmentLane() {
        let primary = report(evidenceKind: .independentCorrelation, caseID: "primary")
        let included = report(evidenceKind: .independentCorrelation, caseID: "included")

        let combined = DRCCorpusReportCombiner().combine(
            primaryReport: primary,
            includedReports: [included]
        )

        #expect(combined.evidenceKind == .independentCorrelation)
        #expect(combined.assessment.criteria.requireIndependentOracle)
    }

    @Test func independentRuleCorrelationKeepsIndependentOracleRequirement() {
        let primary = report(evidenceKind: .independentRuleCorrelation, caseID: "primary")
        let included = report(evidenceKind: .independentRuleCorrelation, caseID: "included")

        let combined = DRCCorpusReportCombiner().combine(
            primaryReport: primary,
            includedReports: [included]
        )

        #expect(combined.evidenceKind == .independentRuleCorrelation)
        #expect(combined.assessment.criteria.requireIndependentOracle)
        #expect(combined.assessment.findings.contains { $0.code == "independent_oracle_missing" })
    }

    @Test func combinedSupplementalFindingsRemainValidEvidence() throws {
        let primary = report(evidenceKind: .regression, caseID: "primary")
        let included = report(evidenceKind: .independentCorrelation, caseID: "included")
        let combined = DRCCorpusReportCombiner().combine(
            primaryReport: primary,
            includedReports: [included]
        )

        #expect(combined.assessment.findings.contains { $0.code == "mixed_evidence_kinds" })
        try combined.validateEvidence()
    }

    @Test("Each retained source must fall in the closed audit interval")
    func combinedFreshness() throws {
        let time = try Date.ISO8601FormatStyle().parse("2026-12-13T09:51:00Z")
        let policy = DRCCorpusCoverageAuditPolicy(
            policyID: "fresh", requirePassingAssessment: false, requireOracleAgreement: false,
            maxReportAgeSeconds: 60,
            requirements: [.init(requirementID: "width", title: "Width", requiredCoverageTags: ["drc.width"])]
        )
        let primary = report(evidenceKind: .regression, caseID: "first", generatedAt: "2026-12-13T09:50:19Z")
        let times: [(String?, Bool)] = [
            ("2026-12-13T18:50:00+09:00", true),
            ("2026-12-13T00:51:00-09:00", true),
            ("2026-12-13T18:49:59.999+09:00", false),
            ("2026-12-13T09:51:00.001Z", false),
            ("2026-12-13T09:50:01Zjunk", false),
            ("2026-02-30T09:50:19Z", false),
            ("malformed", false), (nil, false),
        ]
        for (stamp, accepted) in times {
            let other = report(evidenceKind: .regression, caseID: "next", generatedAt: stamp)
            for (first, second) in [(primary, other), (other, primary)] {
                let audit = DRCCorpusCoverageAuditor().audit(
                    primaryReport: first, includedReports: [second], policy: policy, checkedAt: time
                )
                #expect((audit.status == .satisfied) == accepted)
                #expect(audit.missingRequirements.map(\.requirementID) == (accepted ? [] : ["retained-report-freshness"]))
                if accepted {
                    #expect(audit.summary.reportAgeSeconds == (stamp == times[0].0 ? 60 : 41))
                } else if stamp == "malformed" {
                    #expect(audit.summary.reportGeneratedAt == stamp)
                    #expect(audit.missingRequirements.first?.reason.contains("invalid") == true)
                }
            }
        }
    }

    @Test("Fractional check instants survive output and nonfinite check times cannot qualify")
    func fractionalCheckInstant() throws {
        let time = try Date.ISO8601FormatStyle().parse("2026-12-13T09:51:00Z")
        let input = report(evidenceKind: .regression, caseID: "first", generatedAt: "2026-12-13T09:50:00Z")
        let policy = DRCCorpusCoverageAuditPolicy(
            policyID: "fresh", requirePassingAssessment: false, requireOracleAgreement: false,
            maxReportAgeSeconds: 60,
            requirements: [.init(requirementID: "width", title: "Width", requiredCoverageTags: ["drc.width"])]
        )
        let auditor = DRCCorpusCoverageAuditor()
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        for delta in [0.75, 0.123456, 0.000002] {
            let checked = time.addingTimeInterval(delta)
            let audit = auditor.audit(report: input, policy: policy, checkedAt: checked)
            let output = try #require(audit.summary.checkedAt)
            let replay = try format.parse(output)
            #expect(replay == checked)
            #expect(audit.status == .incomplete)
            #expect(audit.summary.reportAgeSeconds == replay.timeIntervalSince(time) + 60)
        }
        let invalid = Date(timeIntervalSinceReferenceDate: .nan)
        let refused = auditor.audit(report: input, policy: policy, checkedAt: invalid)
        #expect(refused.status == .incomplete)
        #expect(refused.summary.checkedAt == nil)
    }

    @Test("A stored aggregate cannot claim a single time for distinct source instants")
    func combinedTimeRoundTrip() throws {
        let first = report(evidenceKind: .regression, caseID: "first", generatedAt: "2026-12-13T09:50:19Z")
        let same = report(evidenceKind: .regression, caseID: "same", generatedAt: "2026-12-13T18:50:19+09:00")
        let later = report(evidenceKind: .regression, caseID: "later", generatedAt: "2026-12-13T09:50:20Z")
        let combiner = DRCCorpusReportCombiner()
        let exact = combiner.combine(primaryReport: first, includedReports: [same])
        #expect(exact.generatedAt == first.generatedAt)
        let mixed = combiner.combine(primaryReport: first, includedReports: [later])
        let data = try JSONEncoder().encode(mixed)
        let decoded = try JSONDecoder().decode(DRCCorpusReport.self, from: data)
        #expect(decoded.generatedAt == nil)
        let policy = DRCCorpusCoverageAuditPolicy(
            policyID: "large", requirePassingAssessment: false, requireOracleAgreement: false,
            maxReportAgeSeconds: .greatestFiniteMagnitude,
            requirements: [.init(requirementID: "width", title: "Width", requiredCoverageTags: ["drc.width"])]
        )
        let audit = DRCCorpusCoverageAuditor().audit(report: decoded, policy: policy, checkedAt: Date(timeIntervalSince1970: 0))
        #expect(audit.status == .incomplete)
        #expect(audit.missingRequirements.first?.requiredCaseCount == Int.max)
    }

    private func report(
        evidenceKind: DRCCorpusEvidenceKind,
        caseID: String,
        generatedAt: String? = nil
    ) -> DRCCorpusReport {
        let summary = DRCDiagnosticSummary(infoCount: 0, warningCount: 0, errorCount: 0)
        let result = DRCCorpusCaseResult(
            caseID: caseID,
            matched: true,
            expectedPassed: true,
            actualPassed: true,
            expectedActiveErrorRuleIDs: [],
            actualActiveErrorRuleIDs: [],
            coverageTags: ["drc.width"],
            expectationMatched: true,
            durationSeconds: 0.1,
            expectedMaxDurationSeconds: 1,
            durationBudgetPassed: true,
            failureReasons: [],
            diagnosticSummary: summary,
            reportPath: nil,
            manifestPath: nil
        )
        return DRCCorpusReport(
            generatedAt: generatedAt,
            passed: true,
            caseCount: 1,
            matchedCaseCount: 1,
            evidenceKind: evidenceKind,
            caseResults: [result]
        )
    }
}
