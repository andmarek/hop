import Foundation

public struct FileEntry: Sendable {
    public let path: String
    /// False for bundles such as .app, which open like files.
    public let isDirectory: Bool
    public var name: String { (path as NSString).lastPathComponent }

    /// Path below the index's root as bytes: as written, and folded for matching.
    fileprivate let raw: [UInt8]
    fileprivate let folded: [UInt8]
    fileprivate let nameStart: Int
    fileprivate let depth: Int

    init(root: String, relative: String, isDirectory: Bool) {
        path = root == "/" ? "/" + relative : root + "/" + relative
        self.isDirectory = isDirectory
        raw = Array(relative.utf8)
        folded = Array(FuzzyMatcher.normalize(relative).utf8)
        nameStart = (folded.lastIndex(of: slash) ?? -1) + 1
        depth = folded.reduce(0) { $0 + ($1 == slash ? 1 : 0) }
    }
}

private let slash = UInt8(ascii: "/")
private let dot = UInt8(ascii: ".")

/// An in-memory list of files that can be searched on every keystroke.
public struct FileIndex: Sendable {
    public private(set) var entries: [FileEntry] = []

    public init(entries: [FileEntry] = []) { self.entries = entries }

    private static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
    /// Relative to the root: system data, and Go's cache of downloaded packages.
    private static let skippedPaths: Set<String> = ["Library", "go/pkg"]
    private static let skippedNames: Set<String> = ["node_modules", "__pycache__"]

    /// Whether search ignores this path (relative to the scanned root).
    public static func isSkipped(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/")
        let relative = parts.joined(separator: "/")
        return skippedPaths.contains { relative == $0 || relative.hasPrefix($0 + "/") }
            || parts.contains { $0.hasPrefix(".") || skippedNames.contains(String($0)) }
    }

    /// Everything under `root` except hidden items, bundle contents, apps, dependencies and system data.
    public static func scan(_ root: String, limit: Int = 300_000) -> FileIndex {
        var found: [FileEntry] = []
        let walker = FileManager.default.enumerator(
            at: URL(fileURLWithPath: root), includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .producesRelativePathURLs], errorHandler: { _, _ in true })
        while found.count < limit, let url = walker?.nextObject() as? URL {
            let relative = url.relativePath
            if skippedNames.contains(url.lastPathComponent) || skippedPaths.contains(relative) {
                walker?.skipDescendants()
                continue
            }
            let values = try? url.resourceValues(forKeys: keys)
            let isPackage = values?.isPackage == true
            if isPackage { walker?.skipDescendants() }
            if url.pathExtension == "app" { continue } // The app search covers these.
            found.append(FileEntry(root: root, relative: relative,
                                   isDirectory: values?.isDirectory == true && !isPackage))
        }
        return FileIndex(entries: found)
    }

    /// One folder's contents, hidden items included: folders first, dotfiles last within each group.
    public static func list(_ folder: String) throws -> FileIndex {
        let urls = try FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: folder), includingPropertiesForKeys: Array(keys))
        let entries = urls.filter { $0.lastPathComponent != ".DS_Store" }.map { url -> FileEntry in
            let values = try? url.resourceValues(forKeys: keys)
            var isDirectory: ObjCBool = ObjCBool(values?.isDirectory == true)
            if values?.isSymbolicLink == true { _ = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) }
            return FileEntry(root: folder, relative: url.lastPathComponent,
                             isDirectory: isDirectory.boolValue && values?.isPackage != true && url.pathExtension != "app")
        }
        return FileIndex(entries: entries.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            let (aHidden, bHidden) = (a.name.hasPrefix("."), b.name.hasPrefix("."))
            if aHidden != bHidden { return bHidden }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        })
    }

    /// Best matches first. Words may match any part of the path, but at least one must match the name.
    public func search(_ query: String, limit: Int) -> [(entry: FileEntry, score: Double)] {
        let words = FuzzyMatcher.normalize(query).split { $0.isWhitespace || $0 == "/" }.map { Array($0.utf8) }
        guard !words.isEmpty else { return [] }
        var hits = entries.compactMap { e in Self.score(words, e).map { (entry: e, score: $0) } }

        // Looser matching (skipped letters) only when little contains the text as typed.
        if hits.count < 5, words.count == 1, words[0].count >= 3 {
            let seen = Set(hits.map(\.entry.path))
            hits += entries.compactMap { e in
                guard Self.isSubsequence(words[0], e), !seen.contains(e.path),
                      let s = FuzzyMatcher.score(query: query, target: e.name) else { return nil }
                return (e, s * 0.5 - Double(e.depth))
            }
        }
        return Array(hits.sorted { $0.score != $1.score ? $0.score > $1.score : $0.entry.path < $1.entry.path }.prefix(limit))
    }

    private static func score(_ words: [[UInt8]], _ e: FileEntry) -> Double? {
        var total = 0.0, matchedName = false
        for word in words {
            if let s = nameScore(word, e) {
                total += s
                matchedName = true
            } else if find(word, in: e.folded, from: 0) != nil {
                total += 5
            } else { return nil }
        }
        guard matchedName else { return nil }
        return total - Double(e.folded.count - e.nameStart) * 0.1 - Double(e.depth) * 1.5
    }

    private static func nameScore(_ word: [UInt8], _ e: FileEntry) -> Double? {
        guard let first = find(word, in: e.folded, from: e.nameStart) else { return nil }
        if first == e.nameStart {
            let end = first + word.count
            if end == e.folded.count { return 100 }
            return e.folded[end] == dot ? 97 : 60
        }
        var at: Int? = first
        while let i = at {
            if startsWord(i, e) { return 45 }
            at = find(word, in: e.folded, from: i + 1)
        }
        return 20
    }

    private static func startsWord(_ i: Int, _ e: FileEntry) -> Bool {
        let before = e.folded[i - 1]
        let isLetterOrDigit = (97...122).contains(before) || (48...57).contains(before) || before >= 128
        if !isLetterOrDigit { return true }
        // camelCase; folding keeps byte positions only when the lengths agree.
        return e.raw.count == e.folded.count && (97...122).contains(e.raw[i - 1]) && (65...90).contains(e.raw[i])
    }

    private static func find(_ word: [UInt8], in text: [UInt8], from start: Int) -> Int? {
        guard !word.isEmpty, text.count - start >= word.count else { return nil }
        return word.withUnsafeBufferPointer { w in
            text.withUnsafeBufferPointer { t in
                var i = start
                let last = t.count - w.count
                while i <= last {
                    if t[i] == w[0] {
                        var k = 1
                        while k < w.count, t[i + k] == w[k] { k += 1 }
                        if k == w.count { return i }
                    }
                    i += 1
                }
                return nil
            }
        }
    }

    private static func isSubsequence(_ word: [UInt8], _ e: FileEntry) -> Bool {
        var k = 0
        for i in e.nameStart..<e.folded.count where e.folded[i] == word[k] {
            k += 1
            if k == word.count { return true }
        }
        return false
    }
}
