import Foundation

/// A note one session left for another. It waits until the other asks for it, and it is only
/// ever information: nothing here runs it or hands it to an agent unasked.
struct Message: Codable {
    let from: String
    let tool: String
    let text: String
    let sent: Double
    let unread: Bool
}

/// Something settled that the other sessions in the repository should know.
struct Decision: Codable {
    let by: String
    let tool: String
    let text: String
    let made: Double
}

/// Text from other sessions, made safe to print: one line, so it can't pass for our own output.
enum PlainText {
    static func line(_ text: String, limit: Int) -> String {
        let clean = single(text)
        return clean.count <= limit ? clean : clean.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// For words that lose their meaning when cut: refuses instead.
    static func whole(_ text: String, limit: Int, what: String) throws -> String {
        let clean = single(text)
        guard !clean.isEmpty else { throw CoordinationError("\(what) is empty.") }
        guard clean.count <= limit, clean.utf8.count <= limit * 4 else { throw CoordinationError("\(what) is too long: \(limit) characters at most.") }
        return clean
    }

    private static func single(_ text: String) -> String {
        let spaced = text.unicodeScalars.map { ClaimPath.isUnprintable($0) ? " " : String($0) }.joined()
        return spaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

extension Board {
    static let messageLifetime: Double = 24 * 3600
    static let decisionLifetime: Double = 30 * 24 * 3600
    private static let maxUnread = 50
    private static let maxDecisions = 200
    private static let textLimit = 1000

    func send(_ workspace: Workspace, from sender: String, tool: String, to recipient: String, text: String) throws {
        try Self.checkID(sender)
        let text = try PlainText.whole(text, limit: Self.textLimit, what: "The message")
        let now = Date().timeIntervalSince1970
        try database.transaction {
            try prune(now)
            guard try unreadCount(workspace, id: recipient) < Self.maxUnread else {
                throw CoordinationError("That session has \(Self.maxUnread) unread messages. Wait until it reads them.")
            }
            try database.run("INSERT INTO messages (repo, recipient, sender, tool, text, sent, unread) VALUES (?, ?, ?, ?, ?, ?, 1)",
                             [.text(workspace.key), .text(recipient), .text(sender), .text(PlainText.line(tool.isEmpty ? "agent" : tool, limit: 32)), .text(text), .number(now)])
            try database.run("""
                DELETE FROM messages WHERE unread = 0 AND number IN (SELECT number FROM messages WHERE repo = ? AND recipient = ?
                ORDER BY number DESC LIMIT -1 OFFSET \(Self.maxUnread * 2))
                """, [.text(workspace.key), .text(recipient)])
        }
    }

    /// The session's messages, oldest first, marked read as they are handed over.
    func inbox(_ workspace: Workspace, id: String, includingRead: Bool) throws -> [Message] {
        let owner: [SQLValue] = [.text(workspace.key), .text(id)]
        return try database.transaction {
            try prune(Date().timeIntervalSince1970)
            let messages = try database.query("""
                SELECT sender, tool, text, sent, unread FROM messages
                WHERE repo = ? AND recipient = ? AND (unread = 1 OR ?) ORDER BY number
                """, owner + [.integer(includingRead ? 1 : 0)]) { row in
                Message(from: row.text(0), tool: row.text(1), text: row.text(2), sent: row.number(3), unread: row.integer(4) == 1)
            }
            try database.run("UPDATE messages SET unread = 0 WHERE repo = ? AND recipient = ?", owner)
            return messages
        }
    }

    func unreadCount(_ workspace: Workspace, id: String) throws -> Int {
        let oldest = Date().timeIntervalSince1970 - Self.messageLifetime
        return try database.query("SELECT COUNT(*) FROM messages WHERE repo = ? AND recipient = ? AND unread = 1 AND sent >= ?",
                                  [.text(workspace.key), .text(id), .number(oldest)]) { $0.integer(0) }.first ?? 0
    }

    func decide(_ workspace: Workspace, by author: String, tool: String, text: String) throws {
        try Self.checkID(author)
        let text = try PlainText.whole(text, limit: Self.textLimit, what: "The decision")
        let now = Date().timeIntervalSince1970
        try database.transaction {
            try prune(now)
            try database.run("INSERT INTO decisions (repo, author, tool, text, made) VALUES (?, ?, ?, ?, ?)",
                             [.text(workspace.key), .text(author), .text(PlainText.line(tool.isEmpty ? "agent" : tool, limit: 32)), .text(text), .number(now)])
            try database.run("""
                DELETE FROM decisions WHERE number IN (SELECT number FROM decisions WHERE repo = ?
                ORDER BY number DESC LIMIT -1 OFFSET \(Self.maxDecisions))
                """, [.text(workspace.key)])
        }
    }

    /// Decisions made in the last `seconds`, the newest first.
    func decisions(_ workspace: Workspace, last seconds: Double) throws -> [Decision] {
        let oldest = Date().timeIntervalSince1970 - min(seconds, Self.decisionLifetime)
        return try database.query("SELECT author, tool, text, made FROM decisions WHERE repo = ? AND made >= ? ORDER BY number DESC",
                                  [.text(workspace.key), .number(oldest)]) { row in
            Decision(by: row.text(0), tool: row.text(1), text: row.text(2), made: row.number(3))
        }
    }
}
