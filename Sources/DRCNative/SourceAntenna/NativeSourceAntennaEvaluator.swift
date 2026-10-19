public struct NativeSourceAntennaEvaluator: NativeSourceAntennaEvaluating {
    public init() {}
    public func evaluate(_ input: borrowing NativeSourceAntennaInput, budget: inout NativeSourceAntennaBudget,
                         isCancelled: @Sendable () -> Bool) throws(NativeSourceAntennaError) -> NativeSourceAntennaResult {
        let initialWork = budget.spentWork, initialStorage = budget.spentStorageEntries
        try check(&budget, isCancelled)
        guard input.unitsPerMicron > 0, !input.layers.isEmpty, !input.rules.isEmpty, !input.targetNetIDs.isEmpty else { throw .invalid("Missing units, layers, rules or targets.") }
        var total = 0
        for count in [input.layers.count, input.rectangles.count, input.terminals.count, input.rules.count, input.targetNetIDs.count] {
            let next = total.addingReportingOverflow(count)
            guard !next.overflow, next.partialValue <= budget.limits.maximumInputRecords else { throw .quota("inputRecords") }
            total = next.partialValue
        }
        try budget.storage(total)
        var ranks: [String: Int] = [:], records: [String: Int] = [:]
        for (index, layer) in input.layers.enumerated() {
            try check(&budget, isCancelled)
            guard !layer.id.isEmpty, ranks.updateValue(index, forKey: layer.id) == nil else { throw .invalid("Duplicate/empty layer.") }
        }
        for (index, layer) in input.layers.enumerated() {
            try check(&budget, isCancelled)
            if case .cut(let lower, let upper) = layer.kind {
                guard let a = ranks[lower], let b = ranks[upper], a < index, index < b,
                      case .routing = input.layers[a].kind, case .routing = input.layers[b].kind else { throw .invalid("Invalid source cut order/relation.") }
            }
        }
        for (index, rectangle) in input.rectangles.enumerated() {
            try check(&budget, isCancelled)
            guard !rectangle.id.isEmpty, rectangle.netID != "", ranks[rectangle.layerID] != nil,
                  rectangle.minX < rectangle.maxX, rectangle.minY < rectangle.maxY,
                  records.updateValue(index, forKey: rectangle.id) == nil else { throw .invalid("Invalid source rectangle.") }
            _ = try NativeSourceAntennaGeometry.length(rectangle.minX, rectangle.maxX)
            _ = try NativeSourceAntennaGeometry.length(rectangle.minY, rectangle.maxY)
        }
        var terminalIDs: Set<String> = []
        for terminal in input.terminals {
            try check(&budget, isCancelled)
            guard !terminal.id.isEmpty, !terminal.netID.isEmpty, terminalIDs.insert(terminal.id).inserted,
                  !terminal.portRecordIDs.isEmpty, terminal.diffusionAreaSquareMicrons.isFinite, terminal.diffusionAreaSquareMicrons >= 0 else { throw .invalid("Invalid terminal facts.") }
            if let gate = terminal.gateAreaSquareMicrons, !gate.isFinite || gate < 0 { throw .invalid("Invalid terminal gate area.") }
            var ports: Set<String> = []
            for id in terminal.portRecordIDs {
                try check(&budget, isCancelled); try budget.storage(1)
                guard ports.insert(id).inserted, let index = records[id], input.rectangles[index].netID == terminal.netID else { throw .invalid("Unknown, duplicated or mismatched terminal PORT.") }
            }
        }
        var targets: Set<String> = [], ruleIDs: Set<String> = []
        for target in input.targetNetIDs {
            try check(&budget, isCancelled)
            guard !target.isEmpty, targets.insert(target).inserted else { throw .invalid("Duplicate/empty target.") }
        }
        var measurements: [NativeSourceAntennaResult.Measurement] = []
        var nonGateComponents: [NativeSourceAntennaResult.NonGateComponent] = []
        for rule in input.rules {
            try check(&budget, isCancelled)
            guard !rule.id.isEmpty, ruleIDs.insert(rule.id).inserted, let stage = ranks[rule.layerID] else { throw .invalid("Unknown/duplicate source rule.") }
            guard rule.oxide == "OXIDE1" else { throw .unsupported("Only explicit OXIDE1 source laws are supported.") }
            switch (rule.basis, input.layers[stage].kind) {
            case (.cutArea, .cut), (.surface, .routing): break
            case (.sidewall, .routing):
                guard let thickness = rule.thicknessMicrons, thickness.isFinite, thickness > 0 else { throw .invalid("Missing positive sidewall thickness.") }
            default: throw .unsupported("Incompatible source area basis/layer kind.")
            }
            try validate(rule.limit, budget: &budget, isCancelled: isCancelled)
            let n = input.rectangles.count
            try budget.storage(n); var parent = Array(0..<n)
            for first in input.rectangles.indices {
                try check(&budget, isCancelled)
                guard ranks[input.rectangles[first].layerID]! <= stage else { continue }
                for second in (first+1)..<n {
                    try check(&budget, isCancelled)
                    guard ranks[input.rectangles[second].layerID]! <= stage else { continue }
                    let a = input.rectangles[first], b = input.rectangles[second]
                    guard related(a.layerID, b.layerID, layers: input.layers, ranks: ranks),
                          NativeSourceAntennaGeometry.touches(a, b, sameLayer: a.layerID == b.layerID) else { continue }
                    let x = try root(first, parent: &parent, budget: &budget, isCancelled: isCancelled)
                    let y = try root(second, parent: &parent, budget: &budget, isCancelled: isCancelled)
                    if x != y { parent[max(x,y)] = min(x,y) }
                }
            }
            var groups: [Int: [Int]] = [:]
            for index in input.rectangles.indices {
                try check(&budget, isCancelled)
                guard ranks[input.rectangles[index].layerID]! <= stage else { continue }
                try budget.storage(1)
                let owner = try root(index, parent: &parent, budget: &budget, isCancelled: isCancelled)
                if groups[owner] == nil { try budget.storage(1); groups[owner] = [] }
                groups[owner, default: []].append(index)
            }
            var attached: [Int: [Int]] = [:]
            for (index, terminal) in input.terminals.enumerated() {
                try check(&budget, isCancelled)
                guard targets.contains(terminal.netID) else { continue }
                var owners: Set<Int> = []
                for id in terminal.portRecordIDs {
                    try check(&budget, isCancelled)
                    let record = records[id]!
                    if ranks[input.rectangles[record].layerID]! <= stage {
                        try budget.storage(1)
                        owners.insert(try root(record, parent: &parent, budget: &budget, isCancelled: isCancelled))
                    }
                }
                guard owners.count <= 1 else { throw .unsupported("Terminal area has ambiguous disconnected prefix ownership: \(terminal.id)") }
                if let owner = owners.first {
                    if attached[owner] == nil { try budget.storage(1); attached[owner] = [] }
                    try budget.storage(1); attached[owner, default: []].append(index)
                }
            }
            var covered: Set<String> = []
            try budget.sorting(groups.count)
            for owner in groups.keys.sorted() {
                try check(&budget, isCancelled)
                let members = groups[owner]!
                var nets: Set<String> = []
                for index in members { try check(&budget, isCancelled); if let net = input.rectangles[index].netID { try budget.storage(1); nets.insert(net) } }
                guard nets.contains(where: { targets.contains($0) }) else { continue }
                guard nets.count == 1, let net = nets.first else { throw .invalid("Prefix component shorts distinct declared nets.") }
                let terminals = attached[owner, default: []]
                var gate = 0.0, diffusion = 0.0, ids: [String] = []
                for index in terminals {
                    try check(&budget, isCancelled); try budget.storage(1)
                    let terminal = input.terminals[index]
                    guard terminal.netID == net else { throw .invalid("Terminal/component net mismatch.") }
                    gate += terminal.gateAreaSquareMicrons ?? 0; diffusion += terminal.diffusionAreaSquareMicrons
                    guard gate.isFinite, diffusion.isFinite else { throw .arithmeticOverflow }
                    ids.append(terminal.id)
                }
                var measured: [Int] = []
                for index in members {
                    try check(&budget, isCancelled)
                    if input.rectangles[index].layerID == rule.layerID { try budget.storage(1); measured.append(index) }
                }
                if gate <= 0 {
                    guard nonGateComponents.count < budget.limits.maximumResults - measurements.count else { throw .quota("results") }
                    try budget.storage(members.count); try budget.sorting(ids.count); try budget.storage(1)
                    let componentIDs = members.map { input.rectangles[$0].id }
                    nonGateComponents.append(.init(ruleID: rule.id, stageLayerID: rule.layerID, netID: net,
                        componentRecordIDs: componentIDs, terminalIDs: ids.sorted(), reason: .noGateAtPrefix))
                    continue
                }
                let geometry = try NativeSourceAntennaGeometry.union(input.rectangles, indices: measured, budget: &budget, isCancelled: isCancelled)
                let scale = Double(input.unitsPerMicron)
                let numerator = rule.basis == .sidewall ? Double(geometry.perimeter) / scale * rule.thicknessMicrons! : Double(geometry.area) / scale / scale
                let limit = try threshold(rule.limit, diffusion: diffusion, budget: &budget, isCancelled: isCancelled)
                let ratio = numerator / gate
                guard numerator.isFinite, ratio.isFinite else { throw .arithmeticOverflow }
                let positiveGeometry = rule.basis == .sidewall ? geometry.perimeter > 0 : geometry.area > 0
                guard !positiveGeometry || numerator > 0 else { throw .unsupported("Positive antenna numerator underflows binary64.") }
                guard numerator == 0 || ratio > 0 else { throw .unsupported("Positive antenna ratio underflows binary64.") }
                guard measurements.count < budget.limits.maximumResults - nonGateComponents.count else { throw .quota("results") }
                try budget.storage(members.count); try budget.sorting(ids.count); try budget.storage(1)
                let componentIDs = members.map { input.rectangles[$0].id }
                measurements.append(.init(ruleID: rule.id, stageLayerID: rule.layerID, netID: net, componentRecordIDs: componentIDs,
                    terminalIDs: ids.sorted(), unionAreaDBU2: geometry.area, unionPerimeterDBU: geometry.perimeter,
                    numeratorSquareMicrons: numerator, gateAreaSquareMicrons: gate, diffusionAreaSquareMicrons: diffusion, ratio: ratio, limit: limit))
                try budget.storage(1); covered.insert(net)
            }
            guard covered == targets else { throw .unsupported("Target lacks numeric gate-bearing prefix coverage.") }
        }
        return .init(measurements: measurements, nonGateComponents: nonGateComponents,
                     spentWork: budget.spentWork-initialWork, spentStorageEntries: budget.spentStorageEntries-initialStorage)
    }
    private func check(_ budget: inout NativeSourceAntennaBudget, _ isCancelled: @Sendable () -> Bool) throws(NativeSourceAntennaError) {
        try NativeSourceAntennaGeometry.checkpoint(&budget, isCancelled)
    }
    private func root(_ index: Int, parent: inout [Int], budget: inout NativeSourceAntennaBudget, isCancelled: @Sendable () -> Bool) throws(NativeSourceAntennaError) -> Int {
        var node = index
        try check(&budget, isCancelled)
        while parent[node] != node { try check(&budget, isCancelled); parent[node] = parent[parent[node]]; node = parent[node] }
        return node
    }
    private func related(_ a: String, _ b: String, layers: borrowing [NativeSourceAntennaInput.Layer], ranks: borrowing [String: Int]) -> Bool {
        if a == b { return true }
        if case .cut(let lower, let upper) = layers[ranks[a]!].kind, b == lower || b == upper { return true }
        if case .cut(let lower, let upper) = layers[ranks[b]!].kind, a == lower || a == upper { return true }
        return false
    }
    private func validate(_ limit: borrowing NativeSourceAntennaInput.RatioLimit, budget: inout NativeSourceAntennaBudget, isCancelled: @Sendable () -> Bool) throws(NativeSourceAntennaError) {
        switch limit {
        case .scalar(let value): guard value.isFinite, value >= 0 else { throw .invalid("Invalid scalar antenna limit.") }
        case .pwl(let points):
            guard points.count >= 2, points.count <= budget.limits.maximumInputRecords else { throw .invalid("Invalid PWL size.") }
            var previous = -Double.infinity
            for point in points {
                try check(&budget, isCancelled)
                guard point.diffusionAreaSquareMicrons.isFinite, point.diffusionAreaSquareMicrons >= 0, point.diffusionAreaSquareMicrons > previous,
                      point.ratio.isFinite, point.ratio >= 0 else { throw .invalid("Invalid PWL knot.") }
                previous = point.diffusionAreaSquareMicrons
            }
        }
    }
    private func threshold(_ limit: borrowing NativeSourceAntennaInput.RatioLimit, diffusion: Double, budget: inout NativeSourceAntennaBudget,
                           isCancelled: @Sendable () -> Bool) throws(NativeSourceAntennaError) -> Double {
        switch limit {
        case .scalar(let value): return value
        case .pwl(let points):
            guard diffusion >= points[0].diffusionAreaSquareMicrons, diffusion <= points[points.count-1].diffusionAreaSquareMicrons else {
                throw .unsupported("Connected diffusion is outside the inclusive source PWL domain.")
            }
            for index in points.indices {
                try check(&budget, isCancelled)
                if diffusion == points[index].diffusionAreaSquareMicrons { return points[index].ratio }
                if diffusion < points[index].diffusionAreaSquareMicrons {
                    let a = points[index-1], b = points[index]
                    let fraction = (diffusion-a.diffusionAreaSquareMicrons)/(b.diffusionAreaSquareMicrons-a.diffusionAreaSquareMicrons)
                    let result = a.ratio*(1-fraction)+b.ratio*fraction
                    guard result.isFinite, result >= 0 else { throw .arithmeticOverflow }
                    guard result > 0 || a.ratio == 0 && b.ratio == 0 else {
                        throw .unsupported("Positive interpolated antenna limit underflows binary64.")
                    }
                    return result
                }
            }
            throw .unsupported("Source PWL domain has no interval.")
        }
    }
}
