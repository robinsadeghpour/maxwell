import Foundation

enum HookAgent: String { case claude, codex }

enum HookPhase: String { case working, idle }

/// What a hook event means for the board.
enum HookChange {
    case phase(HookPhase)
    case willEdit([String])
    case edited([String])
    case left
}

/// The few fields of a hook payload the board needs. The rest (prompts, file contents, patches,
/// tool output) is dropped here and never reaches the board.
struct HookPayload {
    let agent: HookAgent
    let sessionId: String
    let cwd: String
    /// nil when the event says nothing about who is working on what.
    let change: HookChange?

    init?(_ input: Data, agent: HookAgent) {
        guard let fields = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
              let id = fields["session_id"] as? String, HookAdvice.isSafe(sessionId: id),
              let cwd = fields["cwd"] as? String, cwd.hasPrefix("/"),
              let event = fields["hook_event_name"] as? String else { return nil }
        self.agent = agent
        self.sessionId = id
        self.cwd = cwd
        self.change = Self.change(event, fields, agent)
    }

    private static func change(_ event: String, _ fields: [String: Any], _ agent: HookAgent) -> HookChange? {
        switch event {
        case "SessionStart":
            // Compaction can happen in the middle of a turn: the session's phase stays what it was.
            return fields["source"] as? String == "compact" ? nil : .phase(.idle)
        case "UserPromptSubmit": return .phase(.working)
        case "Stop", "StopFailure": return .phase(.idle)
        case "SessionEnd": return .left
        case "PreToolUse":
            let files = HookEdit.files(fields, agent)
            return files.isEmpty ? nil : .willEdit(files)
        case "PostToolUse":
            let files = HookEdit.files(fields, agent)
            return files.isEmpty ? nil : .edited(files)
        default: return nil
        }
    }
}
