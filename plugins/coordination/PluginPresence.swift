import Foundation

/// What Maxwell knows about its sessions, kept beside the board: it tells the board when one of
/// them starts or stops working, and reads back who holds what in every repository on it.
///
/// A session's own hook and commands are the authority on its row. This only fills in a phase
/// they missed, never touches paths, and takes a row away only if it put it there.
struct PluginPresence {
    private var board: (open: Board, file: PluginFile)?
    private var known: [String: PluginSession] = [:]
    /// Sessions that ended while the plugin ran, so their claims aren't shown as someone working.
    private var ended: [String: PluginSession] = [:]
    /// Folder to repository; nil for a folder outside git.
    private var workspaces: [String: Workspace?] = [:]
    private var added: [String: AddedRow] = [:]

    private struct AddedRow {
        let workspace: Workspace
        let summary: String
    }

    /// Only news this recent says something about now. Maxwell also sends sessions again when it
    /// starts or reads an old transcript, and that must not keep an old claim alive.
    static let recent: Double = 10 * 60

    /// The board's folder, once it is open.
    var folder: String? { board.map { ($0.file.path as NSString).deletingLastPathComponent } }

    mutating func forgetFolders() { workspaces = [:] }

    // MARK: Maxwell's news

    mutating func hear(_ news: PluginSessions, now: Double) throws {
        let missing = news.isFull ? Set(known.keys).subtracting(news.sessions.map(\.id)) : []
        let over = news.sessions.filter(\.isOver)
        let changes = news.sessions.filter { !$0.isOver }.map { (before: known[$0.id], now: $0) }
        for session in over { ended[session.id] = session }
        for id in missing.union(news.removed).union(over.map(\.id)) {
            if let session = known.removeValue(forKey: id) { ended[id] = session }
        }
        for change in changes {
            known[change.now.id] = change.now
            ended[change.now.id] = nil
        }
        let left = added.filter { known[$0.key] == nil }
        guard !changes.isEmpty || !left.isEmpty else { return }
        let board = try openBoard()
        // One session the board refuses must not keep the others off it.
        var failure: Error?
        for (id, row) in left {
            do { try takeAway(id, row, from: board) } catch { failure = error }
        }
        for change in changes {
            do { try tell(board, change.now, before: change.before, at: now) } catch { failure = error }
        }
        if let failure { throw failure }
    }

    private mutating func tell(_ board: Board, _ session: PluginSession, before: PluginSession?, at now: Double) throws {
        guard now - session.lastEventAt < Self.recent, let workspace = workspace(session.folder) else { return }
        let stayed = before.map { $0.folder == session.folder || self.workspace($0.folder)?.key == workspace.key } ?? false
        if !stayed, let row = added[session.id], row.workspace.key != workspace.key { try takeAway(session.id, row, from: board) }
        let row = try board.members(workspace).first { $0.id == session.id }
        guard Self.isNews(session, before: stayed ? before : nil, row: row) else { return }
        let ownSummary = row.map { $0.summary.isEmpty || $0.summary == added[session.id]?.summary } ?? true
        try board.touch(workspace, id: session.id, tool: row == nil ? "claude" : "", summary: ownSummary ? session.branch : nil,
                        phase: session.boardPhase, paths: [])
        if row == nil || (added[session.id] != nil && ownSummary) {
            let summary = try board.members(workspace).first { $0.id == session.id }?.summary
            added[session.id] = AddedRow(workspace: workspace, summary: summary ?? "")
        }
    }

    /// Whether the board should hear about this session. Being open isn't news, and neither is
    /// something its own hook already put there.
    static func isNews(_ session: PluginSession, before: PluginSession?, row: Member?) -> Bool {
        guard let row else { return session.isWorking }
        guard let before, before.lastEventAt < session.lastEventAt || before.boardPhase != session.boardPhase else { return false }
        // Maxwell's times are whole seconds, so the same second counts as the same moment.
        if row.updated >= session.lastEventAt + 1 { return false }
        return row.phase != session.boardPhase || row.updated < session.lastEventAt
    }

    /// Removes a row this plugin added, unless the session or a person has put something on it since.
    private mutating func takeAway(_ id: String, _ added: AddedRow, from board: Board) throws {
        self.added[id] = nil
        guard let row = try board.members(added.workspace).first(where: { $0.id == id }),
              row.paths.isEmpty, row.summary == added.summary, row.tool == "claude" else { return }
        try board.leave(added.workspace, id: id)
    }

    // MARK: reading back

    mutating func picture() throws -> PluginPicture {
        let board = try openBoard()
        var here: [String: Set<String>] = [:]
        for session in known.values {
            if let workspace = workspace(session.folder) { here[workspace.key, default: []].insert(session.id) }
        }
        let sessions = PluginSessionIndex(known: known, ended: ended, here: here)
        var updates = [try board.oldestClaimUpdate()].compactMap { $0 }
        var repositories: [PluginRepository] = []
        // The board's own repositories too: Maxwell may never have had a session in some of them.
        for key in Set(try board.activeKeys()).union(here.keys).sorted() {
            // One known only from the board has no checkout to name. Reading it takes the key alone.
            let members = try board.members(Workspace(root: "", key: key))
            updates += members.map(\.updated)
            repositories.append(PluginRepository(key: key, members: members, sessions: sessions))
        }
        return PluginPicture(repositories: repositories, nextExpiry: updates.min().map { $0 + Board.memberLifetime })
    }

    private mutating func workspace(_ folder: String) -> Workspace? {
        if let found = workspaces[folder] { return found }
        let found = folder.hasPrefix("/") ? try? Workspace.resolve(folder) : nil
        workspaces[folder] = .some(found)
        return found
    }

    /// The board stays open, because opening it touches its file, which would wake every other
    /// watcher. If the file was deleted to start again, the new one is opened.
    private mutating func openBoard() throws -> Board {
        if let board, board.file.isStillThere { return board.open }
        board = nil
        let opened = try Board()
        board = (opened, try PluginFile(path: PrivateState.prepareFile()))
        return opened
    }
}

/// A file as it was when opened, to notice when another one has taken its place.
struct PluginFile {
    let path: String
    private let identity: UInt64

    init(path: String) throws {
        guard let identity = Self.identity(path) else { throw CoordinationError("Can't read \(path).") }
        self.path = path
        self.identity = identity
    }

    var isStillThere: Bool { Self.identity(path) == identity }

    private static func identity(_ path: String) -> UInt64? {
        var info = stat()
        return lstat(path, &info) == 0 ? UInt64(info.st_ino) : nil
    }
}
