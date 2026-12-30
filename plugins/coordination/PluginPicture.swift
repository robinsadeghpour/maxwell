import Foundation

/// Everything the plugin shows, worked out from one read of the board.
struct PluginPicture {
    let repositories: [PluginRepository]

    /// Overlaps with someone at work in them right now: the ones worth a look.
    var liveOverlaps: Int { repositories.flatMap(\.overlaps).filter(\.isLive).count }

    /// When the next session or claim lapses, which changes the picture without anyone writing.
    let nextExpiry: Double?

    /// Each repository under the name it is shown by, always in the same order.
    var titled: [(title: String, repository: PluginRepository)] {
        let names = Dictionary(grouping: repositories, by: \.name)
        return repositories
            .map { (title: names[$0.name, default: []].count > 1 ? $0.longName : $0.name, repository: $0) }
            .sorted { ($0.title, $0.repository.key) < ($1.title, $1.repository.key) }
    }
}

/// Every session Maxwell has told of, recognised by id wherever it is now: one that moved to
/// another folder still holds what it claimed before.
struct PluginSessionIndex {
    let known: [String: PluginSession]
    let ended: [String: PluginSession]
    /// The ids of the known sessions whose folder is in each repository, by the repository's key.
    let here: [String: Set<String>]

    func origin(_ id: String) -> PluginHolder.Origin {
        known[id].map(PluginHolder.Origin.maxwell) ?? ended[id].map(PluginHolder.Origin.ended) ?? .outside
    }
}

/// One agent in one repository: a session Maxwell shows, one it saw end, or one from elsewhere.
struct PluginHolder {
    enum Origin {
        case maxwell(PluginSession), ended(PluginSession), outside
    }

    let id: String
    let origin: Origin
    /// Nil for a session that is working but isn't on the board.
    let member: Member?

    var files: [String] { member?.paths ?? [] }

    /// Maxwell sees its own sessions live, so its word beats the board's.
    var isWorking: Bool {
        switch origin {
        case .maxwell(let session): return session.isWorking
        case .ended: return false
        case .outside: return member?.phase == "working"
        }
    }

    var session: PluginSession? {
        if case .maxwell(let session) = origin { return session }
        return nil
    }

    /// "Billing totals" for a session of Maxwell's, "Codex" for anyone else.
    var name: String {
        switch origin {
        case .maxwell(let session), .ended(let session): return session.title
        case .outside: return tool
        }
    }

    /// The board's text comes from other programs: one short clean line, whatever they wrote.
    var tool: String {
        let word = PlainText.line(member?.tool ?? "", limit: 32)
        return word.isEmpty ? "Agent" : word.prefix(1).uppercased() + word.dropFirst()
    }

    var summary: String { PlainText.line(member?.summary ?? "", limit: 80) }
}

/// Files the same agents hold at the same time.
struct PluginOverlap {
    let files: [String]
    let holders: [PluginHolder]

    var isLive: Bool { holders.contains(where: \.isWorking) }
}

struct PluginRepository {
    let key: String
    /// Agents holding files or at work, the working ones first. An open session that does neither
    /// is left out: it is in Maxwell's own list already.
    let holders: [PluginHolder]
    let overlaps: [PluginOverlap]

    init(key: String, members: [Member], sessions: PluginSessionIndex) {
        self.key = key
        let here = sessions.here[key] ?? []
        let onBoard = members.map { PluginHolder(id: $0.id, origin: sessions.origin($0.id), member: $0) }
        let offBoard = here.subtracting(members.map(\.id)).map { PluginHolder(id: $0, origin: sessions.origin($0), member: nil) }
        // Without files, a session of Maxwell's that moved on is at work there, not here.
        let isHere = { (holder: PluginHolder) in holder.session == nil || here.contains(holder.id) }
        holders = (onBoard + offBoard).filter { !$0.files.isEmpty || ($0.isWorking && isHere($0)) }.sorted {
            ($0.isWorking ? 0 : 1, $0.name, $0.id) < ($1.isWorking ? 0 : 1, $1.name, $1.id)
        }
        overlaps = Self.overlaps(members, holders)
    }

    /// The board says which paths meet; paths held by the same agents become one overlap.
    private static func overlaps(_ members: [Member], _ holders: [PluginHolder]) -> [PluginOverlap] {
        let together = Dictionary(grouping: Conflict.among(members), by: \.members)
        return together.map { ids, conflicts in
            PluginOverlap(files: conflicts.map(\.path), holders: holders.filter { ids.contains($0.id) })
        }.sorted { ($0.isLive ? 0 : 1, $0.files.first ?? "") < ($1.isLive ? 0 : 1, $1.files.first ?? "") }
    }

    /// "acme" for `/code/acme/.git`, `/code/acme.git` and `/code/other/.git/modules/acme`.
    var name: String { Self.names(key).last ?? "Repository" }

    /// "work/acme", for when two repositories share a name.
    var longName: String { Self.names(key).suffix(2).joined(separator: "/") }

    private static func names(_ key: String) -> [String] {
        var parts = key.split(separator: "/").map(String.init)
        if parts.last == ".git" { parts.removeLast() }
        if let last = parts.last, last.hasSuffix(".git") { parts[parts.count - 1] = String(last.dropLast(4)) }
        return parts.map { PlainText.line($0, limit: 60) }
    }
}
