import Foundation

extension DRCCorpusCoverageAudit {
    public func validateIntegrity() -> [DRCCorpusCoverageAuditIntegrityIssue] {
        var issues: [DRCCorpusCoverageAuditIntegrityIssue] = []
        appendRequiredFieldIssues(&issues)
        appendSummaryIssues(&issues)
        appendCoverageFamilyIssues(&issues)
        appendMissingRequirementIssues(&issues)
        return issues
    }

    private func appendRequiredFieldIssues(_ issues: inout [DRCCorpusCoverageAuditIntegrityIssue]) {
        if schemaVersion != Self.currentSchemaVersion {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_schema_version_unsupported",
                fieldPath: "schemaVersion",
                message: "DRC corpus coverage audit schemaVersion \(schemaVersion) is not supported."
            ))
        }
        appendNonEmptyIssue(&issues, value: auditID, fieldPath: "auditID")
        appendNonEmptyIssue(&issues, value: policyID, fieldPath: "policyID")
        if let reportPath {
            appendPathIssues(&issues, path: reportPath, fieldPath: "reportPath")
        }
    }

    private func appendSummaryIssues(_ issues: inout [DRCCorpusCoverageAuditIntegrityIssue]) {
        appendNonNegativeIssue(&issues, value: summary.caseCount, fieldPath: "summary.caseCount")
        appendNonNegativeIssue(&issues, value: summary.matchedCaseCount, fieldPath: "summary.matchedCaseCount")
        appendNonNegativeIssue(
            &issues,
            value: summary.durationBudgetPassedCaseCount,
            fieldPath: "summary.durationBudgetPassedCaseCount"
        )
        appendUnitRateIssue(&issues, value: summary.durationBudgetPassRate, fieldPath: "summary.durationBudgetPassRate")
        appendNonNegativeIssue(&issues, value: summary.oracleCaseCount, fieldPath: "summary.oracleCaseCount")
        appendNonNegativeIssue(
            &issues,
            value: summary.oracleAgreementPassedCaseCount,
            fieldPath: "summary.oracleAgreementPassedCaseCount"
        )
        appendNonNegativeIssue(
            &issues,
            value: summary.oracleReadinessBlockedCaseCount,
            fieldPath: "summary.oracleReadinessBlockedCaseCount"
        )
        appendNonNegativeIssue(
            &issues,
            value: summary.oracleExecutionFailedCaseCount,
            fieldPath: "summary.oracleExecutionFailedCaseCount"
        )
        appendNonNegativeIssue(
            &issues,
            value: summary.requiredRequirementCount,
            fieldPath: "summary.requiredRequirementCount"
        )
        appendNonNegativeIssue(
            &issues,
            value: summary.satisfiedRequirementCount,
            fieldPath: "summary.satisfiedRequirementCount"
        )
        appendNonNegativeIssue(
            &issues,
            value: summary.missingRequirementCount,
            fieldPath: "summary.missingRequirementCount"
        )
        appendNonNegativeIssue(
            &issues,
            value: summary.observedCoverageTagCount,
            fieldPath: "summary.observedCoverageTagCount"
        )
        appendNonNegativeIssue(
            &issues,
            value: summary.requiredCoverageTagCount,
            fieldPath: "summary.requiredCoverageTagCount"
        )
        appendNonNegativeIssue(
            &issues,
            value: summary.coveredRequiredCoverageTagCount,
            fieldPath: "summary.coveredRequiredCoverageTagCount"
        )
        if let reportAgeSeconds = summary.reportAgeSeconds, !reportAgeSeconds.isFinite {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_non_finite_report_age_seconds",
                fieldPath: "summary.reportAgeSeconds",
                message: "DRC corpus coverage audit reportAgeSeconds must be finite when present."
            ))
        }
        appendCountUpperBoundIssue(
            &issues,
            value: summary.matchedCaseCount,
            upperBound: summary.caseCount,
            fieldPath: "summary.matchedCaseCount",
            upperBoundFieldPath: "summary.caseCount"
        )
        appendCountUpperBoundIssue(
            &issues,
            value: summary.durationBudgetPassedCaseCount,
            upperBound: summary.caseCount,
            fieldPath: "summary.durationBudgetPassedCaseCount",
            upperBoundFieldPath: "summary.caseCount"
        )
        appendCountUpperBoundIssue(
            &issues,
            value: summary.oracleAgreementPassedCaseCount,
            upperBound: summary.oracleCaseCount,
            fieldPath: "summary.oracleAgreementPassedCaseCount",
            upperBoundFieldPath: "summary.oracleCaseCount"
        )
        appendCountUpperBoundIssue(
            &issues,
            value: summary.oracleReadinessBlockedCaseCount,
            upperBound: summary.oracleCaseCount,
            fieldPath: "summary.oracleReadinessBlockedCaseCount",
            upperBoundFieldPath: "summary.oracleCaseCount"
        )
        appendRequirementPartitionIssue(
            &issues, required: summary.requiredRequirementCount, satisfied: summary.satisfiedRequirementCount,
            missing: summary.missingRequirementCount, familyPath: nil
        )
        let expectedStatus: DRCCorpusCoverageAuditStatus = missingRequirements.isEmpty ? .satisfied : .incomplete
        if status != expectedStatus {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_status_mismatch",
                fieldPath: "status",
                message: "DRC coverage status must agree with the missing requirements."
            ))
        }
        let missingRequirementIDs = Set(missingRequirements.map(\.requirementID).filter { !$0.isEmpty })
        if summary.missingRequirementCount != missingRequirementIDs.count {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_missing_requirement_count_mismatch",
                fieldPath: "summary.missingRequirementCount",
                message: "DRC corpus coverage audit missingRequirementCount does not match unique missing requirements."
            ))
        }
        if summary.observedCoverageTagCount != observedCoverageTags.count {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_observed_tag_count_mismatch",
                fieldPath: "summary.observedCoverageTagCount",
                message: "DRC corpus coverage audit observedCoverageTagCount does not match observedCoverageTags."
            ))
        }
    }

    private func appendCoverageFamilyIssues(_ issues: inout [DRCCorpusCoverageAuditIntegrityIssue]) {
        var seenFamilyIDs: Set<String> = []
        for (index, family) in coverageFamilies.enumerated() {
            let prefix = "coverageFamilies[\(index)]"
            appendNonEmptyIssue(&issues, value: family.familyID, fieldPath: "\(prefix).familyID")
            if !family.familyID.isEmpty, !seenFamilyIDs.insert(family.familyID).inserted {
                issues.append(.issue(
                    code: "drc_corpus_coverage_audit_duplicate_family_id",
                    fieldPath: "\(prefix).familyID",
                    message: "DRC corpus coverage audit coverage family \(family.familyID) is duplicated."
                ))
            }
            appendNonNegativeIssue(&issues, value: family.observedCaseCount, fieldPath: "\(prefix).observedCaseCount")
            appendNonNegativeIssue(
                &issues,
                value: family.requiredRequirementCount,
                fieldPath: "\(prefix).requiredRequirementCount"
            )
            appendNonNegativeIssue(
                &issues,
                value: family.satisfiedRequirementCount,
                fieldPath: "\(prefix).satisfiedRequirementCount"
            )
            appendNonNegativeIssue(
                &issues,
                value: family.missingRequirementCount,
                fieldPath: "\(prefix).missingRequirementCount"
            )
            appendUnitRateIssue(&issues, value: family.coveragePassRate, fieldPath: "\(prefix).coveragePassRate")
            appendRequirementPartitionIssue(
                &issues, required: family.requiredRequirementCount, satisfied: family.satisfiedRequirementCount,
                missing: family.missingRequirementCount, familyPath: prefix
            )
            if summary.missingRequirementCount >= 0 {
                appendCountUpperBoundIssue(
                    &issues, value: family.missingRequirementCount, upperBound: summary.missingRequirementCount,
                    fieldPath: "\(prefix).missingRequirementCount", upperBoundFieldPath: "summary.missingRequirementCount"
                )
            }
            appendCoverageTagSetIssues(&issues, family: family, prefix: prefix)
        }
    }

    private func appendRequirementPartitionIssue(
        _ issues: inout [DRCCorpusCoverageAuditIntegrityIssue],
        required: Int, satisfied: Int, missing: Int, familyPath: String?
    ) {
        // Each negative input already has an individual issue.
        guard required >= 0, satisfied >= 0, missing >= 0 else { return }
        let (total, overflow) = satisfied.addingReportingOverflow(missing)
        guard overflow || total != required else { return }
        let excess = overflow || total > required
        let scope = familyPath == nil ? "" : "family_"
        let difference = excess ? "exceed_required" : "below_required"
        issues.append(.issue(
            code: "drc_corpus_coverage_audit_\(scope)requirement_counts_\(difference)",
            fieldPath: "\(familyPath ?? "summary").requiredRequirementCount",
            message: "Satisfied and missing requirement counts must add up to the required count."
        ))
    }

    private func appendCoverageTagSetIssues(
        _ issues: inout [DRCCorpusCoverageAuditIntegrityIssue],
        family: CoverageFamilySummary,
        prefix: String
    ) {
        let requiredTags = Set(family.requiredCoverageTags)
        let coveredTags = Set(family.coveredRequiredCoverageTags)
        let missingTags = Set(family.missingRequiredCoverageTags)
        for tag in coveredTags where !requiredTags.contains(tag) {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_covered_tag_not_required",
                fieldPath: "\(prefix).coveredRequiredCoverageTags",
                message: "DRC corpus coverage audit coverage family marks non-required tag \(tag) as covered."
            ))
        }
        for tag in missingTags where !requiredTags.contains(tag) {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_missing_tag_not_required",
                fieldPath: "\(prefix).missingRequiredCoverageTags",
                message: "DRC corpus coverage audit coverage family marks non-required tag \(tag) as missing."
            ))
        }
        for tag in coveredTags.intersection(missingTags) {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_tag_both_covered_and_missing",
                fieldPath: "\(prefix).coveredRequiredCoverageTags",
                message: "DRC corpus coverage audit coverage family marks tag \(tag) as both covered and missing."
            ))
        }
    }

    private func appendMissingRequirementIssues(_ issues: inout [DRCCorpusCoverageAuditIntegrityIssue]) {
        var seenRequirementIDs: Set<String> = []
        for (index, requirement) in missingRequirements.enumerated() {
            let prefix = "missingRequirements[\(index)]"
            appendNonEmptyIssue(&issues, value: requirement.requirementID, fieldPath: "\(prefix).requirementID")
            appendNonEmptyIssue(&issues, value: requirement.title, fieldPath: "\(prefix).title")
            appendNonEmptyIssue(&issues, value: requirement.reason, fieldPath: "\(prefix).reason")
            appendNonNegativeIssue(&issues, value: requirement.observedCaseCount, fieldPath: "\(prefix).observedCaseCount")
            appendNonNegativeIssue(&issues, value: requirement.requiredCaseCount, fieldPath: "\(prefix).requiredCaseCount")
            if !requirement.requirementID.isEmpty, !seenRequirementIDs.insert(requirement.requirementID).inserted {
                issues.append(.issue(
                    code: "drc_corpus_coverage_audit_duplicate_missing_requirement_id",
                    fieldPath: "\(prefix).requirementID",
                    message: "DRC corpus coverage audit missing requirement \(requirement.requirementID) is duplicated."
                ))
            }
        }
    }

    private func appendNonEmptyIssue(
        _ issues: inout [DRCCorpusCoverageAuditIntegrityIssue],
        value: String,
        fieldPath: String
    ) {
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_required_field_empty",
                fieldPath: fieldPath,
                message: "DRC corpus coverage audit field \(fieldPath) must not be empty."
            ))
        }
    }

    private func appendNonNegativeIssue(
        _ issues: inout [DRCCorpusCoverageAuditIntegrityIssue],
        value: Int,
        fieldPath: String
    ) {
        if value < 0 {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_negative_count",
                fieldPath: fieldPath,
                message: "DRC corpus coverage audit count \(fieldPath) cannot be negative."
            ))
        }
    }

    private func appendCountUpperBoundIssue(
        _ issues: inout [DRCCorpusCoverageAuditIntegrityIssue],
        value: Int,
        upperBound: Int,
        fieldPath: String,
        upperBoundFieldPath: String
    ) {
        if value > upperBound {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_count_exceeds_total",
                fieldPath: fieldPath,
                message: "DRC corpus coverage audit count \(fieldPath) exceeds \(upperBoundFieldPath)."
            ))
        }
    }

    private func appendUnitRateIssue(
        _ issues: inout [DRCCorpusCoverageAuditIntegrityIssue],
        value: Double,
        fieldPath: String
    ) {
        if value < 0 || value > 1 || !value.isFinite {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_invalid_unit_rate",
                fieldPath: fieldPath,
                message: "DRC corpus coverage audit rate \(fieldPath) must be finite and between 0 and 1."
            ))
        }
    }

    private func appendPathIssues(
        _ issues: inout [DRCCorpusCoverageAuditIntegrityIssue],
        path: String,
        fieldPath: String
    ) {
        if path.trimmingCharacters(in: .whitespacesAndNewlines) != path {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_path_has_whitespace",
                fieldPath: fieldPath,
                message: "DRC corpus coverage audit path \(path) contains leading or trailing whitespace."
            ))
        }
        if path.contains("://") {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_path_has_url_scheme",
                fieldPath: fieldPath,
                message: "DRC corpus coverage audit path \(path) contains a URL scheme."
            ))
        }
        if path.hasPrefix("~") {
            issues.append(.issue(
                code: "drc_corpus_coverage_audit_path_has_home_shortcut",
                fieldPath: fieldPath,
                message: "DRC corpus coverage audit path \(path) starts with a home-directory shortcut."
            ))
        }
    }
}
