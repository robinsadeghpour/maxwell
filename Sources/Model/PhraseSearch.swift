import Foundation

/// Whether a text holds one of a fixed set of phrases. Compares bytes: every reply in the history is read
/// at launch, and Foundation's own search, run once per phrase, took most of that time.
struct PhraseSearch {
    /// The phrases by their first byte, so most positions are passed with one look-up.
    private var byFirst = [[[UInt8]]](repeating: [], count: 256)

    init(_ phrases: [String]) {
        for p in phrases {
            // An accent may be written as one character or as a letter and a mark.
            for form in Set([p.precomposedStringWithCanonicalMapping, p.decomposedStringWithCanonicalMapping].map { Array($0.utf8) }) {
                if let first = form.first { byFirst[Int(first)].append(form) }
            }
        }
    }

    func found(in text: String) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            for i in bytes.indices {
                for phrase in byFirst[Int(bytes[i])] where i + phrase.count <= bytes.count {
                    if phrase.indices.allSatisfy({ bytes[i + $0] == phrase[$0] }) { return true }
                }
            }
            return false
        }
    }
}
