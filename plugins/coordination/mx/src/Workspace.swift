import Foundation

/// A problem worth telling the person or agent who ran the command, in words they can act on.
struct CoordinationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// One checkout of a repository. `key` is the same for every linked worktree of it, and is what
/// keeps one repository's sessions out of another's answers.
///
/// Git's own files are read instead of running git, because a repository's config can name
/// programs for git to run.
struct Workspace {
    let root: String
    let key: String

    static func resolve(_ cwd: String) throws -> Workspace {
        guard var folder = truePath(cwd) else { throw CoordinationError("That folder doesn't exist.") }
        while true {
            let entry = folder == "/" ? "/.git" : folder + "/.git"
            var info = stat()
            if lstat(entry, &info) == 0 {
                return Workspace(root: folder, key: try commonDirectory(entry: entry, info: info, root: folder))
            }
            if folder == "/" { throw CoordinationError("Not inside a git repository.") }
            folder = (folder as NSString).deletingLastPathComponent
        }
    }

    /// The path as every checkout of this repository would write it. Takes an absolute path or
    /// one relative to the root; "." is the whole repository. Symlinks are followed first, so a
    /// link that leads out of the checkout is refused.
    func relative(_ path: String) throws -> String {
        guard !path.isEmpty, path.utf8.count <= 1024, !ClaimPath.hasUnprintable(path) else {
            throw CoordinationError("That path is empty, too long or has unprintable characters.")
        }
        var existing = path.hasPrefix("/") ? path : root + "/" + path
        var missing: [String] = []
        while Self.truePath(existing) == nil {
            var info = stat()
            let name = (existing as NSString).lastPathComponent
            guard lstat(existing, &info) != 0, errno == ENOENT || errno == ENOTDIR, name != "..", existing != "/" else {
                throw CoordinationError("Can't follow that path: \(path)")
            }
            if name != "." { missing.insert(name, at: 0) }
            existing = (existing as NSString).deletingLastPathComponent
        }
        let found = Self.truePath(existing) ?? existing
        let parts = ClaimPath.parts(found) + missing
        let base = ClaimPath.parts(root)
        guard parts.count >= base.count, zip(base, parts).allSatisfy({ $0 == $1 }) else {
            throw CoordinationError("That path is outside this checkout: \(path)")
        }
        let inside = parts.dropFirst(base.count)
        return inside.isEmpty ? "." : inside.joined(separator: "/")
    }

    /// Absolute, symlinks followed, in the case the disk has it. Nil when it doesn't exist.
    static func truePath(_ path: String) -> String? {
        guard !path.isEmpty, !path.utf8.contains(0), let found = realpath(path, nil) else { return nil }
        defer { free(found) }
        return String(cString: found)
    }

    // MARK: Git's layout

    private static let refused = CoordinationError("This folder's .git doesn't belong to it. If you moved the worktree, run: git worktree repair")

    /// A `.git` folder is the repository itself. A `.git` file or link only points at one, and
    /// anyone can write a pointer, so the repository has to agree before it is believed.
    private static func commonDirectory(entry: String, info: stat, root: String) throws -> String {
        if info.st_mode & S_IFMT == S_IFDIR {
            guard let folder = truePath(entry) else { throw refused }
            return folder
        }
        let target: String
        if info.st_mode & S_IFMT == S_IFLNK {
            target = entry
        } else {
            guard let line = firstLine(entry), line.hasPrefix("gitdir:") else { throw refused }
            target = absolute(line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces), from: root)
        }
        guard let gitDirectory = truePath(target) else { throw refused }
        if let common = firstLine(gitDirectory + "/commondir") {
            return try linkedWorktree(gitDirectory, common: common, entry: entry)
        }
        return try separateDirectory(gitDirectory, root: root)
    }

    /// A linked worktree lives at `<repository>/worktrees/<name>` and names the `.git` file that points to it.
    private static func linkedWorktree(_ gitDirectory: String, common: String, entry: String) throws -> String {
        guard let shared = truePath(absolute(common, from: gitDirectory)),
              (gitDirectory as NSString).deletingLastPathComponent == shared + "/worktrees",
              let back = firstLine(gitDirectory + "/gitdir"),
              let named = truePath(absolute(back, from: gitDirectory)), named == truePath(entry)
        else { throw refused }
        return shared
    }

    /// A submodule (whose config names its checkout) or a repository made with `--separate-git-dir`.
    private static func separateDirectory(_ gitDirectory: String, root: String) throws -> String {
        guard access(gitDirectory + "/HEAD", R_OK) == 0 else { throw refused }
        if let checkout = configuredWorktree(gitDirectory) {
            guard truePath(absolute(checkout, from: gitDirectory)) == root else { throw refused }
        } else if (gitDirectory as NSString).lastPathComponent == ".git" {
            throw refused
        }
        return gitDirectory
    }

    private static func configuredWorktree(_ gitDirectory: String) -> String? {
        guard let config = smallFile(gitDirectory + "/config") else { return nil }
        for line in config.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, pair[0].lowercased() == "worktree" {
                return pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        return nil
    }

    private static func absolute(_ path: String, from folder: String) -> String {
        path.hasPrefix("/") ? path : folder + "/" + path
    }

    private static func firstLine(_ path: String) -> String? {
        smallFile(path)?.split(whereSeparator: \.isNewline).first.map(String.init)
    }

    /// Regular files only, and never more than 64 KB: a pipe in place of a git file would hang us.
    private static func smallFile(_ path: String) -> String? {
        let file = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 65536 else { return nil }
        var bytes = [UInt8](repeating: 0, count: Int(info.st_size))
        let count = read(file, &bytes, bytes.count)
        return count < 0 ? nil : String(decoding: bytes.prefix(count), as: UTF8.self)
    }
}
