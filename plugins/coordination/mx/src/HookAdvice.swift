import Foundation

/// The one thing a hook tells a session: files it is about to change are claimed by others.
///
/// This text lands in a model's context, so nothing another participant wrote gets in: no summary,
/// no claimed path. It names the session's own files and the other sessions' ids, both cleaned.
enum HookAdvice {
    private static let shownFiles = 5
    private static let shownSessions = 3
    private static let shownPathLength = 200

    /// Hook output with the advice as `additionalContext`, or nil when nothing overlaps.
    /// It never carries a permission decision: the edit goes ahead as it would have.
    static func output(editing paths: [String], others: [Member]) -> Data? {
        let shared = paths.compactMap { path -> String? in
            let ids = others.filter { $0.paths.contains { ClaimPath.overlap($0, path) } }.map(\.id)
            return ids.isEmpty ? nil : "\(quoted(path)) (\(sessions(ids)))"
        }
        guard !shared.isEmpty else { return nil }
        let list = shared.prefix(shownFiles).joined(separator: ", ") + more(shared.count - shownFiles)
        let context = "mx: other sessions in this repository also claim files in this edit: \(list). "
            + "Their changes may be in another worktree. Advisory only, the edit is not blocked."
        let output = ["hookSpecificOutput": ["hookEventName": "PreToolUse", "additionalContext": context]]
        return (try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys, .withoutEscapingSlashes]))
            .map { $0 + Data("\n".utf8) }
    }

    /// The board's rule for ids leaves no room for a sentence or markup.
    static func isSafe(sessionId id: String) -> Bool { (try? Board.checkID(id)) != nil }

    private static func sessions(_ ids: [String]) -> String {
        let safe = ids.filter(isSafe).sorted()
        guard !safe.isEmpty else { return "another session" }
        return "session " + safe.prefix(shownSessions).joined(separator: ", ") + more(ids.count - min(safe.count, shownSessions))
    }

    private static func more(_ count: Int) -> String { count > 0 ? " and \(count) more" : "" }

    private static func quoted(_ path: String) -> String {
        let markup = "<>`\"\\".unicodeScalars
        let kept = path.unicodeScalars.prefix(shownPathLength).map {
            ClaimPath.isUnprintable($0) || markup.contains($0) ? "?" : Character($0)
        }
        return "\"" + String(kept) + (path.unicodeScalars.count > shownPathLength ? "…" : "") + "\""
    }
}
