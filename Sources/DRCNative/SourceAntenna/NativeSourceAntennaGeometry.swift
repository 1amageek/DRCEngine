enum NativeSourceAntennaGeometry {
    typealias Rectangle = NativeSourceAntennaInput.Rectangle
    struct Interval { var lower: Int64; var upper: Int64 }
    struct Measure { let area: UInt64; let perimeter: UInt64 }

    static func checkpoint(_ budget: inout NativeSourceAntennaBudget, _ isCancelled: @Sendable () -> Bool) throws(NativeSourceAntennaError) {
        if Task.isCancelled || isCancelled() { throw .cancelled }
        try budget.work()
    }
    static func length(_ lower: Int64, _ upper: Int64) throws(NativeSourceAntennaError) -> UInt64 {
        let value = upper.subtractingReportingOverflow(lower)
        guard !value.overflow, value.partialValue >= 0 else { throw .arithmeticOverflow }
        return UInt64(value.partialValue)
    }
    static func add(_ a: UInt64, _ b: UInt64) throws(NativeSourceAntennaError) -> UInt64 {
        let value = a.addingReportingOverflow(b)
        guard !value.overflow else { throw .arithmeticOverflow }; return value.partialValue
    }
    static func multiply(_ a: UInt64, _ b: UInt64) throws(NativeSourceAntennaError) -> UInt64 {
        let value = a.multipliedReportingOverflow(by: b)
        guard !value.overflow else { throw .arithmeticOverflow }; return value.partialValue
    }
    static func touches(_ a: Rectangle, _ b: Rectangle, sameLayer: Bool) -> Bool {
        let left = max(a.minX, b.minX), right = min(a.maxX, b.maxX)
        let bottom = max(a.minY, b.minY), top = min(a.maxY, b.maxY)
        return sameLayer ? (left < right && bottom <= top || left <= right && bottom < top)
            : (left < right && bottom < top)
    }
    static func union(_ rectangles: borrowing [Rectangle], indices: borrowing [Int],
                      budget: inout NativeSourceAntennaBudget, isCancelled: @Sendable () -> Bool) throws(NativeSourceAntennaError) -> Measure {
        if indices.isEmpty { return .init(area: 0, perimeter: 0) }
        var coordinates: [Int64] = []
        for position in indices.indices {
            let index = indices[position]
            try checkpoint(&budget, isCancelled); try budget.storage(2)
            coordinates.append(rectangles[index].minX); coordinates.append(rectangles[index].maxX)
        }
        try budget.sorting(coordinates.count)
        coordinates.sort()
        var xs: [Int64] = []
        for value in coordinates {
            try checkpoint(&budget, isCancelled)
            if xs.last != value { try budget.storage(1); xs.append(value) }
        }
        var area: UInt64 = 0, perimeter: UInt64 = 0
        var previous: [Interval] = []
        for slab in 0..<(xs.count - 1) {
            try checkpoint(&budget, isCancelled)
            var intervals: [Interval] = []
            for position in indices.indices {
                let index = indices[position]
                try checkpoint(&budget, isCancelled)
                let r = rectangles[index]
                if r.minX < xs[slab+1] && r.maxX > xs[slab] {
                    try budget.storage(1); intervals.append(.init(lower: r.minY, upper: r.maxY))
                }
            }
            try budget.sorting(intervals.count)
            intervals.sort { $0.lower == $1.lower ? $0.upper < $1.upper : $0.lower < $1.lower }
            var merged: [Interval] = []
            for interval in intervals {
                try checkpoint(&budget, isCancelled)
                if let last = merged.last, interval.lower <= last.upper { merged[merged.count-1].upper = max(last.upper, interval.upper) }
                else { try budget.storage(1); merged.append(interval) }
            }
            let width = try length(xs[slab], xs[slab+1])
            var height: UInt64 = 0
            for interval in merged {
                try checkpoint(&budget, isCancelled)
                height = try add(height, length(interval.lower, interval.upper))
                perimeter = try add(perimeter, multiply(2, width))
            }
            area = try add(area, multiply(width, height))
            perimeter = try add(perimeter, vertical(previous, merged, budget: &budget, isCancelled: isCancelled))
            previous = merged
        }
        perimeter = try add(perimeter, vertical(previous, [], budget: &budget, isCancelled: isCancelled))
        return .init(area: area, perimeter: perimeter)
    }
    private static func vertical(_ first: borrowing [Interval], _ second: borrowing [Interval],
                                 budget: inout NativeSourceAntennaBudget, isCancelled: @Sendable () -> Bool) throws(NativeSourceAntennaError) -> UInt64 {
        var total: UInt64 = 0, overlap: UInt64 = 0
        for index in first.indices {
            try checkpoint(&budget, isCancelled)
            total = try add(total, length(first[index].lower, first[index].upper))
        }
        for index in second.indices {
            try checkpoint(&budget, isCancelled)
            total = try add(total, length(second[index].lower, second[index].upper))
        }
        var a = 0, b = 0
        while a < first.count && b < second.count {
            try checkpoint(&budget, isCancelled)
            let low = max(first[a].lower, second[b].lower), high = min(first[a].upper, second[b].upper)
            if high > low { overlap = try add(overlap, length(low, high)) }
            if first[a].upper <= second[b].upper { a += 1 } else { b += 1 }
        }
        let shared = try multiply(2, overlap)
        guard shared <= total else { throw .arithmeticOverflow }
        return total-shared
    }
}
