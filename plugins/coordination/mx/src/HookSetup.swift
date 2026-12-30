import Foundation

/// Only an explicit CLI command edits the chosen client's user hooks.
enum HookSetup {
    private struct Problem: Error, CustomStringConvertible {
        let description: String
        init(_ text: String) { description = text }
    }

    static func run(_ arguments: [String]) throws {
        guard arguments.count == 2, ["claude", "codex"].contains(arguments[1]) else {
            throw Problem("Use mx install-hooks or mx uninstall-hooks followed by claude or codex.")
        }
        let tool = arguments[1]
        let install = arguments[0] == "install-hooks"
        let env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser
        let base = env[tool == "claude" ? "CLAUDE_CONFIG_DIR" : "CODEX_HOME"] ?? home.appendingPathComponent(".\(tool)").path
        guard base.hasPrefix("/"), !base.contains("\n") else { throw Problem("Choose an absolute client configuration directory.") }
        let file = URL(fileURLWithPath: base).appendingPathComponent(tool == "claude" ? "settings.json" : "hooks.json")
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath().path,
              !executable.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw Problem("Could not locate mx at a safe path.")
        }
        let changed = try change(file, tool: tool, executable: executable, install: install)
        print((changed ? "Updated " : "No changes to ") + file.path)
        if install && tool == "codex" { print("Review the new commands in Codex with /hooks. Untrusted hooks are skipped.") }
        if changed { print("Restart the affected sessions to pick up the change.") }
    }

    private static func change(_ file: URL, tool: String, executable: String, install: Bool) throws -> Bool {
        let fm = FileManager.default
        // Follow existing account symlinks to their shared settings. Never replace a symlink.
        let target = file.resolvingSymlinksInPath()
        let exists = fm.fileExists(atPath: target.path)
        if !exists && !install { return false }
        if !exists && (try? fm.destinationOfSymbolicLink(atPath: file.path)) != nil {
            throw Problem("The settings link is broken. Nothing was changed.")
        }
        if exists {
            let attrs = try fm.attributesOfItem(atPath: target.path)
            guard (attrs[.type] as? FileAttributeType) == .typeRegular else { throw Problem("Expected a regular settings file.") }
        }
        let original = exists ? try Data(contentsOf: target) : Data("{}".utf8)
        guard (try JSONSerialization.jsonObject(with: original)) is [String: Any],
              let text = String(data: original, encoding: .utf8) else { throw Problem("Expected a JSON object in \(file.path).") }
        var config = try OJSON.parse(text)
        let before = config
        try merge(&config, tool: tool, executable: executable, install: install)
        guard config != before else { return false }
        let encoded = Data((config.serialized() + "\n").utf8)
        _ = try JSONSerialization.jsonObject(with: encoded)
        let dir = target.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let tmp = dir.appendingPathComponent(".mx-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        let mask = umask(0o077)
        defer { umask(mask) }
        try encoded.write(to: tmp, options: .withoutOverwriting)
        guard exists ? try Data(contentsOf: target) == original : !fm.fileExists(atPath: target.path) else {
            throw Problem("The settings changed during setup. Try again.")
        }
        guard rename(tmp.path, target.path) == 0 else { throw Problem("Could not update \(file.path).") }
        return true
    }

    private static func merge(_ config: inout OJSON, tool: String, executable: String, install: Bool) throws {
        var hooks = config["hooks"] ?? .object([])
        guard case .object = hooks else { throw Problem("Expected hooks to be an object. Nothing was changed.") }
        let suffix = " hook \(tool) || true # mx-coordination"
        let quoted = "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let action: OJSON = .object([("type", .string("command")), ("command", .string(quoted + suffix)), ("timeout", .number(2))])
        var events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop", "SessionEnd"]
        if tool == "claude" { events.append("StopFailure") }
        for event in events {
            guard case .array(let original) = hooks[event] ?? .array([]) else {
                throw Problem("Expected an array for \(event). Nothing was changed.")
            }
            var entries = original.filter { group in
                guard case .array(let actions) = group["hooks"], actions.count == 1 else { return true }
                return actions[0]["command"]?.stringValue?.hasSuffix(suffix) != true
            }
            if install {
                var group = OJSON.object([])
                if event == "PreToolUse" || event == "PostToolUse" {
                    group.set("matcher", .string(tool == "codex" ? "^apply_patch$" : "^(Edit|Write|MultiEdit|NotebookEdit)$"))
                }
                group.set("hooks", .array([action]))
                entries.append(group)
            }
            if entries != original { hooks.set(event, entries.isEmpty ? nil : .array(entries)) }
        }
        if hooks != (config["hooks"] ?? .object([])) {
            config.set("hooks", hooks == .object([]) ? nil : hooks)
        }
    }
}
