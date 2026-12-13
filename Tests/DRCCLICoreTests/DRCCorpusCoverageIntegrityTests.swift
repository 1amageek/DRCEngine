import DRCCore
import Foundation
import Testing

@Suite
struct DRCCorpusCoverageIntegrityTests {
    private typealias Audit = DRCCorpusCoverageAudit

    private func issues(
        _ status: DRCCorpusCoverageAuditStatus, required: Int = 1, satisfied: Int = 1, missing: Int = 0,
        familyMissing: Int? = nil, includeAction: Bool = false
    ) throws -> [String] {
        let familyCount = familyMissing ?? missing
        let audit = Audit(
            auditID: "audit", status: status, policyID: "width",
            summary: .init(
                caseCount: 1, matchedCaseCount: 1, meetsCriteria: true,
                durationBudgetPassedCaseCount: 1, durationBudgetPassRate: 1, oracleCaseCount: 1,
                oracleAgreementPassedCaseCount: 1, oracleReadinessBlockedCaseCount: 0,
                oracleExecutionFailedCaseCount: 0, requiredRequirementCount: required,
                satisfiedRequirementCount: satisfied, missingRequirementCount: missing,
                observedCoverageTagCount: 1, requiredCoverageTagCount: 1, coveredRequiredCoverageTagCount: 1
            ),
            observedCoverageTags: ["drc.width"],
            coverageFamilies: [.init(
                familyID: "drc.width", observedCoverageTags: ["drc.width"], requiredCoverageTags: ["drc.width"],
                coveredRequiredCoverageTags: ["drc.width"], missingRequiredCoverageTags: [], observedCaseCount: 1,
                requiredRequirementCount: required, satisfiedRequirementCount: familyMissing == nil ? satisfied : 0,
                missingRequirementCount: familyCount, coveragePassRate: 1
            )],
            missingRequirements: missing == 1 ? [.init(
                requirementID: "width", title: "Width", missingCoverageTags: [],
                observedCaseCount: 1, requiredCaseCount: 2, reason: "Insufficient observations", suggestedActions: []
            )] : [],
            suggestedActions: includeAction ? [.init(actionID: "inspect", requirementID: "width", reason: "Check")] : []
        )
        let bytes = try JSONEncoder().encode(audit)
        let saved = try JSONDecoder().decode(Audit.self, from: bytes)
        return saved.validateIntegrity().map(\.code)
    }

    @Test func verdictTracksMissingRequirementsEvenAfterPassingAssessment() throws {
        #expect(try issues(.satisfied).isEmpty)
        #expect(try issues(.incomplete, satisfied: 0, missing: 1, includeAction: true).isEmpty)
        let code = "drc_corpus_coverage_audit_status_mismatch"
        #expect(try issues(.incomplete) == [code])
        #expect(try issues(.satisfied, satisfied: 0, missing: 1) == [code])
        let dangling = try issues(.satisfied, includeAction: true)
        #expect(dangling == ["drc_corpus_coverage_audit_dangling_suggested_action_requirement"])
        let mismatch = try issues(.satisfied, familyMissing: 1)
        #expect(mismatch == ["drc_corpus_coverage_audit_count_exceeds_total"])
    }

    @Test func requirementTotalsPartitionAtBothScopesWithoutOverflow() throws {
        #expect(try issues(.satisfied, required: .max, satisfied: .max).isEmpty)
        #expect(try issues(.incomplete, required: .max, satisfied: .max - 1, missing: 1).isEmpty)
        let short = try issues(.satisfied, required: 2)
        let excess = try issues(.incomplete, required: .max, satisfied: .max, missing: 1)
        for prefix in ["drc_corpus_coverage_audit_", "drc_corpus_coverage_audit_family_"] {
            #expect(short.contains(prefix + "requirement_counts_below_required"))
            #expect(excess.contains(prefix + "requirement_counts_exceed_required"))
        }
        let negative = try issues(.satisfied, satisfied: .min, missing: -1)
        #expect(negative.filter { $0 == "drc_corpus_coverage_audit_negative_count" }.count == 4)
    }
}
