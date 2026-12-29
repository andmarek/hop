import Foundation

/// Remembers what gets launched so that frequent, recent picks rank higher.
public struct Usage: Codable {
    private struct Entry: Codable { var weight: Double; var updated: Date }
    private static let halfLife: TimeInterval = 14 * 86_400

    private var entries: [String: Entry] = [:]
    /// The item last chosen for each exact query, so repeating a query repeats the result.
    private var picks: [String: String] = [:]

    public init() {}

    public mutating func record(_ id: String, query: String, now: Date = Date()) {
        entries[id] = Entry(weight: weight(id, now: now) + 1, updated: now)
        let q = FuzzyMatcher.normalize(query)
        if !q.isEmpty { picks[q] = id }
    }

    /// Launch count, halving every two weeks.
    public func weight(_ id: String, now: Date = Date()) -> Double {
        guard let e = entries[id] else { return 0 }
        return e.weight * pow(0.5, max(0, now.timeIntervalSince(e.updated)) / Self.halfLife)
    }

    /// Points to add to a match score.
    public func boost(_ id: String, query: String, now: Date = Date()) -> Double {
        boost(id, pick: pick(for: query), now: now)
    }

    /// The item last chosen for this exact query. Look it up once when scoring many items.
    public func pick(for query: String) -> String? { picks[FuzzyMatcher.normalize(query)] }

    public func boost(_ id: String, pick: String?, now: Date = Date()) -> Double {
        (pick == id ? 45 : 0) + min(30, 8 * log2(1 + weight(id, now: now)))
    }
}
