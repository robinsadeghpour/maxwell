import Foundation

/// Which finished sessions Maxwell closes by itself (`auto-close`), and when to look again.
///
/// Stricter than Safe to close: the session has to say it is done in its own status line (or you marked
/// it safe), a model read alone is not enough, and it has to have been quiet for a while. A session you
/// pinned, have open, or reopened stays until you are done with it.
enum AutoClose {
    /// `auto-close = on`.
    static let defaultQuiet: TimeInterval = 10 * 60

    struct Review: Equatable {
        var due: [SessionID] = []
        /// When the next finished session will have been quiet long enough.
        var nextLook: Date?
    }

    /// `seen`: when each session was last on screen. Its quiet time starts over when you leave it.
    static func review(_ state: AppState, quiet: TimeInterval, open: SessionID?, seen: [SessionID: Date] = [:], now: Date, rules: GroupRules) -> Review {
        var out = Review()
        let finished = state.sessions.values.filter { $0.id != open && state.saysFinished($0) }
        for s in finished.sorted(by: { ($0.lastEventAt, $0.id) < ($1.lastEventAt, $1.id) }) {
            let last = [s.lastEventAt, state.mark(s)?.at, seen[s.id]].compactMap { $0 }.max()!
            let at = last.addingTimeInterval(quiet)
            if at > now {
                out.nextLook = min(out.nextLook ?? at, at)
            } else if state.group(s, now: now, rules: rules) == .safeToClose {
                out.due.append(s.id)
            }
        }
        return out
    }
}

private extension AppState {
    /// Cheap facts only: the checks behind the verdict are read for sessions that pass these.
    func saysFinished(_ s: Session) -> Bool {
        guard s.phase == .yourTurn, case .background = s.reach, !pins.contains(s.id) else { return false }
        // Reopened to read or go on: it counts as finished again only after another turn.
        if let reopened = reopenedAt[s.id], s.turnAt.map({ $0 <= reopened }) ?? true { return false }
        if let mark = mark(s) { return mark.mark == .safe }
        return s.lastMessage.flatMap(Wrap.parse)?.state == .safe
    }
}
