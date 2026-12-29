import Foundation

/// Scores how well a typed query matches a name. Higher is better; nil means no match.
public enum FuzzyMatcher {
    public static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    /// A name prepared once so it can be scored on every keystroke cheaply.
    public struct Target: Sendable {
        fileprivate let folded: [Character]
        fileprivate let isStart: [Bool]

        public init(_ name: String) {
            let original = Array(name)
            // Fold per character so indices line up with the original's word starts.
            folded = original.map { normalize(String($0)).first ?? " " }
            isStart = original.indices.map { i -> Bool in
                guard original[i].isLetter || original[i].isNumber else { return false }
                guard i > 0 else { return true }
                let prev = original[i - 1]
                return !(prev.isLetter || prev.isNumber) || (prev.isLowercase && original[i].isUppercase)
            }
        }
    }

    /// A query prepared once for scoring against many targets.
    public struct Query: Sendable {
        fileprivate let characters: [Character]
        public init(_ text: String) { characters = normalize(text).filter { !$0.isWhitespace } }
    }

    public static func score(query: String, target: String) -> Double? { score(Query(query), Target(target)) }

    public static func score(_ query: Query, _ target: Target) -> Double? {
        let q = query.characters, t = target.folded, isStart = target.isStart
        guard !q.isEmpty, q.count <= t.count else { return nil }

        // best[j]: best score with the current query character matched at target index j.
        let none = -Double.infinity
        var best = [Double](repeating: none, count: t.count)
        for (i, ch) in q.enumerated() {
            var next = [Double](repeating: none, count: t.count)
            var bestBeforeGap = none // best of best[0...j-2]
            for j in t.indices {
                if j >= 2 { bestBeforeGap = max(bestBeforeGap, best[j - 2]) }
                guard t[j] == ch else { continue }
                let bonus = isStart[j] ? 8.0 : 0
                if i == 0 {
                    // Matches starting mid-word are allowed only as contiguous substrings (below).
                    if isStart[j] { next[j] = 1 + bonus }
                } else {
                    let consecutive = j >= 1 ? best[j - 1] + 6 : none
                    next[j] = 1 + bonus + max(consecutive, bestBeforeGap - 2)
                }
            }
            best = next
        }
        let subsequence = best.max() ?? none

        var contiguous = none
        if let r = firstRange(of: q, in: t, starts: isStart) {
            if r == 0 && q.count == t.count { contiguous = 100 }
            else if r == 0 { contiguous = 60 }
            else if isStart[r] { contiguous = 45 }
            else { contiguous = 15 }
        }

        let result = max(subsequence, 0) + max(contiguous, 0)
        guard subsequence > none || contiguous > none else { return nil }
        return result - Double(t.count) * 0.1
    }

    /// First occurrence of `q` in `t` (ignoring spaces in `t`), preferring one on a word start.
    private static func firstRange(of q: [Character], in t: [Character], starts: [Bool]) -> Int? {
        var fallback: Int?
        for s in t.indices where t[s] == q[0] {
            var i = 0, j = s
            while i < q.count, j < t.count {
                if t[j] == q[i] { i += 1 } else if !t[j].isWhitespace { break }
                j += 1
            }
            guard i == q.count else { continue }
            if starts[s] { return s }
            fallback = fallback ?? s
        }
        return fallback
    }
}
