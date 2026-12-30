import Foundation

/// `mx plugin`: the board inside Maxwell (docs/plugins.md). Who holds which files in each
/// repository, with a badge on every session whose files another agent holds too.
///
/// It reports and never blocks: it adds no Safe to close check and writes nothing but the board.
enum CoordinationPlugin {
    static func run() {
        let io = PluginIO()
        let plugin = PluginBridge(io)
        withExtendedLifetime(plugin) { io.run() }
    }
}

/// Joins Maxwell's messages to the board. Board work waits on files and locks, so all of it runs
/// on `work`; everything sent to Maxwell leaves from the main queue, one whole line at a time.
private final class PluginBridge {
    private let io: PluginIO
    private let work = DispatchQueue(label: "coordination.plugin")

    // Only touched on `work`.
    private var presence = PluginPresence()
    private var watch: PluginWatch?
    private var expiry: DispatchSourceTimer?
    private var heardSessions = false
    private var readQueued = false
    private var sentNotes: [String: NSDictionary] = [:]
    private var sentPanel: NSDictionary?
    private var sentStatus: NSDictionary?

    /// Clearing old badges after a restart stays far below the 200 messages a second Maxwell allows.
    private static let maxCleared = 100

    init(_ io: PluginIO) {
        self.io = io
        io.onRequest = { [unowned self] method, params, reply in answer(method, params, reply) }
        io.onNotification = { [unowned self] method, params in
            guard method == "sessions/changed" else { return }
            work.async { self.hear(PluginSessions(params)) }
        }
    }

    private func answer(_ method: String, _ params: [String: Any], _ reply: @escaping PluginIO.Reply) {
        switch method {
        case "initialize": reply(.success([String: Any]()))
        case "action/run" where params["action"] as? String == "refresh": work.async { self.refresh(reply) }
        case "action/run": reply(.failure(.init(code: 1, message: "Coordination doesn't have that action.")))
        case "shutdown":
            reply(.success(NSNull()))
            DispatchQueue.main.async { exit(0) }
        default: reply(.failure(.init(code: -32601, message: "unknown method \(method)")))
        }
    }

    // MARK: on `work`

    private func hear(_ news: PluginSessions) {
        do { try presence.hear(news, now: Date().timeIntervalSince1970) } catch { log(error) }
        if news.isFull { clearOldBadges(news.sessions) }
        heardSessions = true
        readSoon()
    }

    /// One read for however many changes are already waiting.
    private func readSoon() {
        guard heardSessions, !readQueued else { return }
        readQueued = true
        work.async {
            self.readQueued = false
            _ = self.read()
        }
    }

    private func refresh(_ reply: @escaping PluginIO.Reply) {
        presence.forgetFolders()
        let answer: Result<Any, PluginIO.Failure>
        switch read() {
        case .success(let picture): answer = .success(["message": PluginPanel.summary(picture)])
        case .failure(let error): answer = .failure(.init(code: 1, message: error.localizedDescription))
        }
        DispatchQueue.main.async { reply(answer) }
    }

    private func read() -> Result<PluginPicture, Error> {
        do {
            let picture = try presence.picture()
            startWatching()
            wake(at: picture.nextExpiry)
            show(PluginPanel.view(picture), count: picture.liveOverlaps, notes: PluginPanel.notes(picture))
            status("ok", nil)
            return .success(picture)
        } catch {
            log(error)
            show(PluginPanel.unreadable(error), count: 0, notes: [:])
            status("error", "Can't read the board")
            return .failure(error)
        }
    }

    private func startWatching() {
        guard watch == nil, let folder = presence.folder else { return }
        watch = PluginWatch(folder: folder, queue: work) { [weak self] in self?.readSoon() }
        if watch == nil { io.log("Can't watch \(folder) for changes. Refresh Coordination still reads it.") }
    }

    /// Claims lapse without anyone writing, so the one moment that changes the picture gets one timer.
    private func wake(at moment: Double?) {
        expiry?.cancel()
        expiry = nil
        guard let moment else { return }
        let timer = DispatchSource.makeTimerSource(queue: work)
        timer.schedule(wallDeadline: .now() + max(1, moment - Date().timeIntervalSince1970 + 1))
        timer.setEventHandler { [weak self] in self?.readSoon() }
        timer.resume()
        expiry = timer
    }

    // MARK: telling Maxwell

    private func show(_ view: [String: Any], count: Int, notes: [String: [String: Any]]) {
        for session in Set(sentNotes.keys).union(notes.keys).sorted() {
            let note = notes[session].map { $0 as NSDictionary }
            guard note != sentNotes[session] else { continue }
            sentNotes[session] = note
            send("session/annotate", notes[session] ?? ["session": session])
        }
        let panel: [String: Any] = ["panel": "files", "view": view, "count": count]
        guard sentPanel != panel as NSDictionary else { return }
        sentPanel = panel as NSDictionary
        send("panel/set", panel)
    }

    /// Maxwell keeps a stopped plugin's badges, so the first news after a start clears what an
    /// earlier run left. Badges that still apply follow right behind.
    private func clearOldBadges(_ sessions: [PluginSession]) {
        sentNotes = [:]
        for session in sessions.prefix(Self.maxCleared) { send("session/annotate", ["session": session.id]) }
    }

    private func status(_ state: String, _ message: String?) {
        var status = ["state": state]
        status["message"] = message
        guard sentStatus != status as NSDictionary else { return }
        sentStatus = status as NSDictionary
        send("status", status)
    }

    private func send(_ method: String, _ params: [String: Any]) {
        DispatchQueue.main.async { self.io.notify(method, params) }
    }

    private func log(_ error: Error) { io.log(error.localizedDescription) }
}
