import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "hook":
    // Never a usage error: an exit code of 2 from a hook blocks the edit it was asked about.
    exit(CoordinationHook.run(tool: arguments.dropFirst().first ?? ""))
case "--version", "version":
    print("mx 0.1.0")
#if MAXWELL_PLUGIN
case "plugin":
    CoordinationPlugin.run()
#endif
case "install-hooks", "uninstall-hooks":
    do {
        try HookSetup.run(arguments)
    } catch {
        FileHandle.standardError.write(Data("mx: \(error)\n".utf8))
        exit(1)
    }
default:
    exit(Commands.run(arguments))
}
