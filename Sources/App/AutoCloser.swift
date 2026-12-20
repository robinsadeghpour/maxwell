import Foundation

/// Carries out `AutoClose` after every change: finished sessions that stayed quiet are stopped the way
/// Close all does it, each checked again right before, with Undo. One round at a time.
final class AutoCloser {
    private unowned let window: MainWindowController
    private var closing = false
    /// A session the last check before closing turned away isn't asked again for a while.
    private var held: [SessionID: Date] = [:]
    private var seen: [SessionID: Date] = [:]
    private static let retryAfter: TimeInterval = 600
    private var wake: Timer?

    init(window: MainWindowController) { self.window = window }

    private var store: Store { window.store }

    func review() {
        guard let quiet = store.config.autoClose else { return lookAgain(at: nil) }
        let now = Date()
        if let open = window.current { seen[open] = now }
        guard !closing else { return }
        held = held.filter { $0.value > now }
        let review = AutoClose.review(store.state, quiet: quiet, open: window.current, seen: seen, now: now, rules: store.config.rules)
        let due = review.due.filter { held[$0] == nil }
        guard due.isEmpty else { return close(due) }
        lookAgain(at: ([review.nextLook].compactMap { $0 } + held.values).min())
    }

    private func close(_ ids: [SessionID]) {
        closing = true
        store.close(ids.map { ($0, store.state.sessions[$0]?.lastMessage.map(Reply.hash)) }) { [weak self] results in
            guard let self else { return }
            var closed: [Session] = []
            for (s, outcome) in results {
                switch outcome {
                case .closed: closed.append(s); self.window.forget(s.id)
                case .skipped(let why), .failed(let why):
                    self.held[s.id] = Date().addingTimeInterval(Self.retryAfter)
                    mark("auto-close: kept \(s.id.prefix(8)): \(why)")
                }
            }
            self.closing = false
            self.announce(closed)
            self.review()
        }
    }

    private func announce(_ closed: [Session]) {
        guard let first = closed.first else { return }
        mark("auto-close: closed \(closed.map { String($0.id.prefix(8)) }.joined(separator: " "))")
        let what = closed.count == 1 ? "“\(first.title)”" : "\(closed.count) finished sessions"
        let ids = closed.map(\.id)
        window.root.status.show(toast: "Closed \(what). Recently closed keeps the conversation\(closed.count == 1 ? "" : "s").",
                                action: ("Undo", { [weak window] in ids.forEach { window?.reopen($0) } }), seconds: 10)
    }

    private func lookAgain(at: Date?) {
        if let at, let wake, wake.isValid, wake.fireDate == at { return }
        wake?.invalidate()
        wake = at.map { at in
            let t = Timer(fire: at, interval: 0, repeats: false) { [weak self] _ in self?.review() }
            RunLoop.main.add(t, forMode: .common)
            return t
        }
    }
}
