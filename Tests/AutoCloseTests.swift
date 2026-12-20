import Foundation

/// Which finished sessions close by themselves, and which stay.
func autoCloseTests() {
    let quiet = AutoClose.defaultQuiet, ended = 20.0, at = ended + quiet
    func said(_ line: String, judged: Judgment.Verdict? = nil, check: DoneCheck? = nil, at: Double = at) -> AppState {
        var st = reduce(AppState(accounts: accounts), hook(.promptSubmitted(prompt: "ship the fix", title: nil), at: 10))
        st = reduce(st, hook(.stopped(lastMessage: "Merged and released.\n\n\(line)"), at: ended))
        st = evidence(st, "s1", at: at, check: check, verdict: judged)
        return st
    }
    func due(_ st: AppState, open: SessionID? = nil, at: Double = at) -> [SessionID] {
        AutoClose.review(st, quiet: quiet, open: open, now: t0.addingTimeInterval(at), rules: rules).due
    }
    let safe = said("**Safe to close** · v0.1.17 shipped")
    check(due(safe) == ["s1"], "a session that says safe, passes every check and stayed quiet is due")

    let early = AutoClose.review(safe, quiet: quiet, open: nil, now: t0.addingTimeInterval(at - 60), rules: rules)
    check(early == AutoClose.Review(due: [], nextLook: t0.addingTimeInterval(at)), "before the quiet time it waits, and says when to look again")

    check(due(safe, open: "s1").isEmpty, "the session you have open stays")
    let left = AutoClose.review(safe, quiet: quiet, open: nil, seen: ["s1": t0.addingTimeInterval(at - 5)], now: t0.addingTimeInterval(at), rules: rules)
    check(left == AutoClose.Review(due: [], nextLook: t0.addingTimeInterval(at - 5 + quiet)), "the quiet time starts over when you leave a session you looked at")
    check(due(reduce(safe, .pinned("s1", true))).isEmpty, "a pinned session stays")
    check(due(said("**Not done** · PR #25 waiting on CI", judged: .finished)).isEmpty, "a session that says not done stays")
    check(due(said("**Needs you** · pick a name", judged: .finished)).isEmpty, "a session that needs you stays")
    check(due(said("All merged.", judged: .finished)).isEmpty, "a model read alone never closes a session")

    var dirty = pass
    dirty.dirtyFiles = 2
    check(due(said("**Safe to close** · shipped", check: dirty)).isEmpty, "its word is not enough: uncommitted work keeps it")

    let working = reduce(safe, hook(.promptSubmitted(prompt: "one more thing", title: nil), at: at - 1))
    check(due(working).isEmpty, "a session that went on working stays")

    let marked = reduce(said("**Safe to close** · shipped"), .marked("s1", .yourTurn, at: t0.addingTimeInterval(ended + 1)))
    check(due(marked).isEmpty, "a session you moved to Your turn stays")
    let markedSafe = reduce(said("All merged."), .marked("s1", .safe, at: t0.addingTimeInterval(60)))
    check(due(markedSafe).isEmpty && due(markedSafe, at: 60 + quiet) == ["s1"], "a session you marked safe is due after the quiet time from your mark")

    let reopened = reduce(safe, .reopened("s1", at: t0.addingTimeInterval(ended + 2)))
    check(due(reopened).isEmpty, "a session you reopened stays, however long it is quiet")
    var again = reduce(reopened, hook(.promptSubmitted(prompt: "also tag it", title: nil), at: 40))
    again = reduce(again, hook(.stopped(lastMessage: "Tagged.\n\n**Safe to close** · tagged"), at: 50))
    again = evidence(again, "s1", at: 50 + quiet, verdict: nil)
    check(due(again, at: 50 + quiet) == ["s1"], "after another finished turn a reopened session is due again")

    check(Config().autoClose == nil && Config.parse(Config.starter).autoClose == nil, "sessions never close by themselves unless you ask")
    check(Config.parse("auto-close = on").autoClose == 600 && Config.parse("auto-close = 1h").autoClose == 3600
          && Config.parse("auto-close = off").autoClose == nil && Config.parse("auto-close = 0m").autoClose == nil, "auto-close parses")
}
