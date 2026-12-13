import Foundation

/// Internet timestamps used by retained evidence and coverage checks.
package enum DRCCorpusTimestamp {
    package static func parse(_ text: String) -> Date? {
        guard (20...35).contains(text.utf8.prefix(36).count) else { return nil }
        let pattern = /([0-9]{4})-([0-9]{2})-([0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]{1,9})?(?:Z|[+-](?:[01][0-9]|2[0-3]):?[0-5][0-9])/
        guard let match = text.wholeMatch(of: pattern),
              let year = Int(match.1), year > 0, let month = Int(match.2), let day = Int(match.3) else {
            return nil
        }
        let components = DateComponents(year: year, month: month, day: day)
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        guard components.isValidDate(in: calendar) else { return nil }
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: text.contains("."))
        do {
            return try format.parse(text)
        } catch {
            return nil
        }
    }

    static func string(from date: Date) -> String? {
        let seconds = date.timeIntervalSinceReferenceDate
        // The retained Internet timestamp has a four-digit UTC year.
        guard seconds.isFinite, (-63_113_904_000..<252_423_993_600).contains(seconds) else { return nil }
        let whole = seconds.rounded(.down)
        let fraction = ((seconds - whole) * 1_000_000_000).rounded()
        let carry = fraction == 1_000_000_000
        let base = Date(timeIntervalSinceReferenceDate: whole + (carry ? 1 : 0))
        let text = ISO8601DateFormatter().string(from: base)
        guard text.count == 20, text.hasSuffix("Z") else { return nil }
        if carry || fraction == 0 { return text }
        let digits = String(format: "%09d", Int32(fraction))
        return String(text.dropLast()) + "." + digits + "Z"
    }
}
