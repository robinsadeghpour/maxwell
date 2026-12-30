import Foundation

/// The files a tool call changes, as the payload names them. Only tools that say exactly which
/// files they write count: reads and shell commands never do.
enum HookEdit {
    static func files(_ fields: [String: Any], _ agent: HookAgent) -> [String] {
        guard let tool = fields["tool_name"] as? String else { return [] }
        let input = fields["tool_input"], response = fields["tool_response"]
        let named: [String]
        switch (agent, tool) {
        case (.claude, "Edit"), (.claude, "Write"), (.claude, "MultiEdit"), (.claude, "NotebookEdit"):
            named = claudeFiles(input) + claudeFiles(response)
        case (.codex, "apply_patch"):
            named = codexFiles(input) + codexFiles(response)
        default:
            named = []
        }
        var seen = Set<String>()
        return named.filter { !$0.isEmpty && !$0.contains("\0") && seen.insert($0).inserted }
    }

    private static func claudeFiles(_ value: Any?) -> [String] {
        guard let value = value as? [String: Any] else { return [] }
        return ["file_path", "notebook_path", "filePath"].compactMap { value[$0] as? String }
            .map { $0.hasPrefix("~/") ? NSHomeDirectory() + $0.dropFirst() : $0 }
    }

    /// Codex sends the patch text as `command`; other versions send it as `input`, as the bare
    /// value or as an argument list, or send the parsed changes instead.
    private static func codexFiles(_ value: Any?) -> [String] {
        if let patch = value as? String { return patchedFiles(patch) }
        guard let value = value as? [String: Any] else { return [] }
        let texts = ["command", "input", "patch"].flatMap { key -> [String] in
            (value[key] as? String).map { [$0] } ?? value[key] as? [String] ?? []
        }
        return texts.flatMap(patchedFiles) + changedFiles(value["changes"])
    }

    /// The files named by the headers of a `*** Begin Patch` envelope. Every line of file content
    /// starts with "+", "-" or a space, so a header quoted inside a file is never taken for one.
    static func patchedFiles(_ patch: String) -> [String] {
        let headers = ["*** Add File: ", "*** Update File: ", "*** Delete File: ", "*** Move to: "]
        var files: [String] = [], inside = false
        // By byte: Swift reads "\r\n" as one character, which a split at "\n" would miss.
        for bytes in patch.utf8.split(separator: 0x0A) where bytes.starts(with: "*** ".utf8) {
            let line = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if line == "*** Begin Patch" { inside = true; continue }
            if line == "*** End Patch" { inside = false; continue }
            guard inside, let header = headers.first(where: line.hasPrefix) else { continue }
            files.append(line.dropFirst(header.count).trimmingCharacters(in: .whitespaces))
        }
        return files
    }

    /// Codex's parsed changes: `{path: {type, move_path}}`, `{path: {update: {move_path}}}` or
    /// `[{path, kind: {type, move_path}}]`.
    private static func changedFiles(_ changes: Any?) -> [String] {
        if let byPath = changes as? [String: Any] {
            return byPath.flatMap { [$0.key] + movedTo($0.value) }
        }
        return (changes as? [[String: Any]] ?? []).flatMap { change in
            (change["path"] as? String).map { [$0] + movedTo(change) + movedTo(change["kind"]) } ?? []
        }
    }

    private static func movedTo(_ change: Any?) -> [String] {
        guard let change = change as? [String: Any] else { return [] }
        let update = change["update"] as? [String: Any]
        return [change["move_path"], update?["move_path"]].compactMap { $0 as? String }
    }
}
