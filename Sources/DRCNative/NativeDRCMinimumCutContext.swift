import Foundation
import DRCCore

struct NativeDRCMinimumCutContext: Sendable {
    let rule: NativeDRCRule
    let requiredCutCount: Int
    let lowerLayer: String
    let upperLayer: String
    private let lowerRectangles: [NativeDRCRectangle]
    private let upperRectangles: [NativeDRCRectangle]
    private let cutRectangles: [NativeDRCRectangle]

    init(
        rule: NativeDRCRule,
        cutRectangles: [NativeDRCRectangle],
        rectanglesByLayer: [String: [NativeDRCRectangle]]
    ) throws {
        self.rule = rule
        self.requiredCutCount = try Self.requiredCutCount(for: rule)
        self.lowerLayer = try Self.requiredLayer(rule.lowerLayer, name: "lowerLayer", ruleID: rule.id)
        self.upperLayer = try Self.requiredLayer(rule.upperLayer, name: "upperLayer", ruleID: rule.id)
        guard lowerLayer != upperLayer else {
            throw DRCError.invalidInput("Rule \(rule.id) requires distinct lowerLayer and upperLayer")
        }
        self.lowerRectangles = rectanglesByLayer[lowerLayer, default: []]
        self.upperRectangles = rectanglesByLayer[upperLayer, default: []]
        self.cutRectangles = cutRectangles
    }

    func violations() -> [NativeDRCMinimumCutViolation] {
        guard !lowerRectangles.isEmpty, !upperRectangles.isEmpty else {
            return []
        }
        var violations: [NativeDRCMinimumCutViolation] = []
        for lower in lowerRectangles {
            for upper in upperRectangles where Self.conductorPairCanBeEvaluated(lower: lower, upper: upper) {
                let connectingCuts = connectingCuts(between: lower, and: upper)
                if requiredCutCount == 1 && !connectingCuts.isEmpty { continue }
                let openingCount = Self.openingCount(in: connectingCuts)
                guard openingCount < requiredCutCount else {
                    continue
                }
                violations.append(NativeDRCMinimumCutViolation(
                    lower: lower,
                    upper: upper,
                    connectingCuts: connectingCuts,
                    openingCount: openingCount
                ))
            }
        }
        return violations
    }

    private func connectingCuts(
        between lower: NativeDRCRectangle,
        and upper: NativeDRCRectangle
    ) -> [NativeDRCRectangle] {
        cutRectangles.filter { cut in
            Self.cutCanConnect(cut: cut, lower: lower, upper: upper)
        }
    }

    private static func openingCount(in cuts: [NativeDRCRectangle]) -> Int {
        guard cuts.count > 1 else { return cuts.count }
        var parent = Array(cuts.indices)
        var count = cuts.count
        func root(_ index: Int) -> Int {
            var current = index
            while current != parent[current] {
                parent[current] = parent[parent[current]]
                current = parent[current]
            }
            return current
        }

        var active: [Int] = []
        for i in cuts.indices.sorted(by: { cuts[$0].xMin < cuts[$1].xMin }) {
            let cut = cuts[i]
            active.removeAll { cuts[$0].xMax < cut.xMin }
            for j in active {
                let other = cuts[j]
                let start = max(cut.yMin, other.yMin)
                let end = min(cut.yMax, other.yMax)
                // A shared segment connects openings. A single common point does not.
                guard start < end || (start == end && other.xMax > cut.xMin) else { continue }
                let neighbor = root(j)
                if neighbor != i {
                    parent[neighbor] = i
                    count -= 1
                }
            }
            active.append(i)
        }
        return count
    }

    private static func conductorPairCanBeEvaluated(
        lower: NativeDRCRectangle,
        upper: NativeDRCRectangle
    ) -> Bool {
        lower.overlaps(upper) && compatibleConductorNets(lower.netID, upper.netID)
    }

    private static func cutCanConnect(
        cut: NativeDRCRectangle,
        lower: NativeDRCRectangle,
        upper: NativeDRCRectangle
    ) -> Bool {
        cut.overlaps(lower)
            && cut.overlaps(upper)
            && cutNetIsCompatible(cut.netID, lower.netID, upper.netID)
    }

    private static func compatibleConductorNets(_ lowerNetID: String?, _ upperNetID: String?) -> Bool {
        guard let lowerNetID, let upperNetID else {
            return true
        }
        return lowerNetID == upperNetID
    }

    private static func cutNetIsCompatible(
        _ cutNetID: String?,
        _ lowerNetID: String?,
        _ upperNetID: String?
    ) -> Bool {
        guard let cutNetID else {
            return true
        }
        if let lowerNetID, cutNetID != lowerNetID {
            return false
        }
        if let upperNetID, cutNetID != upperNetID {
            return false
        }
        return true
    }

    private static func requiredLayer(_ value: String?, name: String, ruleID: String) throws -> String {
        guard let value, !value.isEmpty else {
            throw DRCError.invalidInput("Rule \(ruleID) requires \(name) for minimumCut")
        }
        return value
    }

    private static func requiredCutCount(for rule: NativeDRCRule) throws -> Int {
        guard let count = Int(exactly: rule.value), count > 0 else {
            throw DRCError.invalidInput("Rule \(rule.id) requires a positive integer minimum cut count")
        }
        return count
    }
}

struct NativeDRCMinimumCutViolation: Sendable {
    let lower: NativeDRCRectangle
    let upper: NativeDRCRectangle
    let connectingCuts: [NativeDRCRectangle]
    let openingCount: Int

    var relatedShapeIDs: [String] {
        relatedRectangles.map(\.id)
    }

    var relatedViaIDs: [String] {
        connectingCuts.map(\.id)
    }

    var relatedNetIDs: [String] {
        Array(Set(relatedRectangles.compactMap(\.netID))).sorted()
    }

    var region: DRCRegion {
        relatedRectangles
            .map(\.region)
            .reduce(lower.region.enclosing(upper.region)) { partial, region in
                partial.enclosing(region)
            }
    }

    var netDescription: String {
        conductorNetID.map { "Net \($0)" } ?? "Geometry"
    }

    var fixSubject: String {
        conductorNetID.map { "net \($0)" } ?? "the unlabeled \(lower.layer)/\(upper.layer) overlap"
    }

    var rawNetValue: String {
        conductorNetID ?? "unlabeled"
    }

    private var relatedRectangles: [NativeDRCRectangle] {
        [lower, upper] + connectingCuts
    }

    private var conductorNetID: String? {
        if lower.netID == upper.netID {
            return lower.netID
        }
        return lower.netID ?? upper.netID
    }
}
