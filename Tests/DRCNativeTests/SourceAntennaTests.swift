import Testing
@testable import DRCNative

@Suite("Source-bound native antenna geometry and laws", .timeLimit(.minutes(1)))
struct SourceAntennaTests {
    typealias Input = NativeSourceAntennaInput
    private func rectangle(_ id: String, _ x: Int64, _ y: Int64, _ right: Int64, _ top: Int64,
                           layer: String = "m1", net: String = "n") -> Input.Rectangle {
        .init(id: id, layerID: layer, netID: net, minX: x, minY: y, maxX: right, maxY: top)
    }
    private func terminal(_ id: String = "g", ports: [String] = ["a"], gate: Double? = 1, diffusion: Double = 0) -> Input.Terminal {
        .init(id: id, netID: "n", portRecordIDs: ports, gateAreaSquareMicrons: gate, diffusionAreaSquareMicrons: diffusion)
    }
    private func input(_ rectangles: [Input.Rectangle], terminals: [Input.Terminal]? = nil,
                       basis: Input.Rule.Basis = .surface, limit: Input.RatioLimit = .scalar(100), thickness: Double? = nil) -> Input {
        .init(unitsPerMicron: 1, layers: [.init(id: "m1", kind: .routing)], rectangles: rectangles,
              terminals: terminals ?? [terminal()], targetNetIDs: ["n"],
              rules: [.init(id: "r", layerID: "m1", basis: basis, thicknessMicrons: thickness, limit: limit)])
    }
    private func budget(work: Int = 1_000_000, storage: Int = 1_000_000) throws -> NativeSourceAntennaBudget {
        try .init(limits: .init(maximumInputRecords: 1000, maximumResults: 1000, maximumWork: work, maximumStorageEntries: storage))
    }
    private func evaluate(_ input: Input) throws -> NativeSourceAntennaResult {
        var remaining = try budget()
        return try NativeSourceAntennaEvaluator().evaluate(input, budget: &remaining, isCancelled: { false })
    }

    @Test func exactLShapeUnionAndSidewall() throws {
        let shapes = [rectangle("a", 0, 0, 3, 1), rectangle("b", 0, 0, 1, 3), rectangle("duplicate", 0, 0, 3, 1)]
        let area = try #require(evaluate(input(shapes, limit: .scalar(4))).measurements.first)
        #expect(area.unionAreaDBU2 == 5 && area.unionPerimeterDBU == 12)
        #expect(area.ratio == 5 && !area.passed)
        let side = try #require(evaluate(input(shapes, basis: .sidewall, limit: .scalar(3), thickness: 0.25)).measurements.first)
        #expect(side.numeratorSquareMicrons == 3 && side.passed)
    }

    @Test func holeBoundaryAndUnitConversion() throws {
        let shapes = [rectangle("a", 0, 0, 3, 1), rectangle("b", 0, 2, 3, 3),
                      rectangle("c", 0, 1, 1, 2), rectangle("d", 2, 1, 3, 2)]
        let base = input(shapes)
        let scaled = Input(unitsPerMicron: 2, layers: base.layers, rectangles: base.rectangles, terminals: base.terminals,
                           targetNetIDs: base.targetNetIDs, rules: base.rules)
        let result = try #require(evaluate(scaled).measurements.first)
        #expect(result.unionAreaDBU2 == 8 && result.unionPerimeterDBU == 16)
        #expect(result.numeratorSquareMicrons == 2)
    }

    @Test func futureMetalCannotShareDiffusionAtEarlierPrefix() throws {
        let layers: [Input.Layer] = [.init(id: "m1", kind: .routing), .init(id: "v1", kind: .cut(lowerLayerID: "m1", upperLayerID: "m2")), .init(id: "m2", kind: .routing)]
        let shapes = [rectangle("a", 0, 0, 2, 2), rectangle("b", 4, 0, 6, 2),
                      rectangle("c", 1, 0, 2, 1, layer: "v1"), rectangle("d", 4, 0, 5, 1, layer: "v1"),
                      rectangle("bridge", 1, 0, 5, 1, layer: "m2")]
        let law = Input.RatioLimit.pwl([.init(diffusionAreaSquareMicrons: 0, ratio: 1), .init(diffusionAreaSquareMicrons: 20, ratio: 100)])
        let source = Input(unitsPerMicron: 1, layers: layers, rectangles: shapes,
                           terminals: [terminal("ga", ports: ["a"], gate: 0.5), terminal("gb", ports: ["b"], gate: 0.5, diffusion: 20)],
                           targetNetIDs: ["n"], rules: [.init(id: "metal", layerID: "m1", basis: .surface, limit: law),
                                                       .init(id: "cut", layerID: "v1", basis: .cutArea, limit: law),
                                                       .init(id: "upper", layerID: "m2", basis: .surface, limit: law)])
        let result = try evaluate(source)
        let early = result.measurements.filter { $0.ruleID == "metal" }
        #expect(early.count == 2 && early.contains { $0.diffusionAreaSquareMicrons == 0 && !$0.passed })
        let cuts = result.measurements.filter { $0.ruleID == "cut" }
        #expect(cuts.count == 2 && cuts.allSatisfy { $0.unionAreaDBU2 == 1 })
        let late = try #require(result.measurements.first { $0.ruleID == "upper" })
        #expect(late.gateAreaSquareMicrons == 1 && late.diffusionAreaSquareMicrons == 20 && late.passed)
        #expect(late.terminalIDs == ["ga", "gb"])
    }

    @Test func terminalIdentityIsCountedOnceAndDoesNotBridgeIslands() throws {
        let connected = input([rectangle("a", 0, 0, 2, 2), rectangle("b", 2, 0, 4, 2)], terminals: [terminal(ports: ["a", "b"])])
        let result = try #require(evaluate(connected).measurements.first)
        #expect(result.gateAreaSquareMicrons == 1 && result.unionAreaDBU2 == 8)
        let islands = input([rectangle("a", 0, 0, 1, 1), rectangle("b", 2, 0, 3, 1)], terminals: [terminal(ports: ["a", "b"])])
        do { _ = try evaluate(islands); Issue.record("A terminal must not connect its disjoint PORTs.") }
        catch NativeSourceAntennaError.unsupported { }
    }

    @Test func pointOnlyContactDoesNotMergeComponents() throws {
        let result = try evaluate(input([rectangle("a", 0, 0, 1, 1), rectangle("b", 1, 1, 2, 2)],
                                        terminals: [terminal("aGate"), terminal("bGate", ports: ["b"])]))
        #expect(result.measurements.count == 2)
        let isolated = try evaluate(input([rectangle("a", 0, 0, 1, 1), rectangle("b", 3, 0, 4, 1)]))
        #expect(isolated.measurements.count == 1 && isolated.measurements[0].componentRecordIDs == ["a"])
        #expect(isolated.nonGateComponents.count == 1 && isolated.nonGateComponents[0].componentRecordIDs == ["b"])
        #expect(isolated.nonGateComponents[0].terminalIDs.isEmpty && isolated.nonGateComponents[0].reason == .noGateAtPrefix)
    }

    @Test func futureConnectionMeasuresPreviouslyNonGateIsland() throws {
        let layers: [Input.Layer] = [.init(id: "m1", kind: .routing),
            .init(id: "v1", kind: .cut(lowerLayerID: "m1", upperLayerID: "m2")), .init(id: "m2", kind: .routing)]
        let shapes = [rectangle("a", 0, 0, 2, 2), rectangle("b", 4, 0, 6, 2),
            rectangle("c", 1, 0, 2, 1, layer: "v1"), rectangle("d", 4, 0, 5, 1, layer: "v1"),
            rectangle("bridge", 1, 0, 5, 1, layer: "m2")]
        let source = Input(unitsPerMicron: 1, layers: layers, rectangles: shapes,
            terminals: [terminal("gate", ports: ["a"], gate: 0.5), terminal("driver", ports: ["b"], gate: nil, diffusion: 2)],
            targetNetIDs: ["n"], rules: [.init(id: "early", layerID: "m1", basis: .surface, limit: .scalar(8)),
                                       .init(id: "late", layerID: "m2", basis: .surface, limit: .scalar(8))])
        let result = try evaluate(source)
        let early = try #require(result.measurements.first { $0.ruleID == "early" })
        #expect(early.componentRecordIDs == ["a"] && early.gateAreaSquareMicrons == 0.5 && early.diffusionAreaSquareMicrons == 0)
        let witness = try #require(result.nonGateComponents.first)
        #expect(result.nonGateComponents.count == 1 && witness.ruleID == "early" && witness.stageLayerID == "m1")
        #expect(witness.componentRecordIDs == ["b"] && witness.terminalIDs == ["driver"] && witness.reason == .noGateAtPrefix)
        let late = try #require(result.measurements.first { $0.ruleID == "late" })
        #expect(late.componentRecordIDs == ["a", "b", "c", "d", "bridge"])
        #expect(late.terminalIDs == ["driver", "gate"] && late.gateAreaSquareMicrons == 0.5 && late.diffusionAreaSquareMicrons == 2)
        #expect(late.unionAreaDBU2 == 4 && late.ratio == 8 && result.passed)
    }

    @Test func retainedRepairHPrefixReportsFloatingBranchWithoutNumericRatio() throws {
        // Exact H-prefix rectangles retained from the Physical reroute fixture before repair.
        let source = Input(unitsPerMicron: 1000, layers: [.init(id: "H", kind: .routing),
            .init(id: "C", kind: .cut(lowerLayerID: "H", upperLayerID: "V")), .init(id: "V", kind: .routing)],
            rectangles: [rectangle("pin:S/Y:0", 1050, 1050, 1350, 1350, layer: "H"),
                rectangle("pin:G/A:1", 7050, 1050, 7350, 1350, layer: "H"),
                rectangle("route:original:direct:2", 1050, 1050, 9550, 1150, layer: "H"),
                rectangle("route:original:branch-h:4", 1050, 3050, 9550, 3150, layer: "H"),
                rectangle("via:v1:5", 3000, 1000, 3200, 1200, layer: "H"),
                rectangle("via:v2:8", 3000, 3000, 3200, 3200, layer: "H")],
            terminals: [terminal("S/Y", ports: ["pin:S/Y:0"], gate: nil), terminal("G/A", ports: ["pin:G/A:1"], gate: 0.05)],
            targetNetIDs: ["n"], rules: [.init(id: "sourceH", layerID: "H", basis: .surface, limit: .scalar(20))])
        let result = try evaluate(source)
        let witness = try #require(result.nonGateComponents.first)
        #expect(result.nonGateComponents.count == 1 && witness.ruleID == "sourceH" && witness.stageLayerID == "H" && witness.netID == "n")
        #expect(witness.componentRecordIDs == ["route:original:branch-h:4", "via:v2:8"] && witness.terminalIDs.isEmpty)
        #expect(witness.reason == .noGateAtPrefix)
        let measured = try #require(result.measurements.first)
        #expect(result.measurements.count == 1)
        #expect(measured.componentRecordIDs == ["pin:S/Y:0", "pin:G/A:1", "route:original:direct:2", "via:v1:5"])
        #expect(measured.terminalIDs == ["G/A", "S/Y"] && measured.gateAreaSquareMicrons == 0.05)
        #expect(measured.unionAreaDBU2 == 990_000 && measured.numeratorSquareMicrons == 0.99)
        #expect(abs(measured.ratio - 19.8) < 1e-12 && measured.limit == 20 && result.passed)
    }

    @Test func nonGateWitnessSharesResultAndCumulativeStorageBudgets() throws {
        let source = input([rectangle("a", 0, 0, 1, 1), rectangle("b", 3, 0, 4, 1)])
        var oneResult = try NativeSourceAntennaBudget(limits: .init(maximumInputRecords: 1000, maximumResults: 1,
            maximumWork: 1_000_000, maximumStorageEntries: 1_000_000))
        do { _ = try NativeSourceAntennaEvaluator().evaluate(source, budget: &oneResult, isCancelled: { false }); Issue.record("Measurements and non-gate witnesses must share one result cap.") }
        catch NativeSourceAntennaError.quota(let resource) { #expect(resource == "results") }
        let cost = try evaluate(source)
        var remaining = try budget(storage: cost.spentStorageEntries)
        let retained = try NativeSourceAntennaEvaluator().evaluate(source, budget: &remaining, isCancelled: { false })
        #expect(retained.nonGateComponents.count == 1 && remaining.spentStorageEntries == cost.spentStorageEntries)
        do { _ = try NativeSourceAntennaEvaluator().evaluate(source, budget: &remaining, isCancelled: { false }); Issue.record("Non-gate output storage must remain cumulative.") }
        catch NativeSourceAntennaError.quota { }
        do { _ = try evaluate(input([rectangle("a", 0, 0, 1, 1)], terminals: [])); Issue.record("Non-gate-only coverage must remain unsupported.") }
        catch NativeSourceAntennaError.unsupported { }
    }

    @Test func inclusivePWLAndUnsupportedOutsideDomain() throws {
        let law = Input.RatioLimit.pwl([.init(diffusionAreaSquareMicrons: 0, ratio: 100), .init(diffusionAreaSquareMicrons: 22.5, ratio: 408)])
        for (diffusion, expected) in [(0.0, 100.0), (11.25, 254), (22.5, 408)] {
            let result = try #require(evaluate(input([rectangle("a", 0, 0, 1, 1)], terminals: [terminal(diffusion: diffusion)], limit: law)).measurements.first)
            #expect(result.limit == expected)
        }
        do { _ = try evaluate(input([rectangle("a", 0, 0, 1, 1)], terminals: [terminal(diffusion: 23)], limit: law)); Issue.record("PWL extrapolation must be unsupported.") }
        catch NativeSourceAntennaError.unsupported { }
    }

    @Test func zeroLimitUsesDirectComparison() throws {
        #expect(try !evaluate(input([rectangle("a", 0, 0, 1, 1)], limit: .scalar(0))).passed)
        let source = input([rectangle("a", 0, 0, 1, 1)])
        let emptyUpper = Input(unitsPerMicron: 1, layers: source.layers + [.init(id: "m2", kind: .routing)], rectangles: source.rectangles,
                               terminals: source.terminals, targetNetIDs: source.targetNetIDs,
                               rules: [.init(id: "zero", layerID: "m2", basis: .surface, limit: .scalar(0))])
        #expect(try evaluate(emptyUpper).passed)
        let zeroPWL = Input.RatioLimit.pwl([.init(diffusionAreaSquareMicrons: 0, ratio: 0), .init(diffusionAreaSquareMicrons: 1, ratio: 0)])
        #expect(try !evaluate(input([rectangle("a", 0, 0, 1, 1)], limit: zeroPWL)).passed)
    }

    @Test func budgetIsCumulativeAndCancellationIsTyped() throws {
        let source = input([rectangle("a", 0, 0, 1, 1)])
        let cost = try evaluate(source)
        var remaining = try budget(work: cost.spentWork, storage: cost.spentStorageEntries)
        _ = try NativeSourceAntennaEvaluator().evaluate(source, budget: &remaining, isCancelled: { false })
        do { _ = try NativeSourceAntennaEvaluator().evaluate(source, budget: &remaining, isCancelled: { false }); Issue.record("Cumulative budget must not reset.") }
        catch NativeSourceAntennaError.quota { }
        var cancelled = try budget()
        do { _ = try NativeSourceAntennaEvaluator().evaluate(source, budget: &cancelled, isCancelled: { true }); Issue.record("Cancelled call must fail.") }
        catch NativeSourceAntennaError.cancelled { }
    }

    @Test func positiveNumeratorOrRatioUnderflowCannotReportZero() throws {
        let shapes = [rectangle("a", 0, 0, 1, 1)]
        let source = input(shapes, terminals: [terminal(gate: Double.greatestFiniteMagnitude)], limit: .scalar(0))
        let tinyArea = Input(unitsPerMicron: UInt64.max, layers: source.layers, rectangles: source.rectangles,
                             terminals: source.terminals, targetNetIDs: source.targetNetIDs, rules: source.rules)
        do { _ = try evaluate(tinyArea); Issue.record("A positive ratio must not underflow into a passing zero.") }
        catch NativeSourceAntennaError.unsupported { }
        let side = input(shapes, terminals: source.terminals, basis: .sidewall, limit: .scalar(0), thickness: Double.leastNonzeroMagnitude)
        do { _ = try evaluate(side); Issue.record("Positive sidewall ratio underflow must fail explicitly.") }
        catch NativeSourceAntennaError.unsupported { }
        let tinySide = Input(unitsPerMicron: UInt64.max, layers: side.layers, rectangles: side.rectangles,
                             terminals: side.terminals, targetNetIDs: side.targetNetIDs, rules: side.rules)
        do { _ = try evaluate(tinySide); Issue.record("Positive sidewall numerator underflow must fail explicitly.") }
        catch NativeSourceAntennaError.unsupported { }
        let tinyLaw = Input.RatioLimit.pwl([.init(diffusionAreaSquareMicrons: 0, ratio: Double.leastNonzeroMagnitude),
                                          .init(diffusionAreaSquareMicrons: 1, ratio: Double.leastNonzeroMagnitude)])
        do { _ = try evaluate(input(shapes, terminals: [terminal(diffusion: 0.5)], limit: tinyLaw)); Issue.record("Positive source limit underflow must not report zero.") }
        catch NativeSourceAntennaError.unsupported { }
    }

    @Test func overflowAndMissingGateCannotPass() throws {
        do { _ = try evaluate(input([rectangle("a", Int64.min, 0, Int64.max, 1)])); Issue.record("Coordinate overflow must fail.") }
        catch NativeSourceAntennaError.arithmeticOverflow { }
        do { _ = try evaluate(input([rectangle("a", 0, 0, Int64.max, Int64.max)])); Issue.record("Area product overflow must fail.") }
        catch NativeSourceAntennaError.arithmeticOverflow { }
        do { _ = try evaluate(input([rectangle("a", 0, 0, 1, 1)], terminals: [terminal(gate: nil)])); Issue.record("Missing gate cannot yield a clean ratio.") }
        catch NativeSourceAntennaError.unsupported { }
        do { _ = try evaluate(input([rectangle("a", 0, 0, 1, 1)], limit: .scalar(-1))); Issue.record("Negative limit must fail.") }
        catch NativeSourceAntennaError.invalid { }
    }
}
