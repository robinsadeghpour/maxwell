import Foundation

/// The session running the command, when it can be told.
private struct Caller {
    let id: String?
    let tool: String
    private let unclear: Bool

    init(_ options: Options, environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        func set(_ name: String) -> String? { environment[name].flatMap { $0.isEmpty ? nil : $0 } }
        let sessions = [("CODEX_THREAD_ID", AgentTool.codex), ("CLAUDE_CODE_SESSION_ID", .claude)]
            .compactMap { name, tool in set(name).map { (id: $0, tool: tool) } }
        if let chosen = options.value("--id") ?? set("MX_AGENT_ID") {
            id = chosen
            tool = sessions.first { $0.id == chosen }?.tool.rawValue ?? ""
            unclear = false
        } else {
            // An agent started by another one inherits its variable, so with both set only the
            // processes above tell which of the two is running this.
            let nearest = sessions.count > 1 ? AgentTool.nearest() : sessions.first?.tool
            let session = sessions.first { $0.tool == nearest }
            id = session?.id
            tool = session?.tool.rawValue ?? ""
            unclear = session == nil && !sessions.isEmpty
        }
        if let id { try Board.checkID(id) }
    }

    func required() throws -> String {
        if let id { return id }
        guard unclear else { throw CoordinationError("Say which session this is with --id, or set MX_AGENT_ID.") }
        throw CoordinationError("One agent started another here, and mx can't tell which is asking. "
            + "In Claude Code add --id \"$CLAUDE_CODE_SESSION_ID\", in Codex add --id \"$CODEX_THREAD_ID\".")
    }
}

/// The coding agents mx knows, and how their processes look.
private enum AgentTool: String {
    case claude, codex

    /// The closest agent among the processes that led to this one. Nil when there is none, or when
    /// something nearer might be one but can't be read: a wrong session is worse than none.
    static func nearest() -> AgentTool? {
        var pid = getppid()
        for _ in 0..<64 where pid > 1 {
            guard let process = RunningProcess(pid) else { return nil }
            if let tool = AgentTool(process) { return tool }
            if process.launch.isEmpty, process.runsScripts || process.name.first?.isNumber == true { return nil }
            pid = process.parent
        }
        return nil
    }

    private init?(_ process: RunningProcess) {
        // The name alone misses Claude Code, whose program is named for its version, and either
        // agent installed with npm, which can be Node running a script.
        var programs = [process.name] + process.launch.prefix(1)
        if process.runsScripts {
            let arguments = process.launch.dropFirst()
            programs += arguments.prefix(1) + arguments.dropFirst().filter { !$0.hasPrefix("-") }.prefix(1)
        }
        guard let tool = programs.lazy.compactMap(AgentTool.init(program:)).first else { return nil }
        self = tool
    }

    private init?(program path: String) {
        let parts = path.split(separator: "/").map(String.init)
        guard let last = parts.last else { return nil }
        if ["claude", "claude.exe"].contains(last) || parts.suffix(2) == ["claude-code", "cli.js"]
            || parts.dropLast().suffix(2) == ["claude", "versions"] {
            self = .claude
        } else if ["codex", "codex.js"].contains(last) || last.hasPrefix("codex-aarch64") || last.hasPrefix("codex-x86_64") {
            self = .codex
        } else {
            return nil
        }
    }
}

/// What the system tells about a process. Its environment is never looked at.
private struct RunningProcess {
    let name: String
    let parent: pid_t
    /// The program's path, then its arguments. Empty when the system won't say, as in a sandbox.
    let launch: [String]

    var runsScripts: Bool { name.hasPrefix("node") || name == "bun" }

#if os(Linux)
    init?(_ pid: pid_t) {
        guard let status = Self.contents("/proc/\(pid)/status") else { return nil }
        // One "Field:<tab>value" a line. Linux escapes line breaks in the name, so it can't add a field.
        var fields: [String: String] = [:]
        for line in status.split(separator: UInt8(ascii: "\n")) {
            let pair = String(decoding: line, as: UTF8.self).split(separator: ":", maxSplits: 1)
            if pair.count == 2 { fields[String(pair[0])] = pair[1].trimmingCharacters(in: .whitespaces) }
        }
        guard let command = fields["Name"], let above = fields["PPid"].flatMap({ pid_t($0) }) else { return nil }
        parent = above
        launch = Self.launch(of: pid)
        // Newer Node goes by its main thread's name, so its program's name is only in its launch.
        name = command == "MainThread" ? launch.first?.split(separator: "/").last.map(String.init) ?? "node" : command
    }

    /// Linux keeps the arguments alone here, each ended by a zero byte. The first stands in for
    /// the program's path, which macOS puts before them.
    private static func launch(of pid: pid_t) -> [String] {
        guard let bytes = contents("/proc/\(pid)/cmdline"), let first = bytes.first, first != 0 else { return [] }
        let arguments = (bytes.last == 0 ? bytes.dropLast() : bytes[...])
            .split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        return arguments.prefix(1) + arguments
    }

    /// Read to the end, because files in /proc say their size is zero.
    private static func contents(_ path: String) -> [UInt8]? {
        let file = open(path, O_RDONLY | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var bytes: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(file, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { return nil }
            if count == 0 { return bytes }
            bytes += buffer.prefix(count)
        }
    }
#else
    init?(_ pid: pid_t) {
        var process = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &process, &size, nil, 0) == 0, size > 0 else { return nil }
        parent = process.kp_eproc.e_ppid
        name = withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        launch = Self.launch(of: pid)
    }

    /// The kernel's layout: how many arguments, the program's path, the arguments, the environment.
    private static func launch(of pid: pid_t) -> [String] {
        var query = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&query, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return [] }
        let count = max(0, Int(bytes.withUnsafeBytes { $0.load(as: Int32.self) }))
        return bytes[4..<size].split(separator: 0, maxSplits: count + 1).prefix(count + 1)
            .map { String(decoding: $0, as: UTF8.self) }
    }
#endif
}

/// The `mx` commands people and agents type.
struct Commands {
    private let board: Board
    private let workspace: Workspace
    private let folder: String
    private let options: Options
    private let caller: Caller

    static func run(_ arguments: [String]) -> Int32 {
        guard let name = arguments.first, !["help", "--help", "-h"].contains(name), arguments.dropFirst().first != "--help" else {
            print(help)
            return 0
        }
        do {
            guard let command = Command(rawValue: name) else { throw UsageError("There is no mx \(PlainText.line(name, limit: 40)).") }
            print(try Commands(command, Array(arguments.dropFirst())).answer(command))
            return 0
        } catch {
            FileHandle.standardError.write(Data("mx: \(error.localizedDescription)\n".utf8))
            return error is UsageError ? 2 : 1
        }
    }

    private init(_ command: Command, _ arguments: [String]) throws {
        options = try Options(arguments, for: command)
        caller = try Caller(options)
        folder = FileManager.default.currentDirectoryPath
        workspace = try Workspace.resolve(folder)
        board = try Board()
    }

    private func answer(_ command: Command) throws -> String {
        switch command {
        case .who: return try who()
        case .conflicts: return try conflicts()
        case .context: return try context()
        case .claim: return try claim()
        case .done: return try done()
        case .ask: return try ask()
        case .inbox: return try inbox()
        case .decisions: return try decisions()
        case .decide: return try decide()
        }
    }

    private func reply(_ value: some Encodable, _ text: () throws -> String) throws -> String {
        guard options.has("--json") else { return try text() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    // MARK: Who and where

    private func who() throws -> String {
        let everyone = try board.members(workspace)
        let shown = try options.value("--file").map { try board.overlaps(workspace, paths: asked($0, everyone), excluding: nil) } ?? everyone
        return try reply(["members": shown]) {
            if shown.isEmpty { return options.value("--file") == nil ? "No active sessions here." : "Nobody is on that file." }
            return describe(shown, among: everyone).joined(separator: "\n")
        }
    }

    private func conflicts() throws -> String {
        let everyone = try board.members(workspace)
        let found = Conflict.among(everyone)
        return try reply(["conflicts": found]) {
            if found.isEmpty { return "No file is being changed twice." }
            return found.map { conflict in
                conflict.path + ": " + conflict.members.map { Report.name($0, among: everyone, you: caller.id) }.joined(separator: ", ")
            }.joined(separator: "\n")
        }
    }

    private struct Context: Encodable {
        let sessions: [Member]
        let decisions: [Decision]
        let unread: Int
    }

    private func context() throws -> String {
        let everyone = try board.members(workspace)
        let relevant = options.has("--relevant"), file = options.value("--file")
        if relevant, file == nil { _ = try caller.required() }
        var focus = try file.map { try asked($0, everyone) } ?? []
        if relevant { focus += everyone.first { $0.id == caller.id }?.paths ?? [] }
        let narrowed = relevant || file != nil
        let found = Context(
            sessions: narrowed ? try board.overlaps(workspace, paths: focus, excluding: caller.id) : everyone.filter { $0.id != caller.id },
            decisions: narrowed ? [] : Array(try board.decisions(workspace, last: 86400).prefix(5)),
            unread: try caller.id.map { try board.unreadCount(workspace, id: $0) } ?? 0)
        return try reply(found) {
            var lines: [String] = []
            if !found.sessions.isEmpty {
                lines.append(narrowed ? "Other sessions are changing the same files:" : "Other sessions in this repository:")
                lines += describe(found.sessions, among: everyone)
            }
            if !found.decisions.isEmpty { lines += ["Decided in the last day:"] + found.decisions.map { decided($0, everyone) } }
            if !lines.isEmpty { lines.append(Report.caution) }
            if found.unread > 0 { lines.append("Unread messages: \(found.unread). Read them with: mx inbox") }
            return lines.isEmpty && !narrowed ? "You're the only session here." : lines.joined(separator: "\n")
        }
    }

    // MARK: Saying what you do

    private struct Claimed: Encodable {
        let claimed: [String]
        let overlaps: [Member]
    }

    private func claim() throws -> String {
        let id = try caller.required()
        let paths = try options.words.map(typed)
        guard !paths.isEmpty || options.value("--summary") != nil else { throw UsageError("Name the files you're changing, or give a --summary.") }
        try board.touch(workspace, id: id, tool: caller.tool, summary: options.value("--summary"), phase: "working", paths: paths)
        let result = Claimed(claimed: paths, overlaps: try board.overlaps(workspace, paths: paths, excluding: id))
        return try reply(result) {
            let noted = paths.isEmpty ? "Summary saved." : "Claimed \(paths.joined(separator: ", "))."
            if result.overlaps.isEmpty { return noted }
            return ([noted + " Also being changed by:"] + describe(result.overlaps, among: try board.members(workspace))
                + ["Nothing is locked. Settle it with: mx ask <id> <message>"]).joined(separator: "\n")
        }
    }

    private func done() throws -> String {
        try board.leave(workspace, id: try caller.required())
        return try reply(["done": true]) { "Your claims are released." }
    }

    private func decide() throws -> String {
        try board.decide(workspace, by: try caller.required(), tool: caller.tool, text: options.words.joined(separator: " "))
        return try reply(["decided": true]) { "Saved for the other sessions in this repository." }
    }

    private func decisions() throws -> String {
        let made = try board.decisions(workspace, last: try Options.seconds(options.value("--since") ?? "24h"))
        return try reply(["decisions": made]) {
            if made.isEmpty { return "Nothing decided in that time." }
            let everyone = try board.members(workspace)
            return (made.map { decided($0, everyone) } + [Report.caution]).joined(separator: "\n")
        }
    }

    // MARK: Messages

    private func ask() throws -> String {
        let id = try caller.required()
        guard let wanted = options.words.first, options.words.count > 1 else { throw UsageError("Write it as: mx ask <id> <message>") }
        let members = try board.members(workspace)
        let matches = members.contains { $0.id == wanted } ? [wanted] : members.map(\.id).filter { wanted.count >= 4 && $0.hasPrefix(wanted) }
        guard let recipient = matches.first else { throw CoordinationError("No active session here has that id. See: mx who") }
        guard matches.count == 1 else { throw CoordinationError("Several sessions start with that id. Type more of it.") }
        guard recipient != id else { throw CoordinationError("That's this session.") }
        try board.send(workspace, from: id, tool: caller.tool, to: recipient, text: options.words.dropFirst().joined(separator: " "))
        // The other session can only answer someone who is on the board.
        try board.touch(workspace, id: id, tool: caller.tool, summary: nil, phase: "working", paths: [])
        return try reply(["sent": recipient]) { "Left for \(Report.name(recipient, among: members, you: nil)). It sees it when it runs: mx inbox" }
    }

    private func inbox() throws -> String {
        let messages = try board.inbox(workspace, id: try caller.required(), includingRead: options.has("--all"))
        return try reply(["messages": messages]) {
            if messages.isEmpty { return options.has("--all") ? "No messages in the last day." : "No new messages." }
            let everyone = try board.members(workspace)
            return (messages.map { message in
                "\(Report.name(message.from, among: everyone, you: caller.id)) \(message.tool), \(Report.ago(message.sent)): \"\(message.text)\""
            } + [Report.caution, "Answer with: mx ask <id> <message>"]).joined(separator: "\n")
        }
    }

    // MARK: Paths as typed

    /// Relative to the folder the command runs in, as the shell completes it, or else to the
    /// root, as mx prints it.
    private func typed(_ path: String) throws -> String {
        // An empty path stays empty, to be refused: joined to the folder it would claim all of it.
        let here = path.isEmpty || path.hasPrefix("/") ? path : folder + "/" + path
        let fromRoot = Workspace.truePath(here) == nil && Workspace.truePath(workspace.root + "/" + path) != nil
        return try workspace.relative(fromRoot ? path : here)
    }

    /// The path a question is about. One that isn't on disk can also be the end of a claimed path.
    private func asked(_ path: String, _ members: [Member]) throws -> [String] {
        let exact = try typed(path)
        guard !path.hasPrefix("/"), Workspace.truePath(workspace.root + "/" + exact) == nil else { return [exact] }
        return [exact] + members.flatMap(\.paths).filter { ClaimPath.ends($0, with: path) }
    }

    private func describe(_ members: [Member], among everyone: [Member]) -> [String] {
        members.map { Report.line($0, among: everyone, you: caller.id) }
    }

    private func decided(_ decision: Decision, _ everyone: [Member]) -> String {
        "\(Report.name(decision.by, among: everyone, you: caller.id)), \(Report.ago(decision.made)): \"\(decision.text)\""
    }

    static let help = """
        mx: what the other coding sessions in this repository are doing.
        The board is local. Nothing is locked, and no message runs by itself.

          mx who [--file path]                    active sessions, or those on one file
          mx conflicts                            files more than one session is changing
          mx context [--relevant] [--file path]   the other sessions, recent decisions, unread count
                                                  --relevant: only sessions on your files
          mx claim [--summary text] [paths...]    say what you're changing
          mx done                                 release your claims
          mx ask <id> <message>                   leave a message for a session
          mx inbox [--all]                        your new messages, or all from the last day
          mx decide <text>                        record a decision for the other sessions
          mx decisions [--since 2h]               decisions from the last 24h, or since then
          mx install-hooks claude|codex           let that tool's sessions report their edits
          mx uninstall-hooks claude|codex         take those hooks out again

        Add --json for machine output. Paths can be files or folders.
        Your session comes from --id, then MX_AGENT_ID, then CODEX_THREAD_ID or CLAUDE_CODE_SESSION_ID.
        When one agent started the other and both are set, the one nearest to mx counts.
        A session leaves the list after two quiet hours. Never put passwords or keys in messages.
        State is in ~/.local/state/mx, or the private folder MX_COORD_HOME names.
        """
}
