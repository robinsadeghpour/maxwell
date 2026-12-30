import Foundation

/// The picture in Maxwell's words (docs/plugins.md): overlaps first, then each repository's agents.
enum PluginPanel {
    private static let refresh = ["action": "refresh", "title": "Refresh"]

    static func view(_ picture: PluginPicture) -> [String: Any] {
        let titled = picture.titled
        let overlaps = titled.flatMap { entry in entry.repository.overlaps.map { overlapRow($0, in: entry.title, entry.repository.key) } }
        let live = overlaps.filter(\.isLive).map(\.row), quiet = overlaps.filter { !$0.isLive }.map(\.row)
        var sections: [[String: Any]] = []
        if !overlaps.isEmpty { sections.append(["title": "Overlaps  \(overlaps.count)", "rows": live + quiet]) }
        for entry in titled where !entry.repository.holders.isEmpty {
            let contested = Set(entry.repository.overlaps.flatMap(\.holders).map(\.id))
            sections.append(["title": entry.title, "rows": entry.repository.holders.map {
                holderRow($0, overlaps: contested.contains($0.id), entry.repository.key)
            }])
        }
        guard sections.isEmpty else { return ["type": "list", "sections": sections] }
        return ["type": "empty", "title": "No agent holds any files.", "body": "Files show here once an agent claims or edits them.",
                "action": refresh]
    }

    static func unreadable(_ error: Error) -> [String: Any] {
        ["type": "empty", "title": "Can't read the board.", "body": error.localizedDescription, "action": refresh]
    }

    /// The toast after a manual refresh.
    static func summary(_ picture: PluginPicture) -> String {
        switch picture.liveOverlaps {
        case 0: return "No agent is working in another's files."
        case 1: return "1 overlap with someone working in it."
        case let count: return "\(count) overlaps with someone working in them."
        }
    }

    // MARK: rows

    private static func overlapRow(_ overlap: PluginOverlap, in repository: String, _ key: String) -> (isLive: Bool, row: [String: Any]) {
        let working = overlap.holders.filter(\.isWorking).count
        var row: [String: Any] = [
            "id": "overlap:\(key):" + overlap.holders.map(\.id).joined(separator: "+"),
            "title": files(overlap.files, showing: 1),
            "subtitle": "\(list(overlap.holders.map(\.name))) · \(repository)",
            "badge": ["text": working == 0 ? "idle" : "\(working) working", "tone": tone(overlap.isLive)],
        ]
        row["session"] = overlap.holders.compactMap(\.session).first?.id
        return (overlap.isLive, row)
    }

    private static func holderRow(_ holder: PluginHolder, overlaps: Bool, _ key: String) -> [String: Any] {
        let held = holder.files.isEmpty ? "no files yet" : files(holder.files, showing: 2)
        var row: [String: Any] = ["id": "agent:\(key):\(holder.id)", "title": holder.name]
        switch holder.origin {
        case .maxwell(let session):
            row["session"] = session.id
            row["subtitle"] = held
        case .ended:
            row["subtitle"] = "Closed · \(held)"
        case .outside:
            if !holder.summary.isEmpty { row["title"] = holder.summary }
            row["subtitle"] = "\(holder.tool), outside Maxwell · \(held)"
        }
        if holder.session?.phase == .needsYou { row["status"] = "needsYou" } else if holder.isWorking { row["status"] = "inSession" }
        if overlaps { row["badge"] = ["text": "overlap", "tone": tone(holder.isWorking)] }
        return row
    }

    // MARK: badges

    private typealias Found = (repository: String, overlap: PluginOverlap)

    /// One note for each of Maxwell's sessions in an overlap, however many repositories it has
    /// overlaps in: a second note would replace the first. The others get none.
    static func notes(_ picture: PluginPicture) -> [String: [String: Any]] {
        var found: [String: [Found]] = [:]
        for (title, repository) in picture.titled {
            for overlap in repository.overlaps {
                for session in overlap.holders.compactMap(\.session) { found[session.id, default: []].append((title, overlap)) }
            }
        }
        return Dictionary(uniqueKeysWithValues: found.map { id, list in (id, note(id, list)) })
    }

    private static func note(_ session: String, _ found: [Found]) -> [String: Any] {
        // One with somebody at work in it names the badge, whichever repository it is in.
        let found = found.filter { $0.overlap.isLive } + found.filter { !$0.overlap.isLive }
        let inSeveral = Set(found.map(\.repository)).count > 1
        let fields = found.map { repository, overlap -> [String: Any] in
            let others = overlap.holders.filter { $0.id != session }.map { $0.isWorking ? "\($0.name) (working)" : $0.name }
            let held = files(overlap.files, showing: 3)
            return ["label": list(others), "value": inSeveral ? "\(repository): \(held)" : held]
        }
        let overlaps = found.map(\.overlap)
        let paths = overlaps.flatMap(\.files)
        let badge: [String: Any] = [
            "text": "overlap · " + files(paths.map(lastName), showing: 1),
            "tone": tone(overlaps.contains(where: \.isLive)),
            "tooltip": "Other agents hold these files too",
        ]
        return ["session": session, "badges": [badge], "fields": fields]
    }

    // MARK: words

    private static func tone(_ live: Bool) -> String { live ? "warn" : "neutral" }

    private static func lastName(_ path: String) -> String { path.split(separator: "/").last.map(String.init) ?? path }

    private static func files(_ paths: [String], showing limit: Int) -> String {
        let shown = paths.prefix(limit).map { $0 == "." ? "the whole repository" : PlainText.line($0, limit: 120) }
        return shown.joined(separator: ", ") + (paths.count > limit ? " +\(paths.count - limit)" : "")
    }

    private static func list(_ names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}
