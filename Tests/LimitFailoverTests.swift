import Foundation

/// Auto-continue (`LimitFailover`): what Maxwell does by itself with a background session at its usage limit.
/// The limit lines are the real ones Claude Code 2.1.352 wrote into Maxwell's event log.
func limitFailoverTests() {
    let berlin = TimeZone(identifier: "Europe/Berlin")!
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = berlin
    func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }
    let five = "You've hit your 5-hour limit · resets 9:50pm (Europe/Berlin)"
    let weekly = "You've hit your weekly limit · resets Dec 14 at 4pm (Europe/Berlin)"
    check(LimitLine.resetsAt(five, now: at(2026, 12, 17, 20)) == at(2026, 12, 17, 21, 50), "5-hour line: later today")
    check(LimitLine.resetsAt(five, now: at(2026, 12, 17, 22)) == at(2026, 12, 18, 21, 50), "5-hour line read after that time: tomorrow")
    check(LimitLine.resetsAt("You've hit your 5-hour limit · resets 12am (Europe/Berlin)", now: at(2026, 12, 17, 20)) == at(2026, 12, 18, 0), "12am is midnight")
    check(LimitLine.resetsAt(weekly, now: at(2026, 12, 10, 9)) == at(2026, 12, 14, 16), "weekly line: its date")
    check(LimitLine.resetsAt("You've hit your weekly limit · resets Jan 2 at 3am (Europe/Berlin)", now: at(2026, 12, 30, 9)) == at(2027, 1, 2, 3),
          "a January reset read in December is next year's")
    check(!LimitLine.isLimit("I think you've hit your limit on retries, see above.") && LimitLine.resetsAt("Done. resets 9pm", now: Date()) == nil,
          "a reply that only talks about limits is not the limit line")

    let dirs = ["work": ".claude", "work2": ".claude-w2", "work3": ".claude-w3", "private": ".claude-me", "api": ".claude-api"]
    let rules = Config.parse("auto-continue = on\nauto-continue-skip = private\napi-account = api\napi-daily-cap = $20\n"
                             + dirs.keys.sorted().map { "account = \($0) /Users/me/\(dirs[$0]!)\n" }.joined()).failover
    let parsed = Config.parse("auto-continue = on\nauto-continue-skip = private\napi-account = api\napi-daily-cap = $20\naccount = api /Users/me/.claude-api\n")
    check(rules.on && rules.skip == ["private"] && rules.apiAccount == "api" && rules.apiDailyCapUSD == 20, "config: the four keys")
    check(parsed.accounts.first?.paysByAPI == true, "the api-account bills the API")
    check(Config.parse("api-account = api\n").failover.apiCap == nil && !Config.parse("").failover.on, "API rung and auto-continue are off unless set")

    let now = at(2026, 12, 17, 20)
    func account(_ id: String, used: Double?) -> Account {
        var a = Account(id: id, name: id, configDir: URL(fileURLWithPath: "/Users/me/\(dirs[id]!)"))
        a.fiveHour = used.map { UsageWindow(usedPercent: $0, resetsAt: at(2026, 12, 17, 21, 50)) }
        a.paysByAPI = id == "api"
        return a
    }
    func world(_ used: [String: Double?]) -> AppState {
        AppState(accounts: ["work", "work2", "work3", "private", "api"].map { account($0, used: used[$0] ?? nil) })
    }
    let sid = "7a1e0c55-0000-4000-8000-00000000f00d"
    func limit(_ st: AppState, on acct: String, line: String? = five, error: String = "rate_limit") -> AppState {
        var st = st
        st.sessions[sid] = Session(id: sid, name: "mxtest-auto", accountId: acct, cwd: "/tmp/acme", at: now.addingTimeInterval(-600),
                                   origin: .maxwell, reach: .background(shortId: "7a1e0c55"))
        let h = Hook(at: now.addingTimeInterval(-60), configDir: "/Users/me/\(dirs[acct]!)", sessionId: sid, cwd: "/tmp/acme",
                     transcriptPath: nil, kind: .stopFailed(error: error, message: line))
        return reduce(st, .hook(h))
    }
    var st = limit(world(["work": 100, "work2": 20, "work3": 50, "private": 0]), on: "work")
    check(st.sessions[sid]?.phase == .limited(at(2026, 12, 17, 21, 50)) && st.resting["work"] == at(2026, 12, 17, 21, 50),
          "a limit line limits the session and rests its account until the reset it names")
    check(LimitFailover.step(for: st.sessions[sid]!, in: st, rules: rules, now: now) == .continueOn("work2"),
          "continues on the work account with the most room; private never takes work, though it has the most")
    var landed = reduce(st, .started(sid, "work2", name: "mxtest-auto", cwd: "/tmp/acme", shortId: "7a1e0c55", at: now))
    landed = reduce(landed, .agents(AgentsSnapshot(at: now.addingTimeInterval(5), accountId: "work2", entries: [
        AgentsSnapshot.Entry(sessionId: sid, name: "mxtest-auto", cwd: "/tmp/acme", startedAt: now, reach: .background(shortId: "7a1e0c55"), status: .idle)])))
    check(landed.sessions[sid]?.phase != .limited(at(2026, 12, 17, 21, 50)) && LimitFailover.step(for: landed.sessions[sid]!, in: landed, rules: rules, now: now) == nil,
          "continued on work2 and listed there: no longer limited, nothing more to do (the limit line is not its last reply)")
    var echo = reduce(st, .started(sid, "work2", name: "mxtest-auto", cwd: "/tmp/acme", shortId: "7a1e0c55", at: now))
    echo.resting["work2"] = at(2026, 12, 17, 3)
    var entry = AgentsSnapshot.Entry(sessionId: sid, name: "mxtest-auto", cwd: "/tmp/acme", startedAt: now, reach: .background(shortId: "7a1e0c55"), status: .idle)
    entry.lastMessage = five
    echo = reduce(echo, .agents(AgentsSnapshot(at: now.addingTimeInterval(5), accountId: "work2", entries: [entry])))
    check(LimitFailover.step(for: echo.sessions[sid]!, in: echo, rules: rules, now: now) == nil,
          "landed on work2 with the old limit line still its last reply and a rest there that ended this morning: nothing to do")
    var off = rules; off.on = false
    check(LimitFailover.step(for: st.sessions[sid]!, in: st, rules: off, now: now) == nil, "auto-continue off: nothing moves")
    var moving = st; moving.sessions[sid]?.movingTo = "work2"
    check(LimitFailover.step(for: moving.sessions[sid]!, in: moving, rules: rules, now: now) == nil, "already on its way: not moved twice")

    let other = limit(world(["work": 30, "work2": 20]), on: "work2")
    st.resting["work2"] = other.resting["work2"]
    check(LimitFailover.step(for: st.sessions[sid]!, in: st, rules: rules, now: now) == .continueOn("work3"),
          "an account a turn just hit the limit on rests, though its samples still show room")

    let plain = limit(world(["work2": 20]), on: "work", line: nil)
    check(plain.resting["work"] == nil && LimitFailover.step(for: plain.sessions[sid]!, in: plain, rules: rules, now: now) == nil,
          "a plain 429 with no limit line rests nothing and moves nothing")

    let onPrivate = limit(world(["work2": 20]), on: "private")
    check(LimitFailover.step(for: onPrivate.sessions[sid]!, in: onPrivate, rules: rules, now: now) == nil, "work on a skipped account stays there")

    var full = limit(world(["work": 100, "work2": 100, "work3": 100]), on: "work")
    var apiOff = rules; apiOff.apiDailyCapUSD = nil
    check(LimitFailover.step(for: full.sessions[sid]!, in: full, rules: apiOff, now: now) == .waitForReset(at(2026, 12, 17, 21, 50)),
          "every account limited and the API rung off: it waits for its own reset")
    check(LimitFailover.step(for: full.sessions[sid]!, in: full, rules: rules, now: now) == .continueOnAPI("api", spent: 0, cap: 20),
          "every account limited and the API rung on: API billing")
    check(LimitFailover.step(for: full.sessions[sid]!, in: full, rules: rules, now: now, asks: ["api"]) == .waitForReset(at(2026, 12, 17, 21, 50)),
          "API billing would first ask to share the conversation's history: it waits instead")
    check(LimitFailover.step(for: st.sessions[sid]!, in: st, rules: rules, now: now, asks: ["work2"]) == .continueOn("work3"),
          "an account that would ask to share the history is passed over for the next with room")
    check(LimitFailover.step(for: st.sessions[sid]!, in: st, rules: rules, now: now, asks: ["work2", "work3"]) == .waitForReset(at(2026, 12, 17, 21, 50)),
          "every account with room would ask: it waits for its own reset rather than sit on a question nobody sees")
    let owners = Data("""
        {"type":"session-owner","accountUuid":"aaaa","via":"login","sessionId":"x"}
        {"type":"assistant","message":{"content":"x"}}
        {"type": "session-owner", "accountUuid": "bbbb", "via": "login", "sessionId": "x"}
        {"type":"user","message":{"content":"mentions session-owner in passing"}}
        {"type":"last-prompt","lastPrompt":"continue"}
        """.utf8)
    check(SessionOwner.lastOwner(in: owners) == "bbbb" && SessionOwner.lastOwner(in: Data(#"{"type":"user"}"#.utf8)) == nil,
          "a conversation belongs to the login of its last owner record; none before Claude Code wrote them")
    check(SessionOwner.asking(owner: nil, among: world([:]).accounts) { _ in "x" }.isEmpty
          && SessionOwner.asking(owner: "x", among: world([:]).accounts) { $0.id == "work2" ? "x" : nil } == ["work", "work3", "private", "api"],
          "no owner record: nowhere asks; otherwise every account signed in as someone else, or with an API key")
    let unknown = limit(world(["work": 100, "work2": 100]), on: "work")
    check(LimitFailover.step(for: unknown.sessions[sid]!, in: unknown, rules: rules, now: now) == .waitForReset(at(2026, 12, 17, 21, 50)),
          "an account Maxwell has no sample for might have room: no paid fallback, and never picked")

    func usage(_ s: String, _ cost: Double, _ t: Date) -> Event {
        .usage(UsageSample(at: t, configDir: "/Users/me/.claude-api", sessionId: s, costUSD: cost))
    }
    full = reduce(full, usage("a", 6, now.addingTimeInterval(-50)))
    full = reduce(full, usage("a", 9, now.addingTimeInterval(-40)))
    full = reduce(full, usage("a", 2, now.addingTimeInterval(-30)))   // its process started again
    full = reduce(full, usage("b", 5, now.addingTimeInterval(-20)))
    check(abs(full.spend.spent("api", on: now) - 16) < 0.001, "spend adds what each session's cost grew, a restart counting from zero")
    check(full.spend.spent("api", on: now.addingTimeInterval(86400)) == 0, "a new day starts at zero")
    var ws = reduce(AppState(accounts: [account("work", used: 10)]), .usage(UsageSample(at: now, configDir: "/Users/me/.claude", sessionId: "c", costUSD: 3)))
    check(ws.spend.spent("work", on: now) == 0, "a subscription account's cost estimate is not spend")
    full = reduce(full, usage("b", 9, now.addingTimeInterval(-10)))
    check(LimitFailover.step(for: full.sessions[sid]!, in: full, rules: rules, now: now) == .waitForReset(at(2026, 12, 17, 21, 50)),
          "at the cap: no more API billing, it waits")

    let onAPI = "9b2f0c55-0000-4000-8000-00000000beef"
    full.sessions[onAPI] = Session(id: onAPI, name: "mxtest-api", accountId: "api", cwd: "/tmp/acme", at: now, origin: .maxwell,
                                   reach: .background(shortId: "9b2f0c55"))
    full.sessions[onAPI]?.phase = .working
    check(LimitFailover.overCap(in: full, rules: rules, now: now).map(\.id) == [onAPI], "a turn running on API billing past the cap is stopped")
    full.sessions[onAPI]?.phase = .yourTurn
    check(LimitFailover.overCap(in: full, rules: rules, now: now).isEmpty, "one waiting on you spends nothing and is left alone")
    let midnight = APISpend.nextDay(after: now)
    full = reduce(full, .capped(onAPI, "api", until: midnight))
    check(full.sessions[onAPI]?.phase == .limited(midnight) && full.isResting("api", now: now), "stopped at the cap: limited until midnight, the API rung rests")
    ws = full
    ws.accounts = ws.accounts.map { a in var a = a; if a.id == "work3" { a.fiveHour = UsageWindow(usedPercent: 10, resetsAt: now.addingTimeInterval(3600)) }; return a }
    ws.resting["work3"] = nil
    check(LimitFailover.step(for: ws.sessions[onAPI]!, in: ws, rules: rules, now: now) == .continueOn("work3"),
          "work stopped at the cap goes back to a subscription account as soon as one has room")
    check(LimitFailover.step(for: st.sessions[sid]!, in: st, rules: rules, now: at(2026, 12, 17, 22)) == .waitForReset(at(2026, 12, 17, 22)),
          "its own limit already lifted: \"continue\" right where it is")

    let line = #"{"ts":1797533419778,"configDir":"/Users/me/.claude","hook":{"session_id":"x","hook_event_name":"StopFailure","error":"rate_limit","last_assistant_message":"You've hit your 5-hour limit · resets 9:50pm (Europe/Berlin)"}}"#
    if case .hook(let h)? = EventParser.parse(line: Substring(line)), case .stopFailed(_, let m) = h.kind { check(m == five, "StopFailure keeps the limit line") }
    else { check(false, "StopFailure parses") }
    let cost = #"{"ts":1797533419778,"configDir":"/Users/me/.claude-api","usage":{"session_id":"x","rate_limits":null,"context_window":null,"cost":{"total_cost_usd":0.42}}}"#
    if case .usage(let u)? = EventParser.parse(line: Substring(cost)) { check(u.costUSD == 0.42 && u.fiveHour == nil, "a cost-only status line parses") }
    else { check(false, "cost line parses") }
}
