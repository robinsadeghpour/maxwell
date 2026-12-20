import Foundation

/// The only thing that changes session and account state. Pure: time comes from events.
func reduce(_ state: AppState, _ event: Event) -> AppState {
    var s = state
    reduce(into: &s, event)
    return s
}

/// `reduce` in place. Folds use this: the by-value form copies every dictionary per event.
func reduce(into s: inout AppState, _ event: Event) {
    defer { syncNamed(&s, event) }
    switch event {
    case .hook(let h):
        reduce(hook: h, into: &s)

    case .usage(let u):
        guard let acct = s.accountId(forConfigDir: u.configDir), let i = s.accounts.firstIndex(where: { $0.id == acct }) else { return }
        if let prev = s.accounts[i].sampledAt, prev > u.at { return }
        s.accounts[i].fiveHour = .newer(s.accounts[i].fiveHour, u.fiveHour)
        s.accounts[i].week = .newer(s.accounts[i].week, u.week)
        s.accounts[i].sampledAt = u.at
        if let sid = u.sessionId, let cost = u.costUSD, s.accounts[i].paysByAPI { s.spend.add(cost, session: sid, account: acct, at: u.at) }
        if let sid = u.sessionId, let tokens = u.contextTokens, tokens > 0 { s.sessions[sid]?.contextTokens = tokens; s.sessions[sid]?.contextPercent = u.contextPercent }
        // A limit hit often lands before the sample that says when it resets.
        if let reset = s.accounts[i].limitResetsAt(now: u.at) {
            for (id, sess) in s.sessions where sess.accountId == acct && sess.phase == .limited(nil) {
                s.sessions[id]?.phase = .limited(reset)
            }
        }

    case .agents(let snap):
        reduce(agents: snap, into: &s)

    case .cloud(let snap):
        reduce(cloud: snap, into: &s)

    case .cloudStarted(let id, _, _, let cwd, let from, _):
        s.startedByMaxwell.insert(id); s.cloudFolders[id] = cwd; s.cloudFrom[id] = from ?? s.cloudFrom[id]
    case .cloudStarting(let id, let acct, let title, let cwd, let at):
        reduceCloudStart(id, acct, title: title, cwd: cwd, at: at, into: &s)

    case .doneCheck(let id, let check):
        guard var session = s.sessions[id] else { return }
        session.doneCheck = check
        if let b = check.branch { session.branch = b }
        s.sessions[id] = session

    case .judged(let hash, let j):
        s.judgments[hash] = j

    case .closed(let c):
        s.closed[c.session.id] = c
        s.sessions[c.session.id]?.phase = .ended
        // Hooks alone never say a session is a background one; the record does, so it can attach again.
        if case .background = c.session.reach { s.sessions[c.session.id]?.reach = c.session.reach }

    case .reopened(let id, let at):
        s.reopenedAt[id] = at
        // A session closed in an earlier run is known only from its record; keep it so it can attach.
        if let c = s.closed[id] {
            if s.sessions[id] == nil { s.sessions[id] = c.session }
            if case .background = c.session.reach { s.sessions[id]?.reach = c.session.reach }
        }
        s.closed[id] = nil

    // Kept by id, not on the session: a mark, pin, move or dismissal can fold before the session's first hook.
    case .marked(let id, let mark, let at):
        s.marks[id] = mark.map { Marked(mark: $0, at: at) }

    case .pinned(let id, let on):
        if on { s.pins.insert(id) } else { s.pins.remove(id) }

    case .movedToProject(let id, let project):
        s.moved[id] = project

    case .projectSuggested(let id, let project):
        s.suggested[id] = project

    case .suggestionDismissed(let id, let project):
        s.dismissed[id, default: []].insert(project)

    case .titled(let id, let title):
        // Yours is never replaced by a model's.
        if s.named[id]?.byYou == true, !title.byYou { break }
        s.named[id] = title.text.isEmpty ? nil : title

    case .started(let id, let acct, let name, let cwd, let shortId, let at):
        reduceStarted(id, acct, name: name, cwd: cwd, shortId: shortId, at: at, into: &s)

    case .moving(let id, let to):
        s.sessions[id]?.movingTo = to

    case .annotated(let plugin, let id, let note):
        if let note, !note.isEmpty || note.actions != nil { s.notes[id, default: [:]][plugin] = note }
        else { s.notes[id]?[plugin] = nil; if s.notes[id]?.isEmpty == true { s.notes[id] = nil } }

    case .pluginState(let plugin, let name, let down):
        s.pluginNames[plugin] = name
        s.pluginDown[plugin] = down

    case .capped(let id, let acct, let until):
        s.resting[acct] = max(s.resting[acct] ?? until, until)
        guard s.sessions[id]?.accountId == acct else { return }
        s.sessions[id]?.phase = .limited(until)
        s.sessions[id]?.phaseSource = "Maxwell stopped it: API billing reached today's cap"

    case .pluginOff(let plugin):
        s.pluginNames[plugin] = nil
        s.pluginDown[plugin] = nil
        for id in Array(s.notes.keys) {
            s.notes[id]?[plugin] = nil
            if s.notes[id]?.isEmpty == true { s.notes[id] = nil }
        }
    }
}

/// One hook: the session it names, then the phase it implies (see `applyHook`).
/// Maxwell started a background session, or continued a known one on another account.
private func reduceStarted(_ id: SessionID, _ acct: AccountID, name: String, cwd: String, shortId: String, at: Date, into s: inout AppState) {
    s.startedByMaxwell.insert(id)
    var session = s.sessions[id] ?? Session(id: id, name: name, accountId: acct, cwd: cwd, at: at, origin: .maxwell,
                                            reach: .background(shortId: shortId))
    session.origin = .maxwell
    // A known session started again (continued on another account): it runs there now, and
    // reads and writes that account's transcript, not the one a hook named before.
    if session.accountId != acct {
        session.transcriptPath = nil
        // It was sent "continue" there: its turn runs until the new account's hooks say otherwise.
        session.phase = .working
        session.phaseSource = "continued on \(acct)"
        session.turnAt = at
        session.prompted = true
        session.stopFailure = nil
    }
    session.accountId = acct
    session.reach = .background(shortId: shortId)
    session.parkedAt = nil
    session.movingTo = nil
    s.sessions[id] = session
}

/// Maxwell just started a cloud session: it shows as Working until the first listing has it.
private func reduceCloudStart(_ id: SessionID, _ acct: AccountID, title: String, cwd: String, at: Date, into s: inout AppState) {
    guard s.sessions[id] == nil else { return }
    var session = Session(id: id, name: title, accountId: acct, cwd: cwd, at: at, origin: .maxwell, reach: .cloud(url: "https://claude.ai/code/\(id)"))
    session.phase = .working
    session.phaseSource = "started in the cloud"
    session.prompted = true
    s.sessions[id] = session
}

/// One account's cloud sessions. Archived ones Maxwell knows end; archived ones it never saw stay out.
private func reduce(cloud snap: CloudSnapshot, into s: inout AppState) {
    let listed = Set(snap.sessions.map(\.id))
    for c in snap.sessions {
        if c.status == .archived && s.sessions[c.id] == nil { continue }
        var session = s.sessions[c.id] ?? Session(
            id: c.id, name: c.title, accountId: snap.accountId, cwd: s.cloudFolders[c.id] ?? c.folder ?? "", at: c.createdAt,
            origin: s.startedByMaxwell.contains(c.id) ? .maxwell : .external, reach: .cloud(url: c.url))
        session.reach = .cloud(url: c.url)
        session.accountId = snap.accountId
        session.hookTitle = c.title
        if let b = c.branch { session.branch = b }
        if session.cwd.isEmpty, let f = c.folder { session.cwd = f }
        session.prompted = true
        session.listedAt = snap.at
        session.lastEventAt = max(session.lastEventAt, c.updatedAt)
        session.phase = c.phase
        session.phaseSource = c.phaseSource
        if let d = c.summary?.detail, !d.isEmpty { session.lastMessage = d }
        s.sessions[c.id] = session
    }
    // Deleted, or beyond the listing's page: nothing more to show.
    for (id, sess) in s.sessions where sess.accountId == snap.accountId && !listed.contains(id) && sess.phase != .ended {
        if case .cloud = sess.reach { s.sessions[id]?.phase = .ended }
    }
}

/// One account's listing: what runs, what Claude Code stopped while it waited, and what ended.
private func reduce(agents snap: AgentsSnapshot, into s: inout AppState) {
    let listed = Set(snap.entries.map(\.sessionId))
    s.listedAt[snap.accountId] = snap.at
    for e in snap.entries where !s.staysClosed(e, listedAt: snap.at) {
        var session = s.sessions[e.sessionId] ?? Session(
            id: e.sessionId, name: e.name, accountId: snap.accountId, cwd: e.cwd, at: e.startedAt,
            origin: s.startedByMaxwell.contains(e.sessionId) ? .maxwell : .external, reach: e.reach)
        session.name = e.name
        if let yours = e.nameIsYours { session.nameIsYours = yours }
        session.cwd = e.cwd
        session.reach = e.reach
        session.accountId = snap.accountId
        session.listedAt = snap.at
        if snap.stopped[e.sessionId] == nil { session.parkedAt = nil }
        // A turn that began without a prompt hook (a background task's report, a wake) starts when the process goes busy.
        if e.status == .busy, session.listedStatus != .busy {
            let began = e.statusAt ?? snap.at
            if session.turnAt.map({ began > $0 }) ?? true { session.turnAt = began }
        }
        session.listedStatus = e.status
        session.statusAt = e.statusAt
        session.job = e.job
        session.unverified = e.unverified
        session.runningTasks = e.runningTasks
        if let pid = e.pid, case .elsewhere = session.reach { session.reach = .elsewhere(pid: pid) }
        if let pid = e.pid { session.pid = ProcessID(raw: Int32(pid)) }
        s.closed[e.sessionId] = nil
        if let t = e.title { session.tabTitle = t }
        if e.used { session.prompted = true }
        if let m = e.lastMessage { session.lastMessage = m }
        if session.firstPrompt == nil, let p = e.firstPrompt { session.firstPrompt = String(p.prefix(400)) }
        // The transcript is written on every prompt and reply, including ones typed in another terminal.
        if let active = e.lastActiveAt { session.lastEventAt = max(session.lastEventAt, active) }
        if e.status == .busy { session.prompted = true }
        // A hook newer than what this listing saw stands until a listing catches up with it.
        if session.hookSeenAt.map({ Live.covers(session, $0) }) ?? true {
            if session.phase == .ended { session.phase = .yourTurn }
            Live.settle(&session, reset: s.account(snap.accountId)?.limitResetsAt(now: snap.at))
        }
        // Listed without a process: stopped while it waits on you.
        if snap.stopped[e.sessionId] != nil, session.parkable { session.parkedAt = session.parkedAt ?? snap.at }
        s.sessions[e.sessionId] = session
    }
    // Known to Maxwell from hooks alone (started in a terminal, or before a restart): the listing
    // says it is a background session, so it can be parked and resumed below.
    for (id, short) in snap.stopped where s.sessions[id]?.accountId == snap.accountId {
        s.sessions[id]?.reach = .background(shortId: short)
    }
    // A session of this account that is no longer listed has exited, unless it was a background
    // session waiting on you: Claude Code stops those when idle and keeps the conversation.
    for (id, sess) in s.sessions where sess.accountId == snap.accountId && !listed.contains(id) && sess.phase != .ended && !sess.isCloud && sess.movingTo == nil {
        if sess.parkable {
            if sess.parkedAt == nil { s.sessions[id]?.parkedAt = snap.at }
            continue
        }
        s.sessions[id]?.phase = .ended
        s.sessions[id]?.phaseSource = "no longer in claude agents --json"
        s.sessions[id]?.waitingOn = nil
    }
}

private func reduce(hook h: Hook, into s: inout AppState) {
    guard let acct = s.accountId(forConfigDir: h.configDir) else { return }
    // Helper runs inside a config dir (e.g. a hook's own `claude -p`) are not work sessions.
    if let cwd = h.cwd, s.accounts.contains(where: { cwd.hasPrefix(Paths.normalize($0.configDir.path) + "/") || cwd == Paths.normalize($0.configDir.path) }) {
        return
    }
    var session = s.sessions[h.sessionId] ?? Session(
        id: h.sessionId, name: String(h.sessionId.prefix(8)), accountId: acct, cwd: h.cwd ?? "", at: h.at,
        origin: s.startedByMaxwell.contains(h.sessionId) ? .maxwell : .external, reach: .elsewhere(pid: nil))
    if session.phase == .ended { guard case .sessionStart = h.kind else { return } }
    // The old account's process ending on the way to another account isn't the session ending.
    if session.movingTo != nil, case .sessionEnd = h.kind { return }
    session.lastEventAt = max(session.lastEventAt, h.at)
    session.hookSeenAt = max(session.hookSeenAt ?? h.at, h.at)
    // A hook comes from a running process: whatever stopped it, it runs again.
    if let parked = session.parkedAt, h.at > parked { session.parkedAt = nil }
    if let cwd = h.cwd, !cwd.isEmpty { session.cwd = cwd }
    if let t = h.transcriptPath { session.transcriptPath = t }
    if let pid = h.pid, case .elsewhere = session.reach { session.reach = .elsewhere(pid: pid) }
    if let pid = h.pid { session.pid = ProcessID(raw: Int32(pid)) }
    let reset = s.account(acct)?.limitResetsAt(now: h.at)
    applyHook(h.kind, at: h.at, to: &session, reset: reset)
    // A listing that already saw this moment (its status changed with it) knows more than the hook.
    if session.phase != .ended, Live.covers(session, h.at) { Live.settle(&session, reset: reset) }
    if case .stopFailed(_, let line) = h.kind, case .limited = session.phase { rest(acct, line: line, after: &session, at: h.at, in: &s) }
    s.sessions[h.sessionId] = session
}

/// The turn stopped at a usage limit: the account rests until the reset its limit line names (the
/// account's own samples otherwise, else an hour), so no limited work is continued onto it meanwhile.
/// The line is not kept as the session's last reply: after a move, the next listing would read it as a new limit.
private func rest(_ acct: AccountID, line: String?, after session: inout Session, at: Date, in s: inout AppState) {
    // A plain 429 leaves no limit line: one busy answer must not rest an account.
    guard case .limited(let known) = session.phase,
          LimitLine.isLimit(line) || session.stopFailure?.contains("usage_limit") == true else { return }
    let named = line.flatMap { LimitLine.resetsAt($0, now: at) }
    // The line names the limit this turn hit; the samples' latest reset may be another window's.
    let until = named ?? known ?? at.addingTimeInterval(LimitFailover.unnamedRest)
    if named != nil { session.phase = .limited(named) }
    s.resting[acct] = max(s.resting[acct] ?? until, until)
}

/// Hooks are the fast edge between listings: each sets the phase it implies right away.
private func applyHook(_ kind: Hook.Kind, at: Date, to session: inout Session, reset: Date?) {
    switch kind {
    case .sessionStart:
        if session.phase == .ended { session.phase = .yourTurn; session.phaseSource = "hook: session started" }
    case .promptSubmitted(let prompt, let title):
        session.prompted = true
        session.phase = .working
        session.phaseSource = "hook: prompt sent"
        session.turnAt = at
        session.stopFailure = nil
        session.waitingOn = nil
        session.doneCheck = nil
        if let title, !title.isEmpty { session.hookTitle = title }
        if session.firstPrompt == nil, !prompt.isEmpty { session.firstPrompt = prompt }
    case .stopped(let message):
        session.prompted = true
        session.lastMessage = message ?? session.lastMessage
        session.waitingOn = nil
        session.turnEndedAt = at
        // A turn ends with Stop or StopFailure, never both: a clean Stop ends an earlier limit or error
        // (a turn started by a background task's report sends no prompt hook to clear it).
        session.stopFailure = nil
        (session.phase, session.phaseSource) = Outcome.of(session, reset: reset, job: nil)
        // Stop fires when the main turn ends, also while subagents or background shells it started
        // still run. If the last listing said the process was busy, stay Working until a listing
        // confirms it went idle: otherwise Your turn shows (and "done" is announced) for a moment.
        if session.phase == .yourTurn, let st = session.listedStatus, st == .busy || st == .shell || (session.job?.work ?? 0) > 0 {
            session.phase = .working
            session.phaseSource = "hook: turn ended, waiting for Claude Code to confirm"
        }
    case .stopFailed(let error, _):
        session.stopFailure = error
        session.waitingOn = nil
        session.turnEndedAt = at
        (session.phase, session.phaseSource) = Outcome.of(session, reset: reset, job: nil)
    case .notification(let type, let message):
        // idle_prompt repeats "waiting for your input" after a Stop we already handled;
        // agent_completed and push_notification report, they don't ask.
        // The hook comes seconds after Claude Code's own status, in vaguer words ("Claude needs your
        // permission"); a needs-you already read from Claude Code keeps its text.
        let fromClaudeCode: Bool = { if case .needsYou = session.phase { return session.phaseSource.hasPrefix("Claude Code") }; return false }()
        if !fromClaudeCode, ["permission_prompt", "elicitation_dialog", "agent_needs_input"].contains(type) || (type.isEmpty && !message.isEmpty) {
            session.phase = .needsYou(message.isEmpty ? "Waiting for your answer" : message)
            session.phaseSource = "hook: \(type.isEmpty ? "notification" : type)"
            session.waitingOn = nil
        }
    case .sessionEnd:
        session.phase = .ended
        session.phaseSource = "hook: session ended"
    }
}

/// Copies Maxwell's titles onto the sessions an event may have created or touched.
private func syncNamed(_ s: inout AppState, _ event: Event) {
    let ids: [SessionID]
    switch event {
    case .hook(let h): ids = [h.sessionId]
    case .agents(let snap): ids = snap.entries.map(\.sessionId)
    case .started(let id, _, _, _, _, _), .reopened(let id, _), .titled(let id, _), .cloudStarted(let id, _, _, _, _, _), .cloudStarting(let id, _, _, _, _): ids = [id]
    case .cloud(let snap): ids = snap.sessions.map(\.id)
    case .closed(let c): ids = [c.session.id]
    default: return
    }
    for id in ids where s.sessions[id] != nil && s.sessions[id]?.named != s.named[id] { s.sessions[id]?.named = s.named[id] }
}

/// What a stopped session's last reply leaves for you.
enum Reply: Equatable {
    case question(String)   // asks him something directly: needs you
    case offer(String)      // proposes a next step without a question mark: your turn, never safe
    case limitHit           // the reply is Claude Code's own "You've hit your limit" line
    case statement          // reports; nothing asked, offered or left for him to do

    /// The phase a reply alone implies (no listing, no job record): `Outcome.of` without them.
    static func phase(after message: String?) -> Phase {
        var s = Session(id: "", name: "", accountId: "", cwd: "", at: .distantPast, origin: .external, reach: .elsewhere(pid: nil))
        s.lastMessage = message
        return Outcome.of(s, reset: nil, job: nil).0
    }

    /// Looks at the last few paragraphs, skipping trailers sessions often end with
    /// ("Linear: …", "Sources: …"), so a question above them still counts.
    static func classify(_ message: String) -> Reply { classified.value(for: message, or: read) }
    private static let classified = ReplyMemo<Reply>()

    private static func read(_ message: String) -> Reply {
        let message = Wrap.stripped(message)
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if LimitLine.isLimit(trimmed) { return .limitHit }
        let paragraphs = message.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !isTrailer($0) }
        let tail = Array(paragraphs.suffix(4))
        for p in tail.reversed() {
            for line in p.components(separatedBy: "\n").reversed() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                if let q = lastQuestion(in: line) { return .question(q) }
            }
        }
        for p in tail.reversed() {
            // Most paragraphs hold no phrase at all; only those get split into sentences.
            let lowerP = p.lowercased()
            guard offers.found(in: lowerP) else { continue }
            for sentence in sentences(p).reversed() {
                let lower = sentence.lowercased()
                if offers.found(in: lower) { return .offer(String(sentence.prefix(200))) }
            }
        }
        return .statement
    }

    /// Anything that hands work back to you or promises more. Broad on purpose: a false
    /// "your turn" costs a glance, a false "safe to close" loses work.
    static let offerPhrases = [
        "want me to", "should i ", "shall i ", "let me know", "if you ", "would you like", "do you want",
        "i can ", "i could ", "i'll ", "i will ", "next step", "next:", "happy to ", "say the word", "your call",
        "up to you", "when you", "once you", "ready when", "say go", "your go", "tell me", "give me", "send me",
        "paste ", "your pick", "waiting on you", "waiting for you", "still waiting", "still open", "todo", "to do:",
        "not yet", "follow-up", "follow up", "bescheid", "sag mir", "gib mir", "soll ich", "willst du", "möchtest du",
    ]

    private static let offers = PhraseSearch(offerPhrases)

    private static func isTrailer(_ p: String) -> Bool {
        let l = p.lowercased().replacingOccurrences(of: "**", with: "")
        return ["linear:", "sources:", "source:", "linear —", "linear -"].contains { l.hasPrefix($0) }
    }

    /// The last sentence in a line that ends with "?" (allowing trailing **, ), quotes).
    private static func lastQuestion(in line: String) -> String? {
        guard line.contains("?") else { return nil }
        let clean = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        let ns = clean as NSString
        guard let m = questionPattern.matches(in: clean, range: NSRange(location: 0, length: ns.length)).last else { return nil }
        var q = ns.substring(with: m.range).trimmingCharacters(in: .whitespaces)
        while let f = q.first, "-*•>0123456789)".contains(f) { q = String(q.dropFirst()).trimmingCharacters(in: .whitespaces) }
        return q.count >= 4 ? String(q.prefix(200)) : nil
    }

    private static let questionPattern = try! NSRegularExpression(pattern: #"[^.!?\n]*\?(?=[)"'”]*(\s|$))"#)

    private static func sentences(_ p: String) -> [String] {
        p.replacingOccurrences(of: "**", with: "").components(separatedBy: CharacterSet(charactersIn: ".!\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// 90s -> "1m", 7200 -> "2h", 3 days -> "3d".
    static func span(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 { return s % 3600 == 0 || s >= 10 * 3600 ? "\(s / 3600)h" : "\(s / 3600)h\((s % 3600) / 60)m" }
        return "\(s / 86400)d"
    }
}

enum Titles {
    /// `auto-titles`: off when people name their sessions themselves.
    static var auto = true

    /// First words of a prompt, for sessions with no name yet.
    static func fromPrompt(_ prompt: String) -> String {
        let words = prompt.split(whereSeparator: { $0.isWhitespace }).prefix(6).joined(separator: " ")
        return words.count > 48 ? String(words.prefix(47)) + "…" : words
    }

    /// A generated name: one lowercase token like "acme-75" or "mx-slack".
    static func isSlug(_ t: String) -> Bool { !t.contains(" ") && t == t.lowercased() }

    private static let generic: Set<String> = ["continue", "continued", "previous", "task", "tasks", "session", "help", "question",
                                                "questions", "work", "chat", "new", "conversation", "request", "resume", "follow", "up", "general", "misc"]
    /// Only words that fit any session ("Continue Previous Task").
    static func isGeneric(_ t: String) -> Bool {
        let words = t.lowercased().split(whereSeparator: { !$0.isLetter })
        return !words.isEmpty && words.allSatisfy { generic.contains(String($0)) }
    }

    /// True when `title` is just the opening words of `prompt` ("hi, do I need to do").
    static func isFragment(_ title: String, of prompt: String) -> Bool {
        func norm(_ x: String) -> String {
            x.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
        }
        let t = norm(title.replacingOccurrences(of: "…", with: "")), p = norm(prompt)
        return !t.isEmpty && p.hasPrefix(t)
    }

    /// A model's answer as a title: one line, no quotes or closing period, at most 60 characters.
    static func clean(_ raw: String) -> String? {
        let line = raw.split(separator: "\n").first.map(String.init) ?? ""
        var t = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'`*#.“”‘’"))
        if t.lowercased().hasPrefix("title:") { t = String(t.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
        guard !t.isEmpty, t.count <= 60 else { return nil }
        return t
    }
}
