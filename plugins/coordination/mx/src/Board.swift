import Foundation

/// Who is working in each repository and on which files, shared by every session of this user.
/// It informs and never locks: a claim another session already holds is recorded all the same.
final class Board {
    static let memberLifetime: Double = 2 * 3600
    static let phases = ["working", "idle"]
    private static let maxClaims = 200
    private static let maxMembers = 200

    let database: Database

    /// `busyMillis` is how long a read or write waits for other sessions before it gives up.
    init(busyMillis: Int32 = 3000) throws {
        database = try Database(path: try PrivateState.prepareFile(), busyMillis: busyMillis)
        try prepareTables()
    }

    /// Records that a session is active. Empty `paths` keeps its claims and others add to them;
    /// a nil `summary` or empty `tool` keeps what is there. A claim lapses two hours after the
    /// last touch that named it, however long the session itself stays.
    func touch(_ workspace: Workspace, id: String, tool: String, summary: String?, phase: String, paths: [String]) throws {
        try Self.checkID(id)
        guard Self.phases.contains(phase) else { throw CoordinationError("A session is working or idle, not \(PlainText.line(phase, limit: 40)).") }
        guard paths.count <= Self.maxClaims else { throw CoordinationError("Too many paths at once. Claim their folder instead.") }
        guard paths.allSatisfy(ClaimPath.isValid) else { throw CoordinationError("Claimed paths have to be inside the repository, relative to its root.") }
        let now = Date().timeIntervalSince1970
        try database.transaction {
            try prune(now)
            try database.run("""
                INSERT INTO members (repo, id, tool, summary, phase, updated)
                VALUES (?1, ?2, CASE ?3 WHEN '' THEN 'agent' ELSE ?3 END, COALESCE(?4, ''), ?5, ?6)
                ON CONFLICT (repo, id) DO UPDATE SET
                    tool = CASE ?3 WHEN '' THEN tool ELSE ?3 END,
                    summary = COALESCE(?4, summary), phase = ?5, updated = ?6
                """, [.text(workspace.key), .text(id), .text(PlainText.line(tool, limit: 32)),
                      summary.map { .text(PlainText.line($0, limit: 200)) } ?? .null, .text(phase), .number(now)])
            for path in paths {
                let folded = ClaimPath.folded(path)
                try database.run("""
                    INSERT INTO claims (repo, id, folded, path, updated) VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT (repo, id, folded) DO UPDATE SET path = excluded.path, updated = excluded.updated
                    """, [.text(workspace.key), .text(id), .text(folded), .text(folded.isEmpty ? "." : path), .number(now)])
            }
            try trim(workspace, id: id)
        }
    }

    /// Takes a session and its claims off the board.
    func leave(_ workspace: Workspace, id: String) throws {
        try database.transaction {
            for table in ["claims", "members"] {
                try database.run("DELETE FROM \(table) WHERE repo = ? AND id = ?", [.text(workspace.key), .text(id)])
            }
        }
    }

    /// Takes a session that ended off the board of every repository it worked in.
    func leaveEverywhere(id: String) throws {
        try database.transaction {
            for table in ["claims", "members"] { try database.run("DELETE FROM \(table) WHERE id = ?", [.text(id)]) }
        }
    }

    /// A finished turn is finished in every repository it edited. When the session was last seen
    /// in each stays as it was, so this keeps nothing on a board longer.
    func idleEverywhere(id: String) throws {
        try database.transaction {
            try prune(Date().timeIntervalSince1970)
            try database.run("UPDATE members SET phase = 'idle' WHERE id = ?", [.text(id)])
        }
    }

    /// Everyone active in this repository, the most recent first.
    func members(_ workspace: Workspace) throws -> [Member] {
        let cutoff = Date().timeIntervalSince1970 - Self.memberLifetime
        let rows = try database.query("""
            SELECT m.id, m.tool, m.summary, m.phase, m.updated, c.path
            FROM members m LEFT JOIN claims c ON c.repo = m.repo AND c.id = m.id AND c.updated >= ?2
            WHERE m.repo = ?1 AND m.updated >= ?2 ORDER BY m.updated DESC, m.id, c.folded
            """, [.text(workspace.key), .number(cutoff)]) { row in
            Member(id: row.text(0), tool: row.text(1), summary: row.text(2), phase: row.text(3), updated: row.number(4),
                   paths: [row.text(5)].filter { !$0.isEmpty })
        }
        return rows.reduce(into: []) { members, row in
            if let last = members.last, last.id == row.id {
                members[members.count - 1] = last.with(paths: last.paths + row.paths)
            } else {
                members.append(row)
            }
        }
    }

    /// The sessions whose claims meet any of `paths`. Each comes back with only the claims that do.
    func overlaps(_ workspace: Workspace, paths: [String], excluding: String?) throws -> [Member] {
        let asked = PathIndex(paths)
        return try members(workspace).compactMap { member in
            guard member.id != excluding else { return nil }
            let shared = member.paths.filter(asked.meets)
            return shared.isEmpty ? nil : member.with(paths: shared)
        }
    }

    /// The repositories with someone active in them, by key.
    func activeKeys() throws -> [String] {
        let cutoff = Date().timeIntervalSince1970 - Self.memberLifetime
        return try database.query("SELECT DISTINCT repo FROM members WHERE updated >= ? ORDER BY repo", [.number(cutoff)]) { $0.text(0) }
    }

    /// When the claim that lapses next was last made, in any repository. Nil when nothing is claimed.
    func oldestClaimUpdate() throws -> Double? {
        let cutoff = Date().timeIntervalSince1970 - Self.memberLifetime
        return try database.query("""
            SELECT c.updated FROM claims c JOIN members m ON m.repo = c.repo AND m.id = c.id
            WHERE c.updated >= ?1 AND m.updated >= ?1 ORDER BY c.updated LIMIT 1
            """, [.number(cutoff)]) { $0.number(0) }.first
    }

    static func checkID(_ id: String) throws {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:-")
        guard (1...128).contains(id.utf8.count), !id.hasPrefix("-"), id.unicodeScalars.allSatisfy(allowed.contains) else {
            throw CoordinationError("A session id is up to 128 letters, digits and . _ : -")
        }
    }

    /// Drops what has expired, in every repository. Call it inside a write.
    func prune(_ now: Double) throws {
        let cutoff = SQLValue.number(now - Self.memberLifetime)
        try database.run("""
            DELETE FROM claims WHERE updated < ?1
            OR EXISTS (SELECT 1 FROM members m WHERE m.repo = claims.repo AND m.id = claims.id AND m.updated < ?1)
            """, [cutoff])
        try database.run("DELETE FROM members WHERE updated < ?", [cutoff])
        try database.run("DELETE FROM messages WHERE sent < ?", [.number(now - Self.messageLifetime)])
        try database.run("DELETE FROM decisions WHERE made < ?", [.number(now - Self.decisionLifetime)])
    }

    private func trim(_ workspace: Workspace, id: String) throws {
        let repo = SQLValue.text(workspace.key)
        try database.run("""
            DELETE FROM claims WHERE rowid IN (SELECT rowid FROM claims WHERE repo = ? AND id = ?
            ORDER BY updated DESC, rowid DESC LIMIT -1 OFFSET \(Self.maxClaims))
            """, [repo, .text(id)])
        try database.run("""
            DELETE FROM members WHERE rowid IN (SELECT rowid FROM members WHERE repo = ?
            ORDER BY updated DESC, rowid DESC LIMIT -1 OFFSET \(Self.maxMembers))
            """, [repo])
        try database.run("DELETE FROM claims WHERE repo = ? AND id NOT IN (SELECT id FROM members WHERE repo = claims.repo)", [repo])
    }

    private func prepareTables() throws {
        let version = { try self.database.query("PRAGMA user_version") { $0.integer(0) }.first ?? 0 }
        let current = 1
        if try version() == current { return }
        try database.transaction {
            let found = try version()
            if found == current { return }
            guard found == 0 else { throw CoordinationError("The shared state was written by a newer version of mx. Update this one.") }
            for table in [
                "members (repo TEXT, id TEXT, tool TEXT, summary TEXT, phase TEXT, updated REAL, PRIMARY KEY (repo, id))",
                "claims (repo TEXT, id TEXT, folded TEXT, path TEXT, updated REAL, PRIMARY KEY (repo, id, folded))",
                "messages (number INTEGER PRIMARY KEY, repo TEXT, recipient TEXT, sender TEXT, tool TEXT, text TEXT, sent REAL, unread INTEGER)",
                "decisions (number INTEGER PRIMARY KEY, repo TEXT, author TEXT, tool TEXT, text TEXT, made REAL)",
            ] { try database.run("CREATE TABLE \(table)") }
            try database.run("PRAGMA user_version = \(current)")
        }
    }
}

/// Paths to compare many claims with, folded once: what `ClaimPath.overlap` says of any of them.
private struct PathIndex {
    private var paths = Set<String>()
    /// Every path and every folder above one, "" being the whole repository.
    private var covering = Set<String>()

    init(_ asked: [String]) {
        for path in asked.map(ClaimPath.folded) {
            paths.insert(path)
            covering.formUnion(Self.upwards(path))
        }
    }

    func meets(_ claim: String) -> Bool {
        let claim = ClaimPath.folded(claim)
        return covering.contains(claim) || Self.upwards(claim).contains(where: paths.contains)
    }

    /// The whole repository, each folder on the way, and the path itself.
    private static func upwards(_ folded: String) -> [String] {
        var folder = "", found = [""]
        for part in ClaimPath.parts(folded) {
            folder += folder.isEmpty ? part : "/" + part
            found.append(folder)
        }
        return found
    }
}

extension Member {
    func with(paths: [String]) -> Member {
        Member(id: id, tool: tool, summary: summary, phase: phase, updated: updated, paths: paths)
    }
}
