import Foundation

/// What was read from a reply, kept by its text. Every event asks for the group of every session, and
/// each group reads the last reply again: without this, a few dozen sessions kept the main thread busy.
/// Safe from any thread (model reads work on a copy of the state on their own queue).
final class ReplyMemo<Value> {
    private var values: [String: Value] = [:]
    private let lock = NSLock()
    /// More replies than are ever on show; past it the memo starts over.
    private let limit = 2_000

    func value(for message: String, or read: (String) -> Value) -> Value {
        lock.lock()
        let known = values[message]
        lock.unlock()
        if let known { return known }
        let fresh = read(message)
        lock.lock()
        if values.count >= limit { values.removeAll(keepingCapacity: true) }
        values[message] = fresh
        lock.unlock()
        return fresh
    }
}
