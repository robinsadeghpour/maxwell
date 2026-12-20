import Foundation

/// `Maxwell <command>` from a shell. Returns nil when the arguments ask for the app.
func runCLI(_ args: [String]) -> Int32? {
    guard let cmd = args.dropFirst().first else { return nil }
    let usage = "usage: Maxwell [install-hooks | uninstall-hooks | accounts | state [--no-judge] | watch [name prefix]]"
    // Asking for help must not start a second app beside the running one.
    if ["-h", "--help"].contains(cmd) { print(usage); return 0 }
    guard !cmd.hasPrefix("-") else { return nil }
    let config = Config.load()
    do {
        switch cmd {
        case "install-hooks":
            print(try HookInstaller.install(accounts: config.accounts, bundledHook: bundledHookURL()))
        case "uninstall-hooks":
            print(try HookInstaller.uninstall(accounts: config.accounts))
        case "render-iconset":
            guard args.count >= 4 else { return 2 }
            try IconArt.writeIconset(args[2], to: URL(fileURLWithPath: args[3]))
        case "logo-sheet":
            // logo-sheet <out.png> <Name=repo root>...: each project's logo, both treatments, both themes.
            guard args.count >= 4 else { return 2 }
            let projects = args.dropFirst(3).map { a -> (String, String) in
                let kv = a.split(separator: "=", maxSplits: 1).map(String.init)
                return (kv[0], Paths.normalize(kv.count > 1 ? kv[1] : ""))
            }
            try ProjectLogos.writeSheet(projects, overrides: config.logos, to: URL(fileURLWithPath: args[2]))
        case "accounts":
            for a in config.accounts { print("\(a.id)\t\(a.configDir.path)\tenv=\(a.configDirEnv ?? "(unset)")") }
        case "titles":
            // Every live session's title and where it comes from. --suggest asks Haiku for the weak
            // ones and prints its titles without saving them.
            var state = EventLog(url: Paths.eventLog).readNew().reduce(into: AppState(accounts: config.accounts)) { reduce(into: &$0, $1) }
            for a in config.accounts { if let snap = AgentsProbe.snapshot(a) { state = reduce(state, .agents(snap)) } }
            let now = Date()
            for s in state.sessions.values.filter({ $0.phase != .ended && now.timeIntervalSince($0.lastEventAt) < 7 * 86400 }).sorted(by: { $0.lastEventAt > $1.lastEventAt }) {
                let source = s.named.flatMap { s.title == $0.text ? ($0.byYou ? "yours" : "model") : nil } ?? (s.nameIsYours ? "rename" : s.hookTitle != nil ? "claude" : s.tabTitle != nil ? "tab" : s.firstPrompt != nil ? "prompt" : "name")
                var line = "  \(s.id.prefix(8))  \(s.weakTitle ? "weak " : "     ") \(source.padding(toLength: 6, withPad: " ", startingAt: 0))  \(s.title)"
                if args.contains("--suggest"), s.weakTitle, s.firstPrompt != nil, let a = state.most5hRoom(now: now) {
                    line += "  →  " + (Titler.title(s, account: a).title ?? "(no answer)")
                }
                print(line)
            }
        case "watch":
            StateAudit.watch(prefix: args.count > 2 ? args[2] : "", config: config)
        case "state":
            StateAudit.state(args: args, config: config)
        default:
            FileHandle.standardError.write(Data((usage + "\n").utf8))
            return 2
        }
        return 0
    } catch {
        FileHandle.standardError.write("maxwell: \(error)\n".data(using: .utf8)!)
        return 1
    }
}

func bundledHookURL() -> URL {
    let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    return exe.deletingLastPathComponent().appendingPathComponent("maxwell-hook")
}
