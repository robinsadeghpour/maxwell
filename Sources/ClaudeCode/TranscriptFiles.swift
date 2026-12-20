import Foundation

/// Where a session's transcript is, and when its conversation began.
extension Transcripts {
    static func path(_ s: Session, account: Account?) -> String? {
        if let t = s.transcriptPath { return t }
        return account.map { defaultPath(sessionId: s.id, cwd: s.cwd, account: $0) }
    }

    /// The transcript of a listed session. One that moved into a worktree is listed with that folder while
    /// its transcript stays under the folder it began in (or the other way round), so when the expected
    /// file isn't there, the account's other project folders are searched for the session's id.
    static func find(sessionId: SessionID, cwd: String, account: Account) -> String {
        let expected = defaultPath(sessionId: sessionId, cwd: cwd, account: account)
        let fm = FileManager.default
        if fm.fileExists(atPath: expected) { return expected }
        if let known = movedTranscripts[sessionId], fm.fileExists(atPath: known) { return known }
        let projects = account.configDir.appendingPathComponent("projects").path
        let found = ((try? fm.contentsOfDirectory(atPath: projects)) ?? []).lazy
            .map { "\(projects)/\($0)/\(sessionId).jsonl" }.first { fm.fileExists(atPath: $0) }
        movedTranscripts[sessionId] = found
        return found ?? expected
    }
    /// Touched only where listings are read (the probe's queue, or the CLI's one thread).
    private static var movedTranscripts: [SessionID: String] = [:]

    /// When the conversation began: the first time its transcript names.
    static func beganAt(_ path: String) -> Date? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        for line in h.readData(ofLength: 256 * 1024).split(separator: 0x0A) {
            if let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
               let at = (obj["timestamp"] as? String).flatMap(iso.date(from:)) { return at }
        }
        return nil
    }

    /// Where Claude Code keeps a session's transcript: projects/<cwd with non-alphanumerics as "-">/<id>.jsonl.
    static func defaultPath(sessionId: SessionID, cwd: String, account: Account) -> String {
        let slug = String(cwd.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
        return account.configDir.appendingPathComponent("projects/\(slug)/\(sessionId).jsonl").path
    }
}
