import Foundation

/// Carries out `LimitFailover` after every change: a background session at its usage limit continues
/// on the account with the most room, waits for its reset when none has room, or goes to API billing
/// as the last rung, which it leaves at the day's cap. One move at a time, each in one log line.
final class AutoContinue {
    private unowned let window: MainWindowController
    private var moving: SessionID?
    private var stopping = Set<SessionID>()
    /// A move that failed, or a "continue" already sent, is not tried again for a while: no loop on a session that can't go.
    private var held: [SessionID: Date] = [:]
    private var owners: [SessionID: (owner: String?, at: Date)] = [:]
    private var logins: [AccountID: (login: String?, at: Date)] = [:]
    private static let retryAfter: TimeInterval = 600
    private var wake: Timer?
    private var wakeAt: Date?

    init(window: MainWindowController) { self.window = window }

    private var store: Store { window.store }

    func review() {
        let rules = store.config.failover
        guard rules.on else { return sleep() }
        let now = Date(), state = store.state
        for s in LimitFailover.overCap(in: state, rules: rules, now: now) where !stopping.contains(s.id) { stopAtCap(s, rules: rules) }
        let limited = state.sessions.values.filter { if case .limited = $0.phase { return true }; return false }
        for s in limited.sorted(by: { $0.lastEventAt < $1.lastEventAt }) {
            guard moving == nil, !stopping.contains(s.id), (held[s.id] ?? .distantPast) <= now,
                  var step = LimitFailover.step(for: s, in: state, rules: rules, now: now) else { continue }
            var asks: Set<AccountID> = []
            if step.moves {
                asks = asking(s, in: state)
                if !asks.isEmpty { step = LimitFailover.step(for: s, in: state, rules: rules, now: now, asks: asks) ?? step }
            }
            switch step {
            case .continueOn(let id): state.account(id).map { move(s, to: $0, why: "At its limit on \(name(s.accountId)):") }
            case .continueOnAPI(let id, let spent, let cap):
                state.account(id).map { move(s, to: $0, why: "Every account is at its limit, so it continues on API billing (\(usd(spent)) of \(usd(cap)) spent today):") }
            case .waitForReset(let at): waitForReset(s, at: at, now: now, asked: !asks.isEmpty)
            }
        }
        held = held.filter { $0.value > now }
        wakeUp(at: ([LimitFailover.nextLook(in: store.state, now: now)].compactMap { $0 } + held.values).min())
    }

    /// Where Claude Code would stop this conversation on "share its history with this login?". Reading
    /// the transcript and every account's login is kept for a minute: review runs on every change.
    private func asking(_ s: Session, in state: AppState) -> Set<AccountID> {
        let now = Date()
        if owners[s.id].map({ now.timeIntervalSince($0.at) > 60 }) ?? true {
            let path = state.account(s.accountId).flatMap { Transcripts.path(s, account: $0) }
            owners[s.id] = (path.flatMap { SessionOwner.login(transcript: $0) }, now)
        }
        return SessionOwner.asking(owner: owners[s.id]?.owner, among: state.accounts) { a in
            if let known = logins[a.id], now.timeIntervalSince(known.at) <= 60 { return known.login }
            let login = SessionOwner.login(configFile: ClaudeCLI.trustFile(a))
            logins[a.id] = (login, now)
            return login
        }
    }

    private func move(_ s: Session, to account: Account, why: String) {
        moving = s.id
        let from = name(s.accountId)
        window.continueOn([s], account: account, why: why) { [weak self] moved, failed in
            guard let self else { return }
            self.moving = nil
            if moved.isEmpty { self.held[s.id] = Date().addingTimeInterval(Self.retryAfter) }
            let reason = moved.isEmpty
                ? failed.first.map { "failed: \($0.why)\($0.stillThere ? "" : "; stopped on \(from)")" } ?? "failed"
                : "moved (\(self.limitText(s)))"
            ContinueLog.write(s, "\(from) → \(account.name)", reason: reason)
            self.review()
        }
    }

    private func waitForReset(_ s: Session, at: Date, now: Date, asked: Bool) {
        if let set = store.scheduledResumes[s.id], set == at || at <= now { return }
        if at <= now { held[s.id] = now.addingTimeInterval(Self.retryAfter) }
        store.scheduleResume(s, at: at) { [weak self] s in self?.window.send("continue", to: s.id) }
        let why = asked ? "the accounts with room would first ask you to share its history with their login" : "no account has room"
        ContinueLog.write(s, "waits on \(name(s.accountId))", reason: "\(why); \"continue\" at \(Format.clock.string(from: at))")
    }

    /// Stopped where it runs, then held at the API account's limit until midnight or until an account has room.
    private func stopAtCap(_ s: Session, rules: FailoverRules) {
        guard let account = store.state.account(s.accountId), let cap = rules.apiDailyCapUSD else { return }
        stopping.insert(s.id)
        // A pane still attached would wake it again the moment it stops.
        window.releaseTerminal(s.id)
        store.apply([.moving(s.id, to: s.accountId)])
        window.toast("API billing reached today's \(usd(cap)) cap: stopping “\(s.title)”. It continues when an account has room.")
        DispatchQueue.global().async { [weak self] in
            let stopped = AccountMove.stop(s, on: account)
            DispatchQueue.main.async {
                guard let self else { return }
                // Capped before it counts as stopped: a review in between would still see its turn running and stop it again.
                ContinueLog.write(s, "stopped on \(account.name)", reason: stopped ? "API cap \(self.usd(cap)) reached" : "API cap reached, but it kept running after claude stop")
                if stopped { self.store.record(MaxwellRecord.capped(s.id, account: account.id, until: APISpend.nextDay(after: Date()))) }
                self.stopping.remove(s.id)
                self.store.apply([.moving(s.id, to: nil)])
                if !stopped { self.window.toast("Couldn't stop “\(s.title)” at the API cap: it kept running after claude stop.", failed: true) }
                self.review()
            }
        }
    }

    private func wakeUp(at date: Date?) {
        guard let date, date != wakeAt else { return }
        wake?.invalidate()
        wakeAt = date
        wake = Timer.scheduledTimer(withTimeInterval: max(date.timeIntervalSinceNow + 1, 1), repeats: false) { [weak self] _ in
            self?.wakeAt = nil
            self?.review()
        }
    }

    private func sleep() {
        wake?.invalidate()
        wake = nil
        wakeAt = nil
    }

    private func name(_ id: AccountID) -> String { store.state.account(id)?.name ?? id }
    private func usd(_ v: Double) -> String { String(format: "$%.2f", v) }

    private func limitText(_ s: Session) -> String {
        guard case .limited(let reset?) = s.phase else { return "at its limit" }
        return "limit lifts \(Format.clock.string(from: reset))"
    }
}

/// `continue.log` in Maxwell's state folder: one line per thing auto-continue did, for reading back later.
enum ContinueLog {
    static var url: URL { Paths.stateDir.appendingPathComponent("continue.log") }
    private static let stamp: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.timeZone = .current; return f }()

    static func write(_ s: Session, _ what: String, reason: String) {
        let line = "\(stamp.string(from: Date()))  \(s.id.prefix(8))  “\(s.title.prefix(60))”  \(what)  \(reason)\n"
        mark("auto-continue: \(line.trimmingCharacters(in: .newlines))")
        guard let data = line.data(using: .utf8) else { return }
        try? FileManager.default.createDirectory(at: Paths.stateDir, withIntermediateDirectories: true)
        if let h = FileHandle(forWritingAtPath: url.path) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else if !FileManager.default.createFile(atPath: url.path, contents: data) {
            mark("auto-continue: couldn't write \(url.path)")
        }
    }
}
