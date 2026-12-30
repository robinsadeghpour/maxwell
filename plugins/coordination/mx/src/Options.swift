import Foundation

/// The command was written wrongly, as opposed to one that failed.
struct UsageError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message + " See: mx help" }
}

enum Command: String {
    case who, conflicts, context, claim, done, ask, inbox, decisions, decide

    var flags: Set<String> {
        switch self {
        case .context: return ["--json", "--relevant"]
        case .inbox: return ["--json", "--all"]
        default: return ["--json"]
        }
    }

    var valued: Set<String> {
        switch self {
        case .who, .context: return ["--id", "--file"]
        case .claim: return ["--id", "--summary"]
        case .decisions: return ["--id", "--since"]
        default: return ["--id"]
        }
    }

    var takesWords: Bool { [.claim, .ask, .decide].contains(self) }
}

/// What followed the command. Options can stand anywhere; after `--` everything is a word.
struct Options {
    private(set) var words: [String] = []
    private var flags: Set<String> = []
    private var values: [String: String] = [:]

    init(_ arguments: [String], for command: Command) throws {
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            if argument == "--" {
                words += rest
                break
            }
            let pair = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if !argument.hasPrefix("--") {
                words.append(argument)
            } else if command.flags.contains(argument) {
                flags.insert(argument)
            } else if command.valued.contains(pair[0]) {
                guard let value = pair.count == 2 ? pair[1] : rest.popFirst() else { throw UsageError("\(pair[0]) needs a value.") }
                values[pair[0]] = value
            } else {
                throw UsageError("mx \(command.rawValue) has no option \(PlainText.line(pair[0], limit: 40)).")
            }
        }
        if !command.takesWords, let extra = words.first {
            throw UsageError("mx \(command.rawValue) doesn't take \(PlainText.line(extra, limit: 40)).")
        }
    }

    func has(_ flag: String) -> Bool { flags.contains(flag) }
    func value(_ name: String) -> String? { values[name] }

    /// "90s", "30m", "2h" or "7d" in seconds.
    static func seconds(_ text: String) throws -> Double {
        let units: [Character: Double] = ["s": 1, "m": 60, "h": 3600, "d": 86400]
        guard let unit = text.last.flatMap({ units[$0] }), let count = Int(text.dropLast()), count > 0 else {
            throw UsageError("--since takes a time such as 30m, 2h or 7d.")
        }
        return Double(count) * unit
    }
}
