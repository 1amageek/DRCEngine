import DRCCLICore
import DRCCore
import Foundation
import Testing

/// Checks that DRCEngine returns facts and input corrections, never proposals.
@Suite("DRC tool boundary", .serialized)
struct DRCToolBoundaryTests {
    private static let removedKeys: Set<String> = [
        "suggestedFix", "suggestedFixes", "repairHintGeometry", "repairHints", "hints",
        "decisionHints", "nextStep", "nextSteps", "priority",
    ]

    private let support = DRCCLIOptionsTests()

    @Test func ruleViolationsOfEveryCorpusFamilyReportFactsWithoutProposals() async throws {
        let root = try support.makeTemporaryDirectory()
        defer { support.removeTemporaryDirectory(root) }
        let output = root.appending(path: "corpus")
        let run = await DRCCLI.invoke(arguments: [
            "--corpus", path(support.fixtureCorpusSpecURL("drc-corpus.json")), "--out", path(output), "--json",
        ])
        #expect(run.exitCode == 0)

        var violatedKinds: Set<String> = []
        var reportCount = 0
        for file in try jsonFiles(in: output) {
            let data = try Data(contentsOf: file)
            let keys = try objectKeys(in: data)
            #expect(keys.isDisjoint(with: Self.removedKeys), "\(file.lastPathComponent)")
            guard file.lastPathComponent.hasPrefix("drc-report-") else { continue }
            reportCount += 1
            #expect(!keys.contains("suggestedActions"))
            let execution = try JSONDecoder().decode(DRCExecutionResult.self, from: data)
            for diagnostic in execution.result.diagnostics where diagnostic.severity == .error {
                violatedKinds.insert(try #require(diagnostic.kind))
                #expect(diagnostic.ruleID != nil)
                #expect(diagnostic.measured != nil)
                #expect(diagnostic.required != nil)
                #expect(diagnostic.region != nil)
            }
            let summary = await DRCCLI.invoke(arguments: ["--summarize-report", path(file), "--json"])
            let summaryKeys = try objectKeys(in: Data(summary.standardOutput.utf8))
            #expect(summaryKeys.contains("violationBuckets"))
            #expect(summaryKeys.isDisjoint(with: Self.removedKeys.union(["suggestedActions"])))
        }
        #expect(reportCount == 40)
        #expect(violatedKinds.isSuperset(of: [
            "manufacturingGrid", "minimumWidth", "maximumWidth", "forbiddenLayer", "minimumArea",
            "maximumDensity", "minimumDensity", "maximumAntennaRatio", "minimumCut", "minimumNotch",
            "minimumEnclosedArea", "minimumSpacing", "minimumEnclosure", "minimumExtension",
            "forbiddenOverlap", "exactOverlap", "differentNetOverlap",
        ]))
    }

    @Test func blockedOracleEvidenceAndAuditReportFactsWithoutProposals() async throws {
        let root = try support.makeTemporaryDirectory()
        defer { support.removeTemporaryDirectory(root) }
        let output = root.appending(path: "corpus")
        let run = await DRCCLI.invoke(arguments: [
            "--corpus", path(support.fixtureExternalOracleSpecURL("drc-cut-count-magic-readiness-corpus.json")),
            "--out", path(output), "--oracle-backend", "missing-magic-oracle", "--json",
        ])
        #expect(run.exitCode == 2)
        let report = output.appending(path: "drc-corpus-report.json")

        let packetURL = root.appending(path: "packet.json")
        let packetRun = await DRCCLI.invoke(arguments: [
            "--evidence-packet-from-corpus-report", path(report), "--out", path(packetURL),
        ])
        #expect(!packetRun.standardOutput.contains("decision_hints"))
        let packetData = try Data(contentsOf: packetURL)
        let packet = try JSONDecoder().decode(DRCEvidencePacket.self, from: packetData)
        #expect(packet.schemaVersion == 2)
        #expect(packet.validateIntegrity().isEmpty)
        #expect(packet.diagnostics.contains { $0.category == "oracle_readiness" })
        #expect(packet.diagnostics.allSatisfy { $0.suggestedActions.isEmpty })
        #expect(packet.readiness.contains { $0.status == .blocked })
        #expect(try objectKeys(in: packetData).isDisjoint(with: Self.removedKeys))

        let auditURL = root.appending(path: "audit.json")
        _ = await DRCCLI.invoke(arguments: ["--audit-corpus-coverage", path(report), "--out", path(auditURL)])
        let auditData = try Data(contentsOf: auditURL)
        let audit = try JSONDecoder().decode(DRCCorpusCoverageAudit.self, from: auditData)
        #expect(audit.schemaVersion == 2)
        #expect(audit.status == .incomplete)
        #expect(audit.missingRequirements.contains { !$0.missingCoverageTags.isEmpty })
        #expect(audit.missingRequirements.contains { $0.requirementID == "oracle-readiness" })
        #expect(try objectKeys(in: auditData).isDisjoint(with: Self.removedKeys.union(["suggestedActions"])))
    }

    @Test func defectiveWaiverNamesExactlyOneCorrection() async throws {
        let root = try support.makeTemporaryDirectory()
        defer { support.removeTemporaryDirectory(root) }
        let waiverFile = DRCWaiverFile(waivers: [
            DRCWaiver(id: "waive", reason: "Known", ruleID: "met1.width"),
            DRCWaiver(id: "waive", reason: "Known", ruleID: "met1.width"),
            DRCWaiver(id: "", reason: "Known", ruleID: "met1.width"),
            DRCWaiver(id: "silent", reason: "", ruleID: "met1.width"),
            DRCWaiver(id: "blanket", reason: "Known"),
            DRCWaiver(id: "blank", reason: "Known", ruleID: " "),
        ])
        let issues = waiverFile.validate()
        #expect(issues.allSatisfy { $0.suggestedActions.count == 1 })
        #expect(Set(issues.flatMap(\.suggestedActions)).isSuperset(of: [
            "assign_stable_drc_waiver_id", "deduplicate_drc_waiver_ids", "document_drc_waiver_reason",
            "provide_drc_waiver_scope_selector", "remove_empty_drc_waiver_selector",
        ]))

        let waivers = root.appending(path: "waivers.json")
        try support.writeJSON(waiverFile, to: waivers)
        let run = await DRCCLI.invoke(arguments: [
            "--layout", path(support.fixtureCorpusSpecURL("width-violation.json")), "--top-cell", "inv",
            "--backend", "native", "--waivers", path(waivers), "--out", path(root.appending(path: "run")),
        ])
        #expect(run.exitCode == 1)
        #expect(run.standardError.contains("drc_waiver_unscoped"))
    }

    @Test func removedRepairHintOptionFailsAsUnknown() async {
        let run = await DRCCLI.invoke(arguments: ["--repair-hints-from-report", "/tmp/drc-report.json", "--json"])

        #expect(run.exitCode == 1)
        #expect(run.standardOutput.isEmpty)
        #expect(run.standardError.contains("Unknown argument: --repair-hints-from-report"))
    }

    @Test func operationCatalogListsOnlyExecutableOperations() async throws {
        let run = await DRCCLI.invoke(arguments: ["--action-domain", "--json"])
        let catalog = try JSONDecoder().decode(DRCActionDomainSnapshot.self, from: Data(run.standardOutput.utf8))

        #expect(catalog.operations.map(\.operationID) == [
            "drc.run-native",
            "drc.inspect-foundry-deck-semantics",
            "drc.import-foundry-rule-seed",
            "drc.assess-native-antenna",
            "drc.assess-corpus",
            "drc.audit-corpus-coverage",
            "drc.export-corpus-observations",
            "drc.export-evidence-packet",
        ])
        let capabilities = await DRCCLI.invoke(arguments: ["--capabilities", "--json"])
        #expect(capabilities.exitCode == 0)
        #expect(!capabilities.standardOutput.localizedCaseInsensitiveContains("repair"))
        #expect(!capabilities.standardOutput.localizedCaseInsensitiveContains("suggested"))
    }

    @Test func supersededCoveragePolicySchemaIsRefused() {
        let policy = Data("""
        {"schemaVersion":2,"policyID":"old","requirements":[{"requirementID":"width","title":"Width",
        "requiredCoverageTags":["drc.width"],"minimumCaseCount":1,"suggestedActions":["add_width_case"]}]}
        """.utf8)
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(DRCCorpusCoverageAuditPolicy.self, from: policy)
        }
    }

    private func path(_ url: URL) -> String {
        url.path(percentEncoded: false)
    }

    private func jsonFiles(in directory: URL) throws -> [URL] {
        let enumerator = try #require(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil))
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "json" }
    }

    /// Returns every object key at any depth of a JSON document.
    private func objectKeys(in data: Data) throws -> Set<String> {
        var pending: [Any] = [try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)]
        var keys: Set<String> = []
        while let value = pending.popLast() {
            if let object = value as? [String: Any] {
                keys.formUnion(object.keys)
                pending.append(contentsOf: object.values)
            } else if let array = value as? [Any] {
                pending.append(contentsOf: array)
            }
        }
        return keys
    }
}
