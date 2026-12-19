import Foundation

/// What Maxwell does by itself when a background session stops at its account's usage limit
/// (config `auto-continue = on`): it continues the same conversation on the account with the most
/// room; when no account has room it waits for the limit to lift and sends "continue" there. Only
/// when every other account is at its limit, and an API account and a daily cap are configured,
/// does it continue on API billing, and it stops that work at the cap. The rules are Woz's
/// (`claude-seats` on the agent server): a limited account rests until its reset, else an hour;
/// paid fallback needs an explicit usage limit on every subscription account.
struct FailoverRules: Equatable {
    var on = false
    /// `auto-continue-skip`: accounts Maxwell never continues work onto, nor moves work off (a personal account).
    var skip: Set<AccountID> = []
    /// `api-account`: the account that bills the Anthropic API.
    var apiAccount: AccountID?
    /// `api-daily-cap`: US dollars the API account may spend per local day. Unset or 0: the API rung is off.
    var apiDailyCapUSD: Double?

    var apiCap: (account: AccountID, usd: Double)? {
        guard let a = apiAccount, let cap = apiDailyCapUSD, cap > 0 else { return nil }
        return (a, cap)
    }
}

enum FailoverStep: Equatable {
    /// Continue the conversation there now.
    case continueOn(AccountID)
    /// Every subscription account is at its limit: continue on API billing, `spent` of `cap` used today.
    case continueOnAPI(AccountID, spent: Double, cap: Double)
    /// Nowhere has room: send "continue" on its own account when its limit lifts.
    case waitForReset(Date)
}

extension FailoverStep {
    var moves: Bool { if case .waitForReset = self { return false }; return true }
}

enum LimitFailover {
    /// How long an account rests after a limit that names no reset (Woz's `REST`).
    static let unnamedRest: TimeInterval = 3600

    /// The next thing to do for one session, or nil when it isn't Maxwell's to move: not a background
    /// session at a real usage limit, already on its way, or on an account the rules skip.
    /// `asks` lists the accounts where Claude Code would first ask the user to share the conversation's
    /// history with another login: continuing there would leave the session on a question nobody sees.
    static func step(for s: Session, in state: AppState, rules: FailoverRules, now: Date, asks: Set<AccountID> = []) -> FailoverStep? {
        guard rules.on, case .background = s.reach, !s.isCloud, s.movingTo == nil, !rules.skip.contains(s.accountId),
              case .limited(let reset) = s.phase, let own = state.account(s.accountId) else { return nil }
        // A rest that already ended says nothing about this limit: counting it would read a session that just
        // landed here, its last reply still the old account's limit line, as a limit that lifted.
        let rest = state.resting[own.id].flatMap { $0 > now ? $0 : nil }
        let ownLiftsAt = [reset, rest, own.limitResetsAt(now: now)].compactMap { $0 }.max()
        // A limited reply with no limit behind it (a plain 429) isn't a reason to move.
        guard let lifts = ownLiftsAt else { return nil }
        if lifts <= now { return .waitForReset(now) }
        if let target = roomiest(in: state, rules: rules, excluding: asks.union([own.id]), now: now) { return .continueOn(target.id) }
        if let api = rules.apiCap, own.id != api.account, !asks.contains(api.account), state.account(api.account) != nil, !state.isResting(api.account, now: now),
           allLimited(in: state, rules: rules, now: now) {
            let spent = state.spend.spent(api.account, on: now)
            if spent < api.usd { return .continueOnAPI(api.account, spent: spent, cap: api.usd) }
        }
        return .waitForReset(lifts)
    }

    /// Where limited work goes: a subscription account the rules allow, not resting nor at a limit its
    /// samples show, the one with the most room first. One Maxwell has no usage sample for may be
    /// logged out or at its limit too, so it is never picked.
    static func roomiest(in state: AppState, rules: FailoverRules, excluding: Set<AccountID>, now: Date) -> Account? {
        subscriptions(in: state, rules: rules)
            .filter { !excluding.contains($0.id) && $0.usedPercent != nil && !limited($0, in: state, now: now) }
            .min { ($0.usedPercent ?? 100) < ($1.usedPercent ?? 100) }
    }

    /// Paid fallback needs an explicit limit on every subscription account, as Woz's does: one Maxwell
    /// knows nothing about might have room.
    static func allLimited(in state: AppState, rules: FailoverRules, now: Date) -> Bool {
        let accounts = subscriptions(in: state, rules: rules)
        return !accounts.isEmpty && accounts.allSatisfy { limited($0, in: state, now: now) }
    }

    private static func subscriptions(in state: AppState, rules: FailoverRules) -> [Account] {
        state.accounts.filter { !$0.paysByAPI && $0.id != rules.apiAccount && !rules.skip.contains($0.id) }
    }

    private static func limited(_ a: Account, in state: AppState, now: Date) -> Bool {
        a.limitResetsAt(now: now) != nil || state.isResting(a.id, now: now)
    }

    /// Turns running on API billing once today's spend reached the cap: Maxwell stops them. One waiting
    /// on you spends nothing, and "continue" after a stop would start a turn nobody asked for.
    static func overCap(in state: AppState, rules: FailoverRules, now: Date) -> [Session] {
        guard let api = rules.apiCap, state.spend.spent(api.account, on: now) >= api.usd else { return [] }
        return state.sessions.values.filter { s in
            guard s.accountId == api.account, case .background = s.reach, s.movingTo == nil else { return false }
            return s.phase == .working
        }
    }

    /// When the answer to `step` can change with nothing else happening: the earliest rest that ends.
    static func nextLook(in state: AppState, now: Date) -> Date? {
        let ends = state.resting.values.filter { $0 > now } + state.accounts.compactMap { $0.limitResetsAt(now: now) }
        return ends.min()
    }
}

/// What API accounts spent, per local day. Each session's status line reports its cost so far, so the
/// spend is how much each report grew; a process that starts again reports from zero.
struct APISpend: Equatable {
    private(set) var byDay: [String: [AccountID: Double]] = [:]
    private var lastReport: [String: Double] = [:]

    mutating func add(_ total: Double, session: SessionID, account: AccountID, at: Date) {
        let key = account + "/" + session
        let last = lastReport[key] ?? 0
        let grew = total >= last ? total - last : total
        lastReport[key] = total
        guard grew > 0 else { return }
        byDay[Self.day(at), default: [:]][account, default: 0] += grew
    }

    func spent(_ account: AccountID, on date: Date) -> Double { byDay[Self.day(date)]?[account] ?? 0 }

    static func day(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// When the cap starts again: the next local midnight.
    static func nextDay(after date: Date) -> Date {
        let cal = Calendar.current
        return cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: date)) ?? date.addingTimeInterval(86400)
    }
}
