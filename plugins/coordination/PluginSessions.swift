import Foundation

/// The few fields of a Maxwell session the plugin needs. Messages, questions and transcript paths
/// are dropped here. The title is only ever shown back in Maxwell; it never reaches the board.
struct PluginSession: Equatable {
    enum Phase: Equatable {
        case working, needsYou, yourTurn, limited, ended, unknown(String)

        init(_ name: String) {
            switch name {
            case "working": self = .working
            case "needsYou": self = .needsYou
            case "yourTurn": self = .yourTurn
            case "limited": self = .limited
            case "ended": self = .ended
            default: self = .unknown(name)
            }
        }
    }

    let id: String
    let title: String
    let folder: String
    let branch: String?
    let phase: Phase
    let lastEventAt: Double
    let recentlyClosed: Bool

    init?(_ fields: [String: Any]) {
        guard let id = fields["id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        let names = [fields["title"], fields["name"]].compactMap { $0 as? String }
        title = names.first { !$0.isEmpty } ?? "Session"
        folder = fields["cwd"] as? String ?? ""
        branch = fields["branch"] as? String
        phase = Phase(fields["phase"] as? String ?? "")
        lastEventAt = (fields["lastEventAt"] as? String).flatMap(Self.time) ?? 0
        recentlyClosed = fields["group"] as? String == "recentlyClosed"
    }

    var isOver: Bool { phase == .ended || recentlyClosed }

    /// In the middle of a turn. One waiting for an answer goes on with its files once it gets it.
    var isWorking: Bool { phase == .working || phase == .needsYou }

    /// The board's two words for it.
    var boardPhase: String { isWorking ? "working" : "idle" }

    private static func time(_ text: String) -> Double? {
        let format = ISO8601DateFormatter()
        if let date = format.date(from: text) { return date.timeIntervalSince1970 }
        format.formatOptions.insert(.withFractionalSeconds)
        return format.date(from: text)?.timeIntervalSince1970
    }
}

/// One `sessions/changed`: every session when full, otherwise the changed ones and the ids gone.
struct PluginSessions {
    let isFull: Bool
    let sessions: [PluginSession]
    let removed: [String]

    init(_ params: [String: Any]) {
        isFull = params["full"] as? Bool ?? false
        sessions = (params["sessions"] as? [[String: Any]] ?? []).compactMap(PluginSession.init)
        removed = params["removed"] as? [String] ?? []
    }
}
