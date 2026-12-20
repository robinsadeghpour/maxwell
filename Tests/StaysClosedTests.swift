import Foundation

/// Closed sessions that came back, and sessions shown in the wrong group although Claude Code's own
/// files said better. Shapes from Claude Code 2.1.353.
func staysClosedTests() {
    let account = Account(id: "work", name: "work", configDir: Paths.home.appendingPathComponent(".claude"))
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
    func hook(_ kind: Hook.Kind, at s: Double) -> Event {
        .hook(Hook(at: at(s), configDir: account.configDir.path, sessionId: "s1", cwd: "/tmp/x", transcriptPath: nil, kind: kind))
    }
    func listing(at s: Double, pid: Int? = 42, status: AgentsSnapshot.Status = .idle, statusAt: Double? = nil, work: Int? = nil) -> Event {
        var e = AgentsSnapshot.Entry(sessionId: "s1", name: "n", cwd: "/tmp/x", startedAt: t0, reach: .background(shortId: "s1"), status: status, pid: pid)
        e.statusAt = statusAt.map(at)
        e.runningTasks = []
        e.job = work.map { JobState(state: "working", tempo: "active", needs: nil, detail: nil, work: $0, updatedAt: nil) }
        return .agents(AgentsSnapshot(at: at(s), accountId: "work", entries: [e], stopped: pid == nil ? ["s1": "s1"] : [:]))
    }
    func fold(_ events: [Event]) -> AppState { events.reduce(into: AppState(accounts: [account])) { reduce(into: &$0, $1) } }
    func group(_ st: AppState, at s: Double) -> PhaseGroup? { st.group(st.sessions["s1"]!, now: at(s), rules: GroupRules()) }
    let turn = [hook(.promptSubmitted(prompt: "go", title: nil), at: 0), hook(.stopped(lastMessage: "Merged."), at: 10), listing(at: 20, statusAt: 10)]
    func closed(after events: [Event]) -> AppState {
        let st = fold(events)
        return reduce(st, .closed(ClosedSession(at: at(100), session: st.sessions["s1"]!, checks: [])))
    }

    // MARK: closed stays closed

    // Claude Code stopped it while it waited; a scheduled wake-up keeps it listed without a process for good.
    let record = #"[{"id":"s1","cwd":"/tmp/x","kind":"background","startedAt":1800000000000,"sessionId":"s1","name":"n","state":"working"}]"#
    func leftover(at s: Double) -> Event { .agents(EventParser.parseAgents(Data(record.utf8), accountId: "work", at: at(s))!) }
    var st = closed(after: turn + [leftover(at: 60)])
    for s: Double in [101, 130, 9 * 3600] { st = reduce(st, leftover(at: s)) }
    check(group(st, at: 9 * 3600) == .recentlyClosed, "a record without a process doesn't bring a closed session back")
    st = reduce(closed(after: turn), listing(at: 99, statusAt: 10))
    check(group(st, at: 101) == .recentlyClosed, "a listing taken before the close doesn't bring it back")
    st = reduce(st, .agents(AgentsSnapshot(at: at(130), accountId: "work", entries: [])))
    check(group(st, at: 131) == .recentlyClosed, "nor does the one after it")
    st = reduce(reduce(st, hook(.sessionStart(source: "resume"), at: 200)), listing(at: 214, pid: 77, statusAt: 203))
    check(group(st, at: 215) == .yourTurn && st.closed["s1"] == nil, "started again in a terminal: it is back")
    st = reduce(reduce(closed(after: turn), .reopened("s1", at: at(110))), listing(at: 124, pid: 77, statusAt: 113))
    check(group(st, at: 125) == .yourTurn, "reopened: it is back")

    // MARK: the turn is over, an agent it started is not

    func afterTurn(_ reply: String) -> AppState {
        fold([hook(.promptSubmitted(prompt: "go", title: nil), at: 0), listing(at: 1, status: .busy, statusAt: 0, work: 0),
              hook(.stopped(lastMessage: reply), at: 20), listing(at: 24, status: .busy, statusAt: 0, work: 1)])
    }
    let safe = afterTurn("Merged.\n\n**Safe to close** · PR merged")
    check(group(safe, at: 25) == .yourTurn, "a finished turn with an agent left open isn't Working")
    check(safe.checks(safe.sessions["s1"]!, now: at(25), rules: GroupRules()).first { $0.kind == .idle }?.detail == "1 background task running", "and says what still runs")
    check(group(afterTurn("Built it.\n\n**Needs you** · pick a name"), at: 25) == .needsYou, "a question shows while the agent runs")
    let waits = afterTurn("Started two reviewers.\n\n**Not done** · waiting for the reviews")
    check(group(waits, at: 25) == .working && waits.sessions["s1"]?.waitingOn == "1 background task running", "waiting for its agents is Working")
    let next = fold([listing(at: 0, status: .busy, statusAt: 0, work: 1)]).sessions["s1"]
    check(next?.onlyAgentsRun == false, "no turn seen to end: busy is busy")
    let reported = reduce(reduce(safe, hook(.promptSubmitted(prompt: "<task-notification>", title: nil), at: 40)), listing(at: 41, status: .busy, statusAt: 40, work: 1))
    check(group(reported, at: 42) == .working, "the agent's report starts a new turn")
    let noHook = reduce(safe, listing(at: 41, status: .busy, statusAt: 40, work: 1))
    check(group(noHook, at: 42) == .working, "also when no prompt hook came with it")

    // MARK: whose uncommitted files

    let began = at(0)
    let dates: [String: Date] = ["old.txt": at(-500), "new.txt": at(5), "moved.txt": at(-9)]
    func count(_ s: String, _ from: Date?) -> UncommittedFiles { UncommittedFiles.count(s, began: from) { dates[$0] } }
    check(count("?? old.txt\0 M new.txt\0", began) == .init(own: 1, older: 1), "a file from before the session isn't its own")
    check(count(" D gone.txt\0", began) == .init(own: 1), "a deleted file has no date: it counts")
    check(count("R  moved.txt\0from.txt\0?? old.txt\0", began) == .init(older: 2), "a rename is one file")
    check(count("?? old.txt\0 M new.txt\0", nil) == .init(own: 2), "in a worktree, or with no start known, every file counts")
    check(count("", began) == .init(), "clean")

    func verdict(_ c: DoneCheck, _ message: String) -> PhaseGroup? {
        var st = fold([hook(.promptSubmitted(prompt: "go", title: nil), at: 0), hook(.stopped(lastMessage: message), at: 10), listing(at: 20, statusAt: 10)])
        st = reduce(st, .doneCheck("s1", c))
        return group(st, at: 22)
    }
    let shared = DoneCheck(at: at(21), repo: true, dirtyFiles: 0, olderDirtyFiles: 3, unpushed: 0, pr: .none("on main, no PR"), branch: "main")
    let line = "All merged. If you want, I can also tidy the old flag.\n\n**Safe to close** · merged and live"
    check(verdict(shared, line) == .safeToClose, "stray files from before it and a courtesy don't hold back a session that says it is safe")
    var own = shared
    own.dirtyFiles = 1
    check(verdict(own, line) == .yourTurn, "its own uncommitted file does")
    check(verdict(shared, "All merged. If you want, I can also tidy the old flag.") == .yourTurn, "without the line, an offer is still your turn")

    // MARK: phrases

    let phrases = PhraseSearch(Reply.offerPhrases)
    for p in Reply.offerPhrases { check(phrases.found(in: "Done. " + p + "x") && phrases.found(in: p), "finds \(p)") }
    check(phrases.found(in: "mo\u{308}chtest du das?") && phrases.found(in: "m\u{F6}chtest du das?"), "an accent in either spelling")
    check(!phrases.found(in: "") && !phrases.found(in: "merged and live") && !phrases.found(in: "want me t"), "nothing where there is nothing, or only a beginning")
}
