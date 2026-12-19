import Foundation

/// Which login a conversation belongs to. Since Claude Code 2.1.352 every start writes a
/// `session-owner` record into the transcript, and resuming under another login (or an API key)
/// first asks "This session belongs to another account", then whether to share its history,
/// files Claude read included, with that account. A background session sits on that question
/// until somebody attaches.
enum SessionOwner {
    /// The login the conversation last ran under, or nil when its transcript has no owner record
    /// (written before 2.1.352): then Claude Code doesn't ask.
    static func login(transcript: String, window: UInt64 = 1024 * 1024) -> String? {
        guard let h = FileHandle(forReadingAtPath: transcript) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        var start = size > window ? size - window : 0
        while true {
            try? h.seek(toOffset: start)
            let data = (try? h.readToEnd()) ?? Data()
            if let owner = lastOwner(in: data) { return owner }
            if start == 0 { return nil }
            start = 0
        }
    }

    static func lastOwner(in data: Data) -> String? {
        let marker = Data("session-owner".utf8)
        for line in data.split(separator: 0x0A).reversed() where line.range(of: marker) != nil {
            if let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any], obj["type"] as? String == "session-owner",
               let id = obj["accountUuid"] as? String { return id }
        }
        return nil
    }

    /// The login a config file (`.claude.json`) is signed in with; nil when it has none (an API key, or logged out).
    static func login(configFile: URL) -> String? {
        guard let data = FileManager.default.contents(atPath: configFile.path),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (j["oauthAccount"] as? [String: Any])?["accountUuid"] as? String
    }

    /// The accounts where continuing a conversation owned by `owner` would stop on that question.
    static func asking(owner: String?, among accounts: [Account], login: (Account) -> String?) -> Set<AccountID> {
        guard let owner else { return [] }
        return Set(accounts.filter { login($0) != owner }.map(\.id))
    }
}
