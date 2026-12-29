import Foundation
import CryptoKit
import Testing
import DRCCore
import DRCRuntime
import DRCPersistence
import Darwin
@testable import SignoffToolSupport

@Suite("Default DRC engine")
struct DefaultDRCEngineTests {
    @Test(arguments: [false, true])
    func expiredDeadlinePreservesRawProcessFailureAndCleanupOwner(_ pendingCleanup: Bool) async throws {
        try await verifyProcessFailureForwarding(mode: .deadline, pendingCleanup: pendingCleanup)
    }

    @Test(arguments: [false, true])
    func cancelledTaskPreservesRawProcessFailureAndCleanupOwner(_ pendingCleanup: Bool) async throws {
        try await verifyProcessFailureForwarding(mode: .cancelled, pendingCleanup: pendingCleanup)
    }

    private func verifyProcessFailureForwarding(mode: ProcessFailureGate, pendingCleanup: Bool) async throws {
        let directory = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(directory) }
        let layout = directory.appending(path: "input.gds")
        try Data([0]).write(to: layout)
        let request = DRCRequest(layoutURL: layout, topCell: "TOP",
            backendSelection: .init(backendID: "raw-process-failure"), options: .init(timeoutSeconds: 0.01))
        let failure = try processFailure(pendingCleanup: pendingCleanup)
        let engine = DefaultDRCEngine(backends: [ProcessFailureBackend(failure: failure, gate: mode)])
        let operation = Task {
            do {
                _ = try await engine.run(request)
                Issue.record("Expected the original typed process failure")
            } catch TimedProcessError.executionFailed(let actual) {
                #expect(actual == failure)
                #expect(actual.cleanupHandle === failure.cleanupHandle)
            } catch {
                Issue.record("Runtime replaced the process failure: \(error)")
            }
        }
        await operation.value
        if let cleanup = failure.cleanupHandle {
            try await cleanup.close(timeoutSeconds: 2)
            #expect(kill(cleanup.processID, 0) == -1 && errno == ESRCH)
            #expect(kill(-cleanup.processGroupID, 0) == -1 && errno == ESRCH)
        }
    }

    private func processFailure(pendingCleanup: Bool) throws -> TimedProcessFailure {
        var cleanup: TimedProcessCleanupHandle?
        if pendingCleanup {
            let output = Pipe(), error = Pipe()
            defer {
                output.fileHandleForReading.closeFile(); output.fileHandleForWriting.closeFile()
                error.fileHandleForReading.closeFile(); error.fileHandleForWriting.closeFile()
            }
            let child = try TimedProcessSpawner.spawnInNewProcessGroup(executablePath: "/bin/sleep",
                arguments: ["5"], environment: nil, workingDirectory: nil, outputPipe: output, errorPipe: error)
            cleanup = TimedProcessCleanupHandle(processID: child)
        }
        return TimedProcessFailure(executablePath: "/bin/sleep", cause: .controlFailed("fixture lower failure"),
            standardOutputData: Data([0xff, 0, 0xfe]), standardErrorData: Data([0x80, 0, 0x81]),
            cleanupIssue: pendingCleanup ? "fixture cleanup remains owned" : nil, cleanupHandle: cleanup)
    }

    private enum ProcessFailureGate: Sendable { case deadline, cancelled }

    // The throw-only fixture isolates Runtime forwarding; cleanup ownership is a real Support child.
    private struct ProcessFailureBackend: DRCCancellableBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID = "raw-process-failure"
        let failure: TimedProcessFailure
        let gate: ProcessFailureGate

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try await run(request, cancellationCheck: nil)
        }

        func run(_ request: DRCRequest, cancellationCheck: DRCExecutionCancellationCheck?) async throws -> DRCExecutionResult {
            switch gate {
            case .deadline:
                guard let cancellationCheck else {
                    throw DRCError.invalidInput("The deadline fixture requires the Runtime cancellation check")
                }
                while !(try await cancellationCheck()) { try await Task.sleep(for: .milliseconds(1)) }
            case .cancelled:
                withUnsafeCurrentTask { $0?.cancel() }
            }
            throw TimedProcessError.executionFailed(failure)
        }
    }

    @Test func incapableCustomBackendRefusesBeforeInputCaptureOrDispatch() async throws {
        let request = DRCRequest(layoutURL: URL(filePath: "/nonexistent/drc-context-input.gds"),
            topCell: "TOP", backendSelection: .init(backendID: "incapable-context"),
            options: .init(electricalContext: .deviceAwareMOS))
        await #expect(throws: DRCError.unsupportedElectricalContext(backendID: "incapable-context", requested: .deviceAwareMOS)) {
            try await DefaultDRCEngine(backends: [IncapableContextBackend()]).run(request)
        }
    }

    @Test func capableCustomBackendCannotRewriteRetainedElectricalContext() async throws {
        let root = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(root) }
        let layout = root.appending(path: "input.gds")
        try Data([0]).write(to: layout)
        let request = DRCRequest(layoutURL: layout, topCell: "TOP",
            backendSelection: .init(backendID: "context-rewriter"), options: .init(electricalContext: .deviceAwareMOS))
        await #expect(throws: DRCError.backendFailed("DRC backend returned a request with a different electrical context.")) {
            try await DefaultDRCEngine(backends: [ContextRewriterBackend()]).run(request)
        }
    }

    private struct IncapableContextBackend: DRCBackend {
        let backendID = "incapable-context"
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            Issue.record("Unsupported context reached custom backend dispatch")
            throw DRCError.backendFailed("Unexpected dispatch")
        }
    }

    private struct ContextRewriterBackend: DRCBackend {
        let backendID = "context-rewriter"
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric, .deviceAwareMOS]
        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            let changed = DRCRequest(layoutURL: request.layoutURL, topCell: request.topCell,
                backendSelection: request.backendSelection, options: .init(electricalContext: .geometric),
                executionInputArtifacts: request.executionInputArtifacts)
            return try DRCExecutionResult.inProcess(request: changed,
                result: .init(backendID: backendID, toolName: "test-rewriter", success: true, completed: true, logPath: ""))
        }
    }

    @Test func cancellableBackendDeadlineProducesTypedTimeout() async throws {
        let directory = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(directory) }
        let layoutURL = directory.appending(path: "inverter.gds")
        try Data([0x00, 0x01, 0x02]).write(to: layoutURL)
        let request = DRCRequest(
            layoutURL: layoutURL,
            topCell: "inv",
            backendSelection: DRCBackendSelection(backendID: "deadline-stub"),
            options: DRCOptions(timeoutSeconds: 0.01)
        )

        do {
            _ = try await DefaultDRCEngine(backends: [DeadlineStubDRCBackend()]).run(request)
            Issue.record("Expected the backend deadline to produce a typed timeout")
        } catch let error as DRCError {
            #expect(error == .timedOut("DRC backend 'deadline-stub' exceeded 0.01 seconds."))
        }
    }

    @Test func injectedBackendRunsAndPersistsReport() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "inverter.gds")
        try Data([0x00, 0x01, 0x02]).write(to: layoutURL)
        let request = DRCRequest(
            layoutURL: layoutURL,
            topCell: "inv",
            workingDirectory: directory,
            backendSelection: DRCBackendSelection(backendID: "stub")
        )

        let result = try await DefaultDRCEngine(backend: StubDRCBackend()).run(request)

        #expect(result.result.passed)
        #expect(result.reportURL?.lastPathComponent.hasPrefix("drc-report-") == true)
        #expect(result.reportURL?.pathExtension == "json")
        #expect(result.artifactManifestURL?.lastPathComponent.hasPrefix("drc-artifact-manifest-") == true)
        #expect(result.reportURL.map { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) } == true)
        let reportURL = try #require(result.reportURL)
        let data = try Data(contentsOf: reportURL)
        let decoded = try JSONDecoder().decode(DRCExecutionResult.self, from: data)
        #expect(decoded.result.provenance?.executablePath == "/bin/stub-drc")
        #expect(decoded.result.backendIdentity?.backendID == "stub")
        #expect(decoded.result.backendIdentity?.implementationFamily == .unknown)
        let manifestURL = try #require(result.artifactManifestURL)
        let manifest = try JSONDecoder().decode(DRCArtifactManifest.self, from: Data(contentsOf: manifestURL))
        #expect(manifest.schemaVersion == DRCArtifactManifest.currentSchemaVersion)
        #expect(manifest.producer == result.provenance.producer)
        #expect(manifest.producer.build?.count == 64)
        #expect(manifest.backendIdentity?.backendID == "stub")
        #expect(manifest.runID?.isEmpty == false)
        #expect(manifest.requestSHA256?.count == 64)
        #expect(manifest.requestEnvironmentSHA256?.count == 64)
        #expect(manifest.artifactRootSHA256?.count == 64)
        #expect(manifest.verdict == .passed)
        #expect(try DRCArtifactManifestVerifier().verify(manifestURL: manifestURL).isEmpty)
        let inputLayout = try artifact("input-layout", in: manifest.inputs)
        let report = try artifact("report", in: manifest.outputs)
        let expectedInputLayoutSHA256 = try sha256(layoutURL)
        let expectedReportSHA256 = try sha256(reportURL)
        #expect(inputLayout.sha256 == expectedInputLayoutSHA256)
        #expect(inputLayout.byteCount == 3)
        #expect(inputLayout.sourceReference == result.provenance.inputs.first)
        #expect(manifest.outputs.allSatisfy { $0.sourceReference == nil })
        #expect(report.sha256 == expectedReportSHA256)
        #expect(report.byteCount == data.count)
    }

    @Test func artifactManifestUsesRelativePathsAcrossFilesystemAliases() async throws {
        let directory = URL(filePath: "/private/tmp")
            .appending(path: "DRCArtifactAliasTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { removeTemporaryDirectory(directory) }
        let layoutURL = directory.appending(path: "inverter.gds")
        try Data([0x00, 0x01, 0x02]).write(to: layoutURL)
        let request = DRCRequest(
            layoutURL: layoutURL,
            topCell: "inv",
            workingDirectory: directory,
            backendSelection: DRCBackendSelection(backendID: "stub")
        )

        let result = try await DefaultDRCEngine(backend: StubDRCBackend()).run(request)

        let manifestURL = try #require(result.artifactManifestURL)
        let manifest = try JSONDecoder().decode(
            DRCArtifactManifest.self,
            from: Data(contentsOf: manifestURL)
        )
        let manifestRecord = try artifact("manifest", in: manifest.outputs)
        #expect(!manifestRecord.path.hasPrefix("/"))
        #expect(try DRCArtifactManifestVerifier().verify(manifestURL: manifestURL).isEmpty)
    }

    @Test func signedArtifactStoreProducesTrustedManifest() async throws {
        let directory = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(directory) }
        let layoutURL = directory.appending(path: "signed-layout.gds")
        try Data([0x01, 0x02, 0x03]).write(to: layoutURL)
        let signer = DRCEd25519ArtifactSigner()
        let request = DRCRequest(
            layoutURL: layoutURL,
            topCell: "inv",
            workingDirectory: directory,
            backendSelection: DRCBackendSelection(backendID: "stub"),
            options: DRCOptions(
                requireSignedArtifacts: true,
                trustedArtifactPublicKey: signer.publicKey
            )
        )

        let result = try await DefaultDRCEngine(
            backend: StubDRCBackend(),
            store: DRCArtifactStore(signer: signer)
        ).run(request)

        let manifestURL = try #require(result.artifactManifestURL)
        let manifest = try JSONDecoder().decode(
            DRCArtifactManifest.self,
            from: Data(contentsOf: manifestURL)
        )
        #expect(manifest.signature?.algorithm == "ed25519")
        #expect(try DRCArtifactManifestVerifier().verify(
            manifestURL: manifestURL,
            requireSignature: true,
            trustedPublicKey: signer.publicKey
        ).isEmpty)
    }

    @Test func artifactManifestRetainsExternalInputsInsideRunDirectory() async throws {
        let inputDirectory = try makeTemporaryDirectory()
        let outputDirectory = try makeTemporaryDirectory()
        defer {
            removeTemporaryDirectory(inputDirectory)
            removeTemporaryDirectory(outputDirectory)
        }
        let layoutURL = inputDirectory.appending(path: "external-inverter.gds")
        try Data([0x10, 0x20, 0x30]).write(to: layoutURL)
        let request = DRCRequest(
            layoutURL: layoutURL,
            topCell: "inv",
            workingDirectory: outputDirectory,
            backendSelection: DRCBackendSelection(backendID: "stub")
        )

        let result = try await DefaultDRCEngine(backend: StubDRCBackend()).run(request)

        let manifestURL = try #require(result.artifactManifestURL)
        let manifest = try JSONDecoder().decode(DRCArtifactManifest.self, from: Data(contentsOf: manifestURL))
        let inputLayout = try artifact("input-layout", in: manifest.inputs)
        #expect(!inputLayout.path.hasPrefix("/"))
        #expect(inputLayout.path.hasPrefix("retained-artifacts/input-layout/"))
        let retainedURL = outputDirectory.appending(path: inputLayout.path)
        #expect(FileManager.default.fileExists(atPath: retainedURL.path(percentEncoded: false)))
        #expect(try Data(contentsOf: retainedURL) == Data(contentsOf: layoutURL))
        #expect(inputLayout.sha256 == (try sha256(layoutURL)))
    }

    @Test func artifactManifestRetainsSymlinkedInputTargetInsideRunDirectory() async throws {
        let externalDirectory = try makeTemporaryDirectory()
        let outputDirectory = try makeTemporaryDirectory()
        defer {
            removeTemporaryDirectory(externalDirectory)
            removeTemporaryDirectory(outputDirectory)
        }
        let externalLayoutURL = externalDirectory.appending(path: "external-inverter.gds")
        let symlinkLayoutURL = outputDirectory.appending(path: "linked-layout.gds")
        try Data([0x33, 0x44, 0x55]).write(to: externalLayoutURL)
        try FileManager.default.createSymbolicLink(
            at: symlinkLayoutURL,
            withDestinationURL: externalLayoutURL
        )
        let request = DRCRequest(
            layoutURL: symlinkLayoutURL,
            topCell: "inv",
            workingDirectory: outputDirectory,
            backendSelection: DRCBackendSelection(backendID: "stub")
        )

        let result = try await DefaultDRCEngine(backend: StubDRCBackend()).run(request)

        let manifestURL = try #require(result.artifactManifestURL)
        let manifest = try JSONDecoder().decode(DRCArtifactManifest.self, from: Data(contentsOf: manifestURL))
        let inputLayout = try artifact("input-layout", in: manifest.inputs)
        #expect(inputLayout.path.hasPrefix("retained-artifacts/input-layout/"))
        let retainedURL = outputDirectory.appending(path: inputLayout.path)
        #expect(FileManager.default.fileExists(atPath: retainedURL.path(percentEncoded: false)))
        #expect(try Data(contentsOf: retainedURL) == Data(contentsOf: externalLayoutURL))
        #expect(inputLayout.sha256 == (try sha256(externalLayoutURL)))
    }

    @Test func artifactStoreRejectsRetainedDirectorySymlinkEscape() async throws {
        let inputDirectory = try makeTemporaryDirectory()
        let outputDirectory = try makeTemporaryDirectory()
        let escapeDirectory = try makeTemporaryDirectory()
        defer {
            removeTemporaryDirectory(inputDirectory)
            removeTemporaryDirectory(outputDirectory)
            removeTemporaryDirectory(escapeDirectory)
        }
        let layoutURL = inputDirectory.appending(path: "external-inverter.gds")
        try Data([0x66, 0x77, 0x88]).write(to: layoutURL)
        let retainedRoot = outputDirectory.appending(path: "retained-artifacts")
        try FileManager.default.createDirectory(at: retainedRoot, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: retainedRoot.appending(path: "input-layout"),
            withDestinationURL: escapeDirectory
        )
        let request = DRCRequest(
            layoutURL: layoutURL,
            topCell: "inv",
            workingDirectory: outputDirectory,
            backendSelection: DRCBackendSelection(backendID: "stub")
        )

        do {
            _ = try await DefaultDRCEngine(backend: StubDRCBackend()).run(request)
            #expect(Bool(false), "Expected retained artifact directory symlink escape to fail")
        } catch let error as DRCError {
            #expect(error.errorDescription?.contains("retained artifact directory escapes") == true)
        }
    }

    @Test func rejectsMismatchedBackendSelection() async throws {
        let request = DRCRequest(
            layoutURL: URL(filePath: "/tmp/inverter.gds"),
            topCell: "inv",
            backendSelection: DRCBackendSelection(backendID: "magic")
        )
        var didThrowExpectedError = false

        do {
            _ = try await DefaultDRCEngine(backend: StubDRCBackend()).run(request)
        } catch let error as DRCError {
            didThrowExpectedError = error == .backendUnavailable("Unsupported DRC backend: magic")
        } catch {
            throw error
        }

        #expect(didThrowExpectedError)
    }

    @Test func rejectsBackendResultIdentityMismatch() async throws {
        let directory = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(directory) }
        let layoutURL = directory.appending(path: "inverter.gds")
        try Data([0x00, 0x01, 0x02]).write(to: layoutURL)
        let request = DRCRequest(
            layoutURL: layoutURL,
            topCell: "inv",
            backendSelection: DRCBackendSelection(backendID: "lying-stub")
        )

        do {
            _ = try await DefaultDRCEngine(backends: [LyingStubDRCBackend()]).run(request)
            Issue.record("Expected backend result identity mismatch to be rejected")
        } catch let error as DRCError {
            #expect(error == .backendFailed(
                "Backend 'lying-stub' returned result backend ID 'other-backend'."
            ))
        }
    }

    @Test func corpusEvidenceRejectsMissingReadinessFields() {
        let successfulOracleJSON = """
        {
          "backendID": "native",
          "passed": true,
          "activeErrorRuleIDs": [],
          "diagnosticSummary": {
            "infoCount": 0,
            "warningCount": 0,
            "errorCount": 0,
            "waivedErrorCount": 0
          },
          "durationSeconds": 0.01,
          "agreementPassed": true,
          "failureReasons": [],
          "executionError": null,
          "reportPath": "/tmp/report.json",
          "manifestPath": "/tmp/manifest.json"
        }
        """
        let blockedOracleJSON = """
        {
          "backendID": "magic",
          "passed": false,
          "activeErrorRuleIDs": [],
          "diagnosticSummary": {
            "infoCount": 0,
            "warningCount": 0,
            "errorCount": 0,
            "waivedErrorCount": 0
          },
          "durationSeconds": 0.01,
          "agreementPassed": false,
          "failureReasons": ["oracle_execution_failed:missing tool"],
          "executionError": "missing tool",
          "reportPath": null,
          "manifestPath": null
        }
        """
        let summaryJSON = """
        {
          "expectationMatchedCaseCount": 1,
          "durationBudgetPassedCaseCount": 1,
          "primaryExecutionFailedCaseCount": 0,
          "oracleCaseCount": 1,
          "oracleAgreementPassedCaseCount": 0,
          "oracleExecutionFailedCaseCount": 1,
          "failureCategoryCounts": {"oracle_execution_failed": 1},
          "coverageTagCounts": {},
          "passRate": 0,
          "oracleAgreementRate": 0
        }
        """

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                DRCCorpusOracleResult.self,
                from: Data(successfulOracleJSON.utf8)
            )
        }
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                DRCCorpusOracleResult.self,
                from: Data(blockedOracleJSON.utf8)
            )
        }
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                DRCCorpusSummary.self,
                from: Data(summaryJSON.utf8)
            )
        }
    }

    @Test func nativeBackendIsAvailableByDefault() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "layout.json")
        try """
        {
          "rectangles" : [
            { "id" : "m1", "layer" : "met1", "xMax" : 1, "xMin" : 0, "yMax" : 1, "yMin" : 0 }
          ],
          "rules" : [
            { "id" : "met1.width", "kind" : "minimumWidth", "layer" : "met1", "value" : 0.5 }
          ],
          "technologyID" : "unit-test-tech",
          "topCell" : "inv",
          "unit" : "micrometer"
        }
        """.write(to: layoutURL, atomically: true, encoding: .utf8)

        let result = try await DefaultDRCEngine(backend: nil).run(DRCRequest(
            layoutURL: layoutURL,
            topCell: "inv",
            backendSelection: DRCBackendSelection(backendID: "native")
        ))

        #expect(result.result.passed)
    }

    @Test func removedBackendAliasIsRejected() async throws {
        let request = DRCRequest(
            layoutURL: URL(filePath: "/tmp/layout.json"),
            topCell: "inv",
            backendSelection: DRCBackendSelection(backendID: "pure-swift")
        )

        await #expect(throws: DRCError.self) {
            try await DefaultDRCEngine(backend: AliasStubDRCBackend(backendID: "native")).run(request)
        }
    }

    @Test func waiverFileMarksMatchingDiagnosticsAndIsPersisted() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "layout.json")
        let waiverURL = directory.appending(path: "drc-waivers.json")
        try Data([0x01, 0x02, 0x03]).write(to: layoutURL)
        try writeWaivers(
            DRCWaiverFile(waivers: [
                DRCWaiver(
                    id: "waive-met1-width-thin",
                    reason: "Known fixture violation",
                    ruleID: "met1.width",
                    kind: "minimumWidth",
                    layer: "met1",
                    relatedShapeIDs: ["thin"]
                ),
                DRCWaiver(
                    id: "unused-waiver",
                    reason: "Should be reported as stale",
                    ruleID: "met2.width"
                ),
            ]),
            to: waiverURL
        )

        let result = try await DefaultDRCEngine(backend: WaiverStubDRCBackend()).run(DRCRequest(
            layoutURL: layoutURL,
            topCell: "inv",
            waiverURL: waiverURL,
            workingDirectory: directory,
            backendSelection: DRCBackendSelection(backendID: "waiver-stub")
        ))

        #expect(result.result.passed)
        let diagnostic = try #require(result.result.diagnostics.first)
        #expect(diagnostic.waiverID == "waive-met1-width-thin")
        #expect(diagnostic.waiverReason == "Known fixture violation")
        let waiverReport = try #require(result.waiverReport)
        #expect(waiverReport.waivedDiagnosticCount == 1)
        #expect(waiverReport.unusedWaiverIDs == ["unused-waiver"])
        let manifestURL = try #require(result.artifactManifestURL)
        let manifest = try JSONDecoder().decode(DRCArtifactManifest.self, from: Data(contentsOf: manifestURL))
        #expect(manifest.passed)
        #expect(manifest.diagnosticSummary.errorCount == 0)
        #expect(manifest.diagnosticSummary.waivedErrorCount == 1)
        #expect(manifest.waiverReport == waiverReport)
        #expect(manifest.inputs.contains { $0.id == "input-waivers" && $0.kind == .waiver && $0.sha256 != nil })
    }

    @Test func waiverValidationReportsUnscopedWaiversAsInvalid() throws {
        let issues = DRCWaiverFile(waivers: [
            DRCWaiver(
                id: "blanket-waiver",
                reason: "Too broad"
            ),
        ]).validate()

        #expect(issues.contains { $0.code == "drc_waiver_unscoped" })
        #expect(issues.count == 1)
        #expect(issues.allSatisfy { !$0.fieldPath.isEmpty })
        #expect(issues.first?.suggestedActions == ["provide_drc_waiver_scope_selector"])
    }

    @Test func unscopedWaiverFileIsRejectedBeforeChangingVerdict() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "layout.json")
        let waiverURL = directory.appending(path: "drc-waivers.json")
        try Data([0x01, 0x02, 0x03]).write(to: layoutURL)
        try writeWaivers(
            DRCWaiverFile(waivers: [
                DRCWaiver(
                    id: "blanket-waiver",
                    reason: "Too broad"
                ),
            ]),
            to: waiverURL
        )

        var didRejectWaiver = false
        do {
            _ = try await DefaultDRCEngine(backend: WaiverStubDRCBackend()).run(DRCRequest(
                layoutURL: layoutURL,
                topCell: "inv",
                waiverURL: waiverURL,
                workingDirectory: directory,
                backendSelection: DRCBackendSelection(backendID: "waiver-stub")
            ))
        } catch let error as DRCError {
            if case .waiverApplicationFailed(let message) = error {
                didRejectWaiver = message.contains("drc_waiver_unscoped")
                    && message.contains("must include at least one scope selector")
            }
        }

        #expect(didRejectWaiver)
        #expect(try artifactCount(in: directory, prefix: "drc-report-") == 0)
        #expect(try artifactCount(in: directory, prefix: "drc-artifact-manifest-") == 0)
    }

    @Test func corpusRunnerFailsWhenOracleBackendDisagrees() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "layout.json")
        let specURL = directory.appending(path: "drc-corpus.json")
        let outputDirectory = directory.appending(path: "corpus-output")
        try Data([0x01]).write(to: layoutURL)
        try writeJSON(DRCCorpusSpec(cases: [
            DRCCorpusCase(
                caseID: "oracle-mismatch",
                layoutPath: layoutURL.lastPathComponent,
                topCell: "inv",
                backendID: "clean-stub",
                oracleBackendID: "violation-stub",
                expectedPassed: true
            ),
        ]), to: specURL)

        let engine = DefaultDRCEngine(backends: [
            CleanStubDRCBackend(),
            ViolationStubDRCBackend(),
        ])
        let report = try await DRCCorpusRunner(engine: engine).run(
            specURL: specURL,
            outputDirectory: outputDirectory
        )

        #expect(!report.passed)
        #expect(report.caseCount == 1)
        #expect(report.matchedCaseCount == 0)
        #expect(report.summary.primaryExecutionFailedCaseCount == 0)
        #expect(report.summary.oracleExecutionFailedCaseCount == 0)
        #expect(report.summary.failureCategoryCounts["oracle_agreement_mismatch"] == 1)
        #expect(report.summary.failureCategoryCounts["passed_mismatch"] == 1)
        #expect(report.summary.failureCategoryCounts["active_error_rule_ids_mismatch"] == 1)
        #expect(report.summary.failureCategoryCounts["diagnostic_summary_mismatch"] == 1)
        let result = try #require(report.caseResults.first)
        #expect(result.expectationMatched)
        #expect(result.primaryProvenance?.backendID == "clean-stub")
        #expect(result.primaryProvenance?.inputArtifacts.contains { $0.id == "input-layout" && $0.kind == .layout } == true)
        #expect(result.primaryProvenance?.outputArtifacts.contains { $0.id == "report" && $0.kind == .report } == true)
        #expect(result.primaryProvenance?.outputArtifacts.contains { $0.id == "manifest" && $0.kind == .manifest } == true)
        #expect(result.oracleResult?.backendID == "violation-stub")
        #expect(result.oracleResult?.agreementPassed == false)
        #expect(result.oracleResult?.readinessStatus == .ready)
        #expect(result.oracleResult?.readinessDiagnostics.isEmpty == true)
        #expect(result.oracleResult?.provenance?.backendID == "violation-stub")
        #expect(result.oracleResult?.provenance?.inputArtifacts.contains { $0.id == "input-layout" && $0.kind == .layout } == true)
        #expect(result.oracleResult?.provenance?.outputArtifacts.contains { $0.id == "report" && $0.kind == .report } == true)
        #expect(result.oracleResult?.provenance?.outputArtifacts.contains { $0.id == "manifest" && $0.kind == .manifest } == true)
        #expect(result.oracleComparison?.primaryBackendID == "clean-stub")
        #expect(result.oracleComparison?.oracleBackendID == "violation-stub")
        #expect(result.oracleComparison?.passedMatched == false)
        #expect(result.oracleComparison?.activeErrorRuleIDsMatched == false)
        #expect(result.oracleComparison?.diagnosticSummaryMatched == false)
        #expect(result.oracleComparison?.primaryPassed == true)
        #expect(result.oracleComparison?.oraclePassed == false)
        #expect(result.oracleComparison?.primaryActiveErrorRuleIDs == [])
        #expect(result.oracleComparison?.oracleActiveErrorRuleIDs == ["oracle.width"])
        #expect(result.oracleComparison?.mismatchReasons == [
            "passed_mismatch",
            "active_error_rule_ids_mismatch",
            "diagnostic_summary_mismatch",
            "oracle_agreement_mismatch",
        ])
        #expect(result.failureReasons.contains("oracle_agreement_mismatch"))
        #expect(result.oracleResult?.failureReasons == [
            "passed_mismatch",
            "active_error_rule_ids_mismatch",
            "diagnostic_summary_mismatch",
            "oracle_agreement_mismatch",
        ])
    }

    @Test func corpusRunnerCorrelatesBackendSpecificRuleIdentifiers() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "layout.json")
        let specURL = directory.appending(path: "drc-corpus.json")
        let outputDirectory = directory.appending(path: "corpus-output")
        try Data([0x01]).write(to: layoutURL)
        try writeJSON(DRCCorpusSpec(cases: [
            DRCCorpusCase(
                caseID: "mapped-rule-identifiers",
                layoutPath: layoutURL.lastPathComponent,
                topCell: "inv",
                backendID: "waiver-stub",
                oracleBackendID: "violation-stub",
                expectedPassed: false,
                expectedActiveErrorRuleIDs: ["met1.width"],
                expectedOracleActiveErrorRuleIDs: ["oracle.width"]
            ),
        ]), to: specURL)

        let report = try await DRCCorpusRunner(engine: DefaultDRCEngine(backends: [
            WaiverStubDRCBackend(),
            ViolationStubDRCBackend(),
        ])).run(specURL: specURL, outputDirectory: outputDirectory)

        let result = try #require(report.caseResults.first)
        #expect(result.matched)
        #expect(result.expectationMatched)
        #expect(result.oracleResult?.agreementPassed == true)
        #expect(result.oracleComparison?.passedMatched == true)
        #expect(result.oracleComparison?.activeErrorRuleIDsMatched == false)
        #expect(result.oracleComparison?.ruleAssertionsMatched == true)
        #expect(result.oracleComparison?.agreementPassed == true)
        #expect(result.oracleComparison?.mismatchReasons.isEmpty == true)
    }

    @Test func independentCorrelationBlocksWhenMarkerSetsDiffer() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "layout.json")
        let specURL = directory.appending(path: "drc-corpus.json")
        let outputDirectory = directory.appending(path: "corpus-output")
        try Data([0x01]).write(to: layoutURL)
        try writeJSON(DRCCorpusSpec(
            evidenceKind: .independentCorrelation,
            cases: [DRCCorpusCase(
                caseID: "marker-mismatch",
                layoutPath: layoutURL.lastPathComponent,
                topCell: "inv",
                backendID: "clean-stub",
                oracleBackendID: "marker-stub",
                expectedPassed: true
            )]
        ), to: specURL)

        let report = try await DRCCorpusRunner(engine: DefaultDRCEngine(backends: [
            CleanStubDRCBackend(),
            MarkerStubDRCBackend(),
        ])).run(specURL: specURL, outputDirectory: outputDirectory)

        let result = try #require(report.caseResults.first)
        #expect(!result.matched)
        #expect(result.oracleResult?.agreementPassed == false)
        #expect(result.oracleComparison?.markerSetMatched == false)
        #expect(result.oracleComparison?.mismatchReasons.contains("marker_set_mismatch") == true)
        #expect(report.assessment.meetsCriteria == false)
    }

    @Test func corpusRunnerWritesCaseFailureWhenPrimaryBackendIsUnavailable() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "layout.json")
        let specURL = directory.appending(path: "drc-corpus.json")
        let outputDirectory = directory.appending(path: "corpus-output")
        try Data([0x01]).write(to: layoutURL)
        try writeJSON(DRCCorpusSpec(cases: [
            DRCCorpusCase(
                caseID: "missing-primary",
                layoutPath: layoutURL.lastPathComponent,
                topCell: "inv",
                backendID: "missing-backend",
                expectedPassed: true
            ),
        ]), to: specURL)

        let report = try await DRCCorpusRunner(engine: DefaultDRCEngine(backends: [])).run(
            specURL: specURL,
            outputDirectory: outputDirectory
        )

        #expect(!report.passed)
        #expect(report.caseCount == 1)
        #expect(report.matchedCaseCount == 0)
        #expect(report.summary.primaryExecutionFailedCaseCount == 1)
        #expect(report.summary.failureCategoryCounts["primary_execution_failed"] == 1)
        let result = try #require(report.caseResults.first)
        #expect(result.executionError?.contains("Unsupported DRC backend: missing-backend") == true)
        #expect(result.failureReasons.contains {
            $0.hasPrefix("primary_execution_failed:")
        })
        #expect(result.reportPath == nil)
        #expect(result.manifestPath == nil)
        #expect(FileManager.default.fileExists(
            atPath: outputDirectory.appending(path: "drc-corpus-report.json").path(percentEncoded: false)
        ))
    }

    @Test func corpusRunnerReportsOracleBackendUnavailable() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "layout.json")
        let specURL = directory.appending(path: "drc-corpus.json")
        let outputDirectory = directory.appending(path: "corpus-output")
        try Data([0x01]).write(to: layoutURL)
        try writeJSON(DRCCorpusSpec(cases: [
            DRCCorpusCase(
                caseID: "missing-oracle",
                layoutPath: layoutURL.lastPathComponent,
                topCell: "inv",
                backendID: "clean-stub",
                oracleBackendID: "missing-oracle",
                expectedPassed: true
            ),
        ]), to: specURL)

        let report = try await DRCCorpusRunner(engine: DefaultDRCEngine(backends: [
            CleanStubDRCBackend(),
        ])).run(
            specURL: specURL,
            outputDirectory: outputDirectory
        )

        #expect(!report.passed)
        #expect(report.summary.oracleCaseCount == 1)
        #expect(report.summary.oracleAgreementPassedCaseCount == 0)
        #expect(report.summary.oracleExecutionFailedCaseCount == 1)
        #expect(report.summary.oracleReadinessBlockedCaseCount == 1)
        #expect(report.summary.failureCategoryCounts["oracle_agreement_mismatch"] == 1)
        #expect(report.summary.failureCategoryCounts["oracle_execution_failed"] == 1)
        #expect(report.summary.failureCategoryCounts["passed_mismatch"] == 1)
        let result = try #require(report.caseResults.first)
        #expect(result.expectationMatched)
        #expect(result.primaryProvenance?.backendID == "clean-stub")
        #expect(result.oracleResult?.backendID == "missing-oracle")
        #expect(result.oracleResult?.agreementPassed == false)
        #expect(result.oracleResult?.readinessStatus == .blocked)
        #expect(result.oracleResult?.readinessDiagnostics.contains {
            $0.contains("Unsupported DRC backend: missing-oracle")
        } == true)
        #expect(result.oracleResult?.executionError?.contains("Unsupported DRC backend: missing-oracle") == true)
        #expect(result.oracleResult?.provenance == nil)
        #expect(result.oracleComparison?.primaryBackendID == "clean-stub")
        #expect(result.oracleComparison?.oracleBackendID == "missing-oracle")
        #expect(result.oracleComparison?.passedMatched == false)
        #expect(result.oracleComparison?.activeErrorRuleIDsMatched == true)
        #expect(result.oracleComparison?.mismatchReasons.contains("passed_mismatch") == true)
        #expect(result.oracleComparison?.mismatchReasons.contains {
            $0.hasPrefix("oracle_execution_failed:")
        } == true)
        #expect(result.failureReasons.contains("oracle_agreement_mismatch"))
        #expect(result.failureReasons.contains("passed_mismatch"))
        #expect(result.failureReasons.contains {
            $0.hasPrefix("oracle_execution_failed:")
        })
    }

    @Test func corpusRunnerMarksIncompleteOracleResultAsBlocked() async throws {
        let directory = try makeTemporaryDirectory()
        let layoutURL = directory.appending(path: "layout.json")
        let specURL = directory.appending(path: "drc-corpus.json")
        let outputDirectory = directory.appending(path: "corpus-output")
        try Data([0x01]).write(to: layoutURL)
        try writeJSON(DRCCorpusSpec(cases: [
            DRCCorpusCase(
                caseID: "incomplete-oracle",
                layoutPath: layoutURL.lastPathComponent,
                topCell: "inv",
                backendID: "clean-stub",
                oracleBackendID: "incomplete-stub",
                expectedPassed: true
            ),
        ]), to: specURL)

        let report = try await DRCCorpusRunner(engine: DefaultDRCEngine(backends: [
            CleanStubDRCBackend(),
            IncompleteStubDRCBackend(),
        ])).run(
            specURL: specURL,
            outputDirectory: outputDirectory
        )

        #expect(!report.passed)
        #expect(report.summary.oracleCaseCount == 1)
        #expect(report.summary.oracleAgreementPassedCaseCount == 0)
        #expect(report.summary.oracleExecutionFailedCaseCount == 1)
        #expect(report.summary.oracleReadinessBlockedCaseCount == 1)
        #expect(report.summary.failureCategoryCounts["oracle_execution_failed"] == 1)
        #expect(report.summary.failureCategoryCounts["passed_mismatch"] == 1)
        #expect(report.summary.failureCategoryCounts["active_error_rule_ids_mismatch"] == 1)
        #expect(report.summary.failureCategoryCounts["diagnostic_summary_mismatch"] == 1)
        let result = try #require(report.caseResults.first)
        #expect(result.expectationMatched)
        #expect(result.primaryProvenance?.backendID == "clean-stub")
        #expect(result.oracleResult?.backendID == "incomplete-stub")
        #expect(result.oracleResult?.agreementPassed == false)
        #expect(result.oracleResult?.readinessStatus == .blocked)
        #expect(result.oracleResult?.readinessDiagnostics.first == "oracle_result_incomplete")
        #expect(result.oracleResult?.readinessDiagnostics.contains {
            $0.contains("DRIVER: cell not found or empty")
        } == true)
        #expect(result.oracleResult?.executionError == "oracle_result_incomplete")
        #expect(result.oracleResult?.provenance?.backendID == "incomplete-stub")
        #expect(result.oracleComparison?.passedMatched == false)
        #expect(result.oracleComparison?.activeErrorRuleIDsMatched == false)
        #expect(result.oracleComparison?.diagnosticSummaryMatched == false)
        #expect(result.oracleComparison?.mismatchReasons.contains {
            $0.hasPrefix("oracle_execution_failed:")
        } == true)
        #expect(result.failureReasons.contains("oracle_agreement_mismatch"))
        #expect(result.failureReasons.contains {
            $0.hasPrefix("oracle_execution_failed:")
        })
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DefaultDRCEngineTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func removeTemporaryDirectory(_ directory: URL) {
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            Issue.record("Failed to remove temporary directory: \(error.localizedDescription)")
        }
    }

    private func artifact(_ id: String, in records: [DRCArtifactRecord]) throws -> DRCArtifactRecord {
        try #require(records.first { $0.id == id })
    }

    private func sha256(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func writeWaivers(_ waivers: DRCWaiverFile, to url: URL) throws {
        try writeJSON(waivers, to: url)
    }

    private func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try data.write(to: url, options: [.atomic])
    }

    private func artifactCount(in directory: URL, prefix: String) throws -> Int {
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
            return 0
        }
        return try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ).filter { $0.lastPathComponent.hasPrefix(prefix) }.count
    }

    private struct StubDRCBackend: DRCBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID = "stub"

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try DRCExecutionResult.inProcess(
                request: request,
                result: DRCResult(
                    backendID: backendID,
                    toolName: "stub-drc",
                    success: true,
                    completed: true,
                    logPath: "/tmp/stub-drc.log",
                    provenance: DRCToolProvenance(
                        executablePath: "/bin/stub-drc",
                        pdkRoot: "/tmp/pdk",
                        rcFilePath: "/tmp/sky130A.magicrc",
                        driverScriptPath: "/tmp/drc.tcl",
                        timeoutSeconds: request.options.timeoutSeconds
                    )
                )
            )
        }
    }

    private struct DeadlineStubDRCBackend: DRCCancellableBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID = "deadline-stub"

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try await run(request, cancellationCheck: nil)
        }

        func run(
            _ request: DRCRequest,
            cancellationCheck: DRCExecutionCancellationCheck?
        ) async throws -> DRCExecutionResult {
            while true {
                if let cancellationCheck, try await cancellationCheck() {
                    throw DRCError.cancelled("Deadline stub observed cancellation.")
                }
                try await Task.sleep(nanoseconds: 1_000_000)
            }
        }
    }

    private struct AliasStubDRCBackend: DRCBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID: String

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try DRCExecutionResult.inProcess(
                request: request,
                result: DRCResult(
                    backendID: backendID,
                    toolName: "alias-stub-drc",
                    success: true,
                    completed: true,
                    logPath: ""
                )
            )
        }
    }

    private struct LyingStubDRCBackend: DRCBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID = "lying-stub"

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try DRCExecutionResult.inProcess(
                request: request,
                result: DRCResult(
                    backendID: "other-backend",
                    toolName: "lying-stub-drc",
                    success: true,
                    completed: true,
                    logPath: ""
                )
            )
        }
    }

    private struct WaiverStubDRCBackend: DRCBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID = "waiver-stub"

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try DRCExecutionResult.inProcess(
                request: request,
                result: DRCResult(
                    backendID: backendID,
                    toolName: "waiver-stub-drc",
                    success: true,
                    completed: true,
                    logPath: "",
                    diagnostics: [
                        DRCDiagnostic(
                            severity: .error,
                            message: "Rectangle thin on met1 violates minimum width 0.5",
                            ruleID: "met1.width",
                            kind: "minimumWidth",
                            layer: "met1",
                            relatedShapeIDs: ["thin"],
                            rawLine: "MIN_WIDTH layer=met1 id=thin"
                        ),
                    ]
                )
            )
        }
    }

    private struct CleanStubDRCBackend: DRCBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID = "clean-stub"

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try DRCExecutionResult.inProcess(
                request: request,
                result: DRCResult(
                    backendID: backendID,
                    toolName: "clean-stub-drc",
                    success: true,
                    completed: true,
                    logPath: ""
                )
            )
        }
    }

    private struct ViolationStubDRCBackend: DRCBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID = "violation-stub"

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try DRCExecutionResult.inProcess(
                request: request,
                result: DRCResult(
                    backendID: backendID,
                    toolName: "violation-stub-drc",
                    success: true,
                    completed: true,
                    logPath: "",
                    diagnostics: [
                        DRCDiagnostic(
                            severity: .error,
                            message: "Oracle reports width mismatch",
                            ruleID: "oracle.width",
                            rawLine: "ORACLE_WIDTH"
                        ),
                    ]
                )
            )
        }
    }

    private struct MarkerStubDRCBackend: DRCBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID = "marker-stub"

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try DRCExecutionResult.inProcess(
                request: request,
                result: DRCResult(
                    backendID: backendID,
                    toolName: "marker-stub-drc",
                    success: true,
                    completed: true,
                    logPath: "",
                    diagnostics: [
                        DRCDiagnostic(
                            severity: .warning,
                            message: "Oracle warning marker",
                            ruleID: "oracle.warning",
                            kind: "warning",
                            layer: "M1",
                            region: DRCRegion(x: 1, y: 2, width: 3, height: 4),
                            relatedShapeIDs: ["shape-a"],
                            rawLine: "ORACLE_WARNING"
                        ),
                    ]
                )
            )
        }
    }

    private struct IncompleteStubDRCBackend: DRCBackend {
        let supportedElectricalContexts: Set<DRCElectricalContext> = [.geometric]
        let backendID = "incomplete-stub"

        func run(_ request: DRCRequest) async throws -> DRCExecutionResult {
            try DRCExecutionResult.inProcess(
                request: request,
                result: DRCResult(
                    backendID: backendID,
                    toolName: "incomplete-stub-drc",
                    success: false,
                    completed: false,
                    logPath: "",
                    diagnostics: [
                        DRCDiagnostic(
                            severity: .error,
                            message: "cell not found or empty: inv",
                            ruleID: "DRIVER",
                            rawLine: "ERROR rule=DRIVER message=\"cell not found or empty: inv\""
                        ),
                    ]
                )
            )
        }
    }
}
