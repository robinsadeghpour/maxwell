import Foundation

/// One session at work in a repository. `paths` are the files and folders it said it is changing
/// or was seen changing, relative to the repository root.
struct Member: Codable {
    let id: String
    let tool: String
    let summary: String
    let phase: String
    let updated: Double
    let paths: [String]
}

/// How claimed paths are compared: whole path components, a folder covering everything under it.
/// Case is ignored because the usual Mac disk ignores it; on a case-sensitive disk the cost is
/// a warning too many, never one too few.
enum ClaimPath {
    static func parts(_ path: String) -> [String] {
        path.split(separator: "/").map(String.init).filter { $0 != "." }
    }

    static func folded(_ path: String) -> String {
        parts(path).joined(separator: "/").precomposedStringWithCanonicalMapping.lowercased()
    }

    static func overlap(_ a: String, _ b: String) -> Bool {
        let (a, b) = (parts(folded(a)), parts(folded(b)))
        return zip(a, b).allSatisfy { $0 == $1 }
    }

    /// "Board.swift" or "coordination/Board.swift" for ".../plugins/coordination/Board.swift".
    static func ends(_ path: String, with partial: String) -> Bool {
        let (path, partial) = (parts(folded(path)), parts(folded(partial)))
        return !partial.isEmpty && path.suffix(partial.count) == partial[...]
    }

    /// What may be stored: relative to the root, going nowhere else, safe to print.
    static func isValid(_ path: String) -> Bool {
        !path.isEmpty && path.utf8.count <= 1024 && !path.hasPrefix("/") && !hasUnprintable(path)
            && !path.split(separator: "/").contains("..")
    }

    static func hasUnprintable(_ text: String) -> Bool { text.unicodeScalars.contains(where: isUnprintable) }

    /// Control characters, line breaks, and the invisible ones that can reorder or hide text.
    static func isUnprintable(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator, .surrogate: return true
        case .format: return scalar.value != 0x200D // joins emoji
        default: return false
        }
    }
}

/// A path two or more sessions are changing.
struct Conflict: Codable {
    let path: String
    let members: [String]

    /// Each contested path once, at its most specific: a claim on `src` and one on `src/a.swift`
    /// meet at `src/a.swift`.
    static func among(_ members: [Member]) -> [Conflict] {
        var holders: [String: Set<String>] = [:]
        var written: [String: String] = [:]
        for member in members {
            for path in member.paths {
                let key = ClaimPath.folded(path)
                holders[key, default: []].insert(member.id)
                written[key] = written[key] ?? path
            }
        }
        return holders.keys.sorted().compactMap { key in
            var covering = holders[""] ?? []
            var ancestor = ""
            for part in ClaimPath.parts(key) {
                ancestor += ancestor.isEmpty ? part : "/" + part
                covering.formUnion(holders[ancestor] ?? [])
            }
            return covering.count > 1 ? Conflict(path: written[key] ?? key, members: covering.sorted()) : nil
        }
    }
}
