import Foundation

/// `mx hook claude` and `mx hook codex`: one hook payload on stdin, recorded on the board.
///
/// A hook must never get in the way of the session that runs it. Anything unexpected (another
/// tool, a payload it can't read, no repository, a busy board) ends silently with exit code 0,
/// and the only thing it ever prints is advice before an edit another session's claims overlap.
enum CoordinationHook {
    /// How long one read or write waits for other sessions. The edit waits with it, so not for long.
    private static let busyMillis: Int32 = 300

    static func run(tool: String) -> Int32 {
        signal(SIGPIPE, SIG_IGN)
        guard let agent = HookAgent(rawValue: tool), isatty(STDIN_FILENO) == 0,
              let input = try? FileHandle.standardInput.readToEnd(),
              let payload = HookPayload(input, agent: agent),
              let advice = try? record(payload) else { return 0 }
        try? FileHandle.standardOutput.write(contentsOf: advice)
        return 0
    }

    /// Puts what the payload says on the board. Returns the hook output to print, if any.
    private static func record(_ payload: HookPayload) throws -> Data? {
        guard let change = payload.change else { return nil }
        let paths = HookPaths(cwd: payload.cwd)
        switch change {
        case .left:
            // The session may have edited in several repositories, and its folder may be gone.
            try Board(busyMillis: busyMillis).leaveEverywhere(id: payload.sessionId)
        case .phase(.idle):
            let board = try Board(busyMillis: busyMillis)
            try board.idleEverywhere(id: payload.sessionId)
            if let home = paths.home { try touch(board, home, payload, .idle, []) }
        case .phase(.working):
            guard let home = paths.home else { return nil }
            try touch(Board(busyMillis: busyMillis), home, payload, .working, [])
        case .edited(let files):
            _ = try claim(files, paths, payload)
        case .willEdit(let files):
            // Claim before looking: of two sessions starting the same edit at once, at least one sees the other.
            guard let (board, groups) = try claim(files, paths, payload) else { return nil }
            return try advice(board, groups, home: paths.home, payload)
        }
        return nil
    }

    /// Each file goes on its own repository's board. The session's own repository also hears that
    /// it is working, and nothing about files elsewhere.
    private static func claim(_ files: [String], _ paths: HookPaths, _ payload: HookPayload) throws -> (Board, [HookPaths.Group])? {
        let groups = paths.groups(files)
        guard paths.home != nil || !groups.isEmpty else { return nil }
        let board = try Board(busyMillis: busyMillis)
        if let home = paths.home, !groups.contains(where: { $0.workspace.key == home.key }) {
            try touch(board, home, payload, .working, [])
        }
        for group in groups { try touch(board, group.workspace, payload, .working, group.paths) }
        return (board, groups)
    }

    /// The board takes a limited number of paths at a time, and one patch can name more.
    private static let pathsPerTouch = 100

    private static func touch(_ board: Board, _ workspace: Workspace, _ payload: HookPayload,
                              _ phase: HookPhase, _ paths: [String]) throws {
        for start in stride(from: 0, to: max(paths.count, 1), by: pathsPerTouch) {
            try board.touch(workspace, id: payload.sessionId, tool: payload.agent.rawValue, summary: nil,
                            phase: phase.rawValue, paths: Array(paths.dropFirst(start).prefix(pathsPerTouch)))
        }
    }

    /// Overlaps are looked up and worded one repository at a time, so a claim in one never counts
    /// against a file of the same name in another.
    private static func advice(_ board: Board, _ groups: [HookPaths.Group], home: Workspace?, _ payload: HookPayload) throws -> Data? {
        let found = try groups.compactMap { group -> Data? in
            let others = try board.overlaps(group.workspace, paths: group.paths, excluding: payload.sessionId)
            guard !others.isEmpty else { return nil }
            if group.workspace.key == home?.key { return HookAdvice.output(editing: group.paths, others: others) }
            // Outside the session's own repository, a path starts with the name of its checkout.
            let name = (group.workspace.root as NSString).lastPathComponent + "/"
            return HookAdvice.output(editing: group.paths.map { name + $0 },
                                     others: others.map { $0.with(paths: $0.paths.map { name + $0 }) })
        }
        return found.count > 1 ? joined(found) : found.first
    }

    private struct Output: Codable {
        struct Specific: Codable {
            let hookEventName: String
            let additionalContext: String
        }
        let hookSpecificOutput: Specific
    }

    /// One hook run prints one JSON object, however many repositories it speaks of.
    private static func joined(_ outputs: [Data]) -> Data? {
        let parts = outputs.compactMap { try? JSONDecoder().decode(Output.self, from: $0).hookSpecificOutput }
        guard let first = parts.first else { return nil }
        let context = parts.map(\.additionalContext).joined(separator: " ")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let output = Output(hookSpecificOutput: .init(hookEventName: first.hookEventName, additionalContext: context))
        return (try? encoder.encode(output)).map { $0 + Data("\n".utf8) }
    }
}
