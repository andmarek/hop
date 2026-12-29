import AppKit
import LauncherCore

struct AppEntry {
    let url: URL
    let name: String
    /// The display name, plus the name on disk when that differs.
    private let targets: [FuzzyMatcher.Target]

    init(url: URL, name: String, fileName: String) {
        self.url = url
        self.name = name
        targets = Set([name, fileName]).map(FuzzyMatcher.Target.init)
    }

    func score(_ query: FuzzyMatcher.Query) -> Double? {
        targets.compactMap { FuzzyMatcher.score(query, $0) }.max()
    }
}

enum AppIndex {
    private static let roots = [
        "/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
        NSHomeDirectory() + "/Applications",
    ]

    static func scan() -> [AppEntry] {
        var found = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        for root in roots { collect(URL(fileURLWithPath: root), depth: 3, into: &found) }

        var seen = Set<String>()
        return found.compactMap { url in
            guard seen.insert(url.resolvingSymlinksInPath().path).inserted,
                  url.lastPathComponent != "Hop.app" else { return nil }
            let fileName = url.deletingPathExtension().lastPathComponent
            var name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            return AppEntry(url: url, name: name, fileName: fileName)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func collect(_ dir: URL, depth: Int, into found: inout [URL]) {
        // Not .skipsHiddenFiles: macOS flags /Applications/Safari.app, a link into the system volume, as hidden.
        let items = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for item in items where !item.lastPathComponent.hasPrefix(".") {
            if item.pathExtension == "app" {
                found.append(item)
            } else if depth > 1, (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                collect(item, depth: depth - 1, into: &found)
            }
        }
    }
}
