import Foundation

/// Sorts the files a tool names into the repositories they are in, as the board writes their paths.
final class HookPaths {
    /// The files in one repository. `workspace` is any checkout of it.
    struct Group {
        let workspace: Workspace
        var paths: [String]
    }

    /// The session's own repository, or nil when its folder is gone or outside git.
    let home: Workspace?
    private let cwd: String
    private var checkouts: [String: Workspace?] = [:]

    init(cwd: String) {
        self.cwd = cwd
        home = Self.repository(cwd)
    }

    /// A file outside every repository is left out; it doesn't stop the others from being claimed.
    func groups(_ files: [String]) -> [Group] {
        var found: [String: Group] = [:]
        for file in files {
            guard let (workspace, path) = claim(file), ClaimPath.isValid(path) else { continue }
            found[workspace.key, default: Group(workspace: workspace, paths: [])].paths.append(path)
        }
        return found.values.sorted { $0.workspace.key < $1.workspace.key }
            .map { Group(workspace: $0.workspace, paths: Set($0.paths).sorted()) }
    }

    /// The file's own checkout gives the path every worktree of its repository knows it by. It may
    /// be another repository than the session's, or a worktree that lies inside this checkout.
    private func claim(_ file: String) -> (Workspace, String)? {
        let named = Self.absolute(file, from: cwd)
        guard let through = checkout(Self.folder(of: named)) else { return nil }
        // A file that is itself a link counts where it leads, as long as that is the same repository.
        let path = Workspace.truePath(named) ?? named
        guard let own = checkout(Self.folder(of: path)), own.key == through.key,
              let relative = try? own.relative(path) else { return nil }
        return (own, relative)
    }

    private func checkout(_ folder: String) -> Workspace? {
        if let known = checkouts[folder] { return known }
        let found = Self.repository(folder).flatMap { Self.escapes(folder, from: $0) ? nil : $0 }
        checkouts[folder] = .some(found)
        return found
    }

    /// A `.git` folder without a HEAD is no repository, whatever its name says.
    private static func repository(_ folder: String) -> Workspace? {
        guard let found = try? Workspace.resolve(folder), access(found.key + "/HEAD", R_OK) == 0 else { return nil }
        return found
    }

    /// Whether a link on the way to `folder` leads out of a checkout into another repository.
    /// A checkout reached through a link from outside, or nested in another one, is no escape.
    private static func escapes(_ folder: String, from found: Workspace) -> Bool {
        guard let real = Workspace.truePath(folder) else { return true }
        var above = folder
        while above != "/" {
            above = (above as NSString).deletingLastPathComponent
            var info = stat()
            guard above != "/", lstat(above + "/.git", &info) == 0, let root = Workspace.truePath(above) else { continue }
            if !real.hasPrefix(root + "/"), repository(above)?.key != found.key { return true }
        }
        return false
    }

    /// The nearest folder above a path that exists: a new file's own folder may not yet.
    private static func folder(of path: String) -> String {
        var folder = (path as NSString).deletingLastPathComponent
        while folder != "/", !isFolder(folder) { folder = (folder as NSString).deletingLastPathComponent }
        return folder
    }

    private static func isFolder(_ path: String) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue
    }

    static func absolute(_ file: String, from cwd: String) -> String {
        var parts: [Substring] = []
        for part in (file.hasPrefix("/") ? file : cwd + "/" + file).split(separator: "/") {
            switch part {
            case ".": continue
            case "..": _ = parts.popLast()
            default: parts.append(part)
            }
        }
        return "/" + parts.joined(separator: "/")
    }
}
