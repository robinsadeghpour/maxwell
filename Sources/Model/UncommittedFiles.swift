import Foundation

/// Whose uncommitted files are these? Many sessions share one checkout, and a file that was lying there
/// before a session began is not work that session would lose. Only the shared checkout is read this way:
/// a worktree belongs to the work in it, so there every uncommitted file counts.
struct UncommittedFiles: Equatable {
    /// Changed since the session began, or with no telling when (a deleted file): may be its own.
    var own = 0
    /// Last touched before the session began.
    var older = 0

    /// `status`: `git status --porcelain -z`. `began`: the session's start, nil when every file counts.
    /// `changedAt`: when a path (from the repo's root) last changed, nil when it is gone.
    static func count(_ status: String, began: Date?, changedAt: (String) -> Date?) -> UncommittedFiles {
        var out = UncommittedFiles()
        var fields = status.split(separator: "\0", omittingEmptySubsequences: true).makeIterator()
        while let field = fields.next() {
            guard field.count > 3 else { continue }
            let code = field.prefix(2)
            // A rename or copy is followed by the path it came from.
            if code.contains("R") || code.contains("C") { _ = fields.next() }
            if let began, let at = changedAt(String(field.dropFirst(3))), at < began { out.older += 1 } else { out.own += 1 }
        }
        return out
    }

    /// When a file's content, name or rights last changed. Its modification date alone can be set back
    /// (a copy or an unpacked archive keeps the old one); the change date can't.
    static func changedAt(_ path: String) -> Date? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        let seconds = max(st.st_mtimespec.tv_sec, st.st_ctimespec.tv_sec)
        return Date(timeIntervalSince1970: Double(seconds))
    }
}
