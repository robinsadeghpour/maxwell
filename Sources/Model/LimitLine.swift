import Foundation

/// Claude Code's own usage-limit line, the reply a turn ends with when the account is out of room:
/// "You've hit your 5-hour limit · resets 9:50pm (Europe/Berlin)" or
/// "You've hit your weekly limit · resets Dec 14 at 4pm (Europe/Berlin)" (2.1.352).
/// Every `rate_limit` StopFailure Maxwell recorded carries one; a plain 429 does not.
enum LimitLine {
    /// True for the limit line itself, never for a reply that only talks about limits.
    static func isLimit(_ message: String?) -> Bool {
        guard let m = message?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return m.hasPrefix("You've hit your") && m.contains("limit") && m.count < 200
    }

    private static let pattern = try? NSRegularExpression(
        pattern: #"resets (?:([A-Z][a-z]{2}) (\d{1,2}) at )?(\d{1,2})(?::(\d{2}))?\s*(am|pm)(?:\s*\(([A-Za-z_]+(?:/[A-Za-z_+-]+)*)\))?"#,
        options: [.caseInsensitive])
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// When the limit the line names lifts, read in the zone it names (else `zone`); nil when it names no time.
    static func resetsAt(_ message: String, now: Date, zone: TimeZone = .current) -> Date? {
        guard isLimit(message), let re = pattern,
              let m = re.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: message).map { String(message[$0]) } }
        guard let hour12 = group(3).flatMap(Int.init), (1...12).contains(hour12), let half = group(5)?.lowercased() else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = group(6).flatMap(TimeZone.init(identifier:)) ?? zone
        var parts = cal.dateComponents([.year, .month, .day], from: now)
        parts.hour = hour12 % 12 + (half == "pm" ? 12 : 0)
        parts.minute = group(4).flatMap(Int.init) ?? 0
        if let mon = group(1).flatMap({ months.firstIndex(of: $0.lowercased()) }), let day = group(2).flatMap(Int.init) {
            parts.month = mon + 1
            parts.day = day
            guard let at = cal.date(from: parts) else { return nil }
            // "Jan 2" read on Dec 30 is next year's.
            return at < now.addingTimeInterval(-86400) ? cal.date(byAdding: .year, value: 1, to: at) : at
        }
        guard let at = cal.date(from: parts) else { return nil }
        return at > now ? at : cal.date(byAdding: .day, value: 1, to: at)
    }
}
