import AppKit
import LauncherCore
import SwiftUI
import UniformTypeIdentifiers

struct Item: Identifiable {
    enum Icon { case file(String), symbol(String) }
    enum Action { case open(URL), openFile(URL), enter(URL), copy(String), browse(URL), command(SystemCommand) }

    let id: String
    let title: String
    var subtitle = ""
    let kind: String
    let icon: Icon
    let action: Action
    /// Keys that open the item from anywhere in the launcher.
    var keys: String?
    /// Pins and the Trash stand for the folder itself, so browsing them goes inside rather than to the parent.
    var isPlace = false

    var actionLabel: String {
        switch action {
        case .open, .openFile: return "Open"
        case .enter: return "Look Inside"
        case .copy: return "Copy Answer"
        case .browse: return "Open in Browser"
        case .command: return "Run"
        }
    }

    var appURL: URL? { if case .open(let url) = action { return url } else { return nil } }

    /// Where the item is on disk, for apps, files and folders.
    var diskURL: URL? {
        switch action {
        case .open(let url), .openFile(let url), .enter(let url): return url
        case .copy, .browse, .command: return nil
        }
    }

    /// The folder to open in a terminal or chosen app: the item itself, or the one containing it.
    var workingFolder: URL? {
        switch action {
        case .enter(let url): return url
        case .openFile(let url): return url.deletingLastPathComponent()
        default: return nil
        }
    }
}

struct ResultSection: Identifiable {
    let title: String
    let items: [Item]
    var id: String { title }
}

@MainActor
final class SearchModel: ObservableObject {
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            refresh(resetSelection: true)
            // Deferred because the text field ignores changes made while it is reporting its own.
            if query.contains("/") { DispatchQueue.main.async { self.followTypedPath() } }
        }
    }
    /// The folder being browsed, or nil while searching.
    @Published private(set) var folder: URL?
    /// Shown in place of results when there are none.
    @Published private(set) var emptyMessage: String?
    @Published private(set) var sections: [ResultSection] = [] { didSet { items = sections.flatMap(\.items) } }
    private(set) var items: [Item] = []
    @Published private(set) var selection = 0
    @Published private(set) var running: Set<String> = []
    /// Changes each time the panel opens, so the view can scroll back to the top.
    @Published private(set) var openCount = 0

    var onDismiss: () -> Void = {}
    /// Opens a folder in a terminal or chosen app. Replaceable for tests.
    var openFolder: @MainActor (ExternalApp, URL) -> Void = { app, folder in
        app.open(folder: folder) { error in
            if let error { SearchModel.report("Couldn’t open \(folder.lastPathComponent) in \(app.name)", error.localizedDescription) }
        }
    }
    var selected: Item? { items.indices.contains(selection) ? items[selection] : nil }

    private var apps: [AppEntry] = []
    private var files = FileIndex()
    private var watcher: FileWatcher?
    private var folderContents = FileIndex()
    private var searchBeforeBrowsing: (query: String, selectedID: String?) = ("", nil)
    private var icons: [String: NSImage] = [:]
    private var glows: [String: Color?] = [:]
    private var usage: Usage
    private let remembersUsage: Bool

    init(remembersUsage: Bool = true) {
        self.remembersUsage = remembersUsage
        usage = !remembersUsage ? Usage() : UserDefaults.standard.data(forKey: "usage")
            .flatMap { try? JSONDecoder().decode(Usage.self, from: $0) } ?? Usage()
    }

    func prepareToOpen() {
        folder = nil
        query = ""
        running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.resolvingSymlinksInPath().path })
        refresh(resetSelection: true)
        openCount += 1
        rescan()
    }

    /// Picks up newly installed or removed apps.
    func rescan() {
        Task {
            setApps(await Task.detached(priority: .userInitiated) { AppIndex.scan() }.value)
            await preloadIcons()
        }
        if let watcher, watcher.takeChanges() {
            Task {
                setFiles(await Task.detached(priority: .userInitiated) { FileIndex.scan(NSHomeDirectory()) }.value)
            }
        }
    }

    /// Starts covering the files in the home folder.
    func indexFiles() {
        watcher = FileWatcher(root: NSHomeDirectory())
        rescan()
    }

    func setFiles(_ index: FileIndex) {
        files = index
        if folder == nil { refresh(resetSelection: false) }
    }

    func setApps(_ found: [AppEntry]) {
        guard found.map(\.url) != apps.map(\.url) else { return }
        apps = found
        refresh(resetSelection: false)
    }

    /// Draws each app's icon once, at the size rows use, so none has to load while results are on screen.
    private func preloadIcons() async {
        for item in apps.map(appItem) where icons[item.appURL!.path] == nil {
            let path = item.appURL!.path
            icons[path] = icon(path).rasterized(points: 32)
            _ = glow(item)
            try? await Task.sleep(for: .milliseconds(1)) // Let typing and drawing go first.
        }
    }

    func icon(_ path: String) -> NSImage {
        if let cached = icons[path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        icons[path] = image
        return image
    }

    /// Color of the item's app icon, or nil if it has none worth showing.
    func glow(_ item: Item) -> Color? {
        guard case .file(let path) = item.icon else { return nil }
        if let cached = glows[path] { return cached }
        let color = icon(path).vividColor
        glows[path] = .some(color)
        return color
    }

    func isRunning(_ item: Item) -> Bool {
        item.appURL.map { running.contains($0.resolvingSymlinksInPath().path) } ?? false
    }

    // MARK: Actions

    func move(_ delta: Int) {
        let count = items.count
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }

    func run(_ item: Item) {
        usage.record(item.id, query: folder == nil ? query : "")
        if remembersUsage, let data = try? JSONEncoder().encode(usage) { UserDefaults.standard.set(data, forKey: "usage") }
        if case .enter(let url) = item.action { return browse(url) }
        onDismiss()
        switch item.action {
        case .enter: break
        case .openFile(let url):
            NSWorkspace.shared.open(url, configuration: .init()) { _, error in
                guard let error else { return }
                DispatchQueue.main.async { Self.report("Couldn’t open \(item.title)", error.localizedDescription) }
            }
        case .open(let url):
            NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
                guard let error else { return }
                DispatchQueue.main.async { Self.report("Couldn’t open \(item.title)", error.localizedDescription) }
            }
        case .browse(let url):
            if !NSWorkspace.shared.open(url) { Self.report("Couldn’t open the browser", url.absoluteString) }
        case .copy(let text): copy(text)
        case .command(let command):
            if !command.run() { Self.report("Couldn’t run \(command.rawValue)", "macOS refused the request.") }
        }
    }

    // MARK: Browsing

    func browse(_ url: URL, filter: String = "", selecting path: String? = nil) {
        if folder == nil { searchBeforeBrowsing = (query, selected?.id) }
        folder = url
        folderContents = FileIndex()
        emptyMessage = "This folder is empty."
        do { folderContents = try FileIndex.list(url.path) }
        catch {
            emptyMessage = url.path == Self.trash.path
                ? "macOS keeps the Trash private.\nPress ⌘↩ to open it in Finder, or allow Hop in System Settings › Privacy & Security › Full Disk Access."
                : "Hop can’t read this folder: \(error.localizedDescription)"
        }
        query = filter
        refresh(resetSelection: true)
        if let path { select("file:" + path) }
    }

    /// Tab: from search, shows the folder the selection is in; while browsing, steps into the selected folder.
    func browseSelected() {
        guard let item = selected, let url = item.diskURL else { return }
        if folder == nil, !item.isPlace {
            browse(url.deletingLastPathComponent(), selecting: url.path)
        } else if case .enter = item.action {
            run(item)
        }
    }

    func browseUp() {
        guard let folder, folder.path != "/" else { return }
        browse(folder.deletingLastPathComponent(), selecting: folder.path)
    }

    /// Steps back once: clears the text, then leaves browsing. Returns false when there is nothing left to undo.
    func escape() -> Bool {
        if !query.isEmpty { query = ""; return true }
        guard folder != nil else { return false }
        folder = nil
        query = searchBeforeBrowsing.query
        refresh(resetSelection: true)
        if let id = searchBeforeBrowsing.selectedID { select(id) }
        return true
    }

    /// Moves to the folder named by the text up to its last slash, so paths can be typed or pasted.
    private func followTypedPath() {
        guard let cut = query.lastIndex(of: "/"), folder != nil || query.hasPrefix("/") || query.hasPrefix("~/") else { return }
        let typed = String(query[...cut]), rest = String(query[query.index(after: cut)...])
        let target: URL
        if typed.hasPrefix("/") || typed.hasPrefix("~/") {
            target = URL(fileURLWithPath: (typed as NSString).expandingTildeInPath).standardizedFileURL
        } else {
            target = folder!.appendingPathComponent(typed).standardizedFileURL
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory), isDirectory.boolValue else { return }
        if folder == nil { query = "" } // Escape then returns to an empty search, not a half-typed path.
        browse(target, filter: rest)
    }

    /// Rereads the folder on screen after something in it changed.
    func reloadFolder() {
        guard let folder else { return }
        do { folderContents = try FileIndex.list(folder.path) }
        catch {
            folderContents = FileIndex()
            emptyMessage = "This folder is no longer available."
        }
        refresh(resetSelection: false)
    }

    // MARK: Pins

    func togglePin() {
        guard let path = workingFolder?.path else { return NSSound.beep() }
        if let index = Settings.shared.pins.firstIndex(of: path) { Settings.shared.pins.remove(at: index) }
        else { Settings.shared.pins.append(path) }
        refresh(resetSelection: false)
    }

    /// Command-1 to Command-9.
    func openPin(_ number: Int) {
        guard Settings.shared.pins.indices.contains(number - 1) else { return NSSound.beep() }
        browse(URL(fileURLWithPath: Settings.shared.pins[number - 1]))
    }

    private func pinItems() -> [Item] {
        Settings.shared.pins.enumerated().map { index, path in
            Item(id: "pin:" + path, title: (path as NSString).lastPathComponent, kind: (path as NSString).abbreviatingWithTildeInPath,
                 icon: .file(path), action: .enter(URL(fileURLWithPath: path)), keys: index < 9 ? "⌘\(index + 1)" : nil, isPlace: true)
        }
    }

    func select(_ id: String) { selection = items.firstIndex { $0.id == id } ?? 0 }

    /// While browsing, the folder on screen; otherwise the one the selected result belongs to.
    var workingFolder: URL? { folder ?? selected?.workingFolder }

    func openWorkingFolder(in app: ExternalApp?) {
        guard let app, let target = workingFolder else { return }
        onDismiss()
        openFolder(app, target)
    }

    func revealSelected() {
        guard let url = selected?.diskURL ?? folder else { return }
        onDismiss()
        // Finder can't select a hidden folder or an empty selection, so open those directly.
        if selected == nil || url == Self.trash { NSWorkspace.shared.open(url) }
        else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func copySelectedPath() {
        guard let url = selected?.diskURL else { return }
        onDismiss()
        copy(url.path)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func report(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: Results

    private func refresh(resetSelection: Bool) {
        let previous = selected?.id
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if folder != nil {
            sections = folderSections(q)
        } else if query.hasPrefix(" ") {
            sections = [ResultSection(title: "Files", items: fileItems(q, limit: 100))].filter { !$0.items.isEmpty }
            emptyMessage = q.isEmpty ? "Type a file or folder name." : "No files match “\(q)”."
        } else {
            sections = buildSections(q)
        }
        selection = resetSelection ? 0 : items.firstIndex { $0.id == previous } ?? 0
    }

    private func appItem(_ app: AppEntry) -> Item {
        Item(id: "app:" + app.url.path, title: app.name, kind: "Application",
             icon: .file(app.url.path), action: .open(app.url))
    }

    private static let trash = URL(fileURLWithPath: NSHomeDirectory() + "/.Trash", isDirectory: true)

    /// Fixed results: the Mac commands, and the Trash, which file search skips because it is a hidden folder.
    private static let places: [(item: Item, target: FuzzyMatcher.Target)] = {
        let trashItem = Item(id: "trash", title: "Trash", kind: "Folder", icon: .symbol("trash.fill"), action: .enter(trash), isPlace: true)
        return ([trashItem] + SystemCommand.allCases.map(commandItem)).map { ($0, FuzzyMatcher.Target($0.title)) }
    }()

    private static func commandItem(_ c: SystemCommand) -> Item {
        Item(id: "command:" + c.rawValue, title: c.rawValue, kind: "Command", icon: .symbol(c.symbol), action: .command(c))
    }

    private func fileItem(_ file: FileEntry, browsing: Bool) -> Item {
        let url = URL(fileURLWithPath: file.path)
        let kind = file.isDirectory ? "Folder"
            : UTType(filenameExtension: url.pathExtension)?.localizedDescription ?? "Document"
        return Item(id: "file:" + file.path, title: file.name,
                    kind: browsing ? kind : (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath,
                    icon: .file(file.path), action: file.isDirectory ? .enter(url) : .openFile(url))
    }

    private func fileItems(_ q: String, limit: Int) -> [Item] {
        let pick = usage.pick(for: q)
        return files.search(q, limit: 200)
            .map { ($0.entry, $0.score + usage.boost("file:" + $0.entry.path, pick: pick)) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.path < $1.0.path }
            .prefix(limit).map { fileItem($0.0, browsing: false) }
    }

    private func folderSections(_ q: String) -> [ResultSection] {
        let shown = q.isEmpty ? Array(folderContents.entries.prefix(1000))
            : folderContents.search(q, limit: 200).map(\.entry)
        guard !shown.isEmpty else {
            if !q.isEmpty { emptyMessage = "Nothing here matches “\(q)”." }
            return []
        }
        return [ResultSection(title: q.isEmpty ? "Contents" : "Matches", items: shown.map { fileItem($0, browsing: true) })]
    }

    private func buildSections(_ q: String) -> [ResultSection] {
        guard !q.isEmpty else {
            let all = apps.map(appItem)
            let suggested = all.map { ($0, usage.weight($0.id)) }.filter { $0.1 > 0.1 }
                .sorted { $0.1 > $1.1 }.prefix(5).map(\.0)
            let ids = Set(suggested.map(\.id))
            return [
                ResultSection(title: "Pinned", items: pinItems()),
                ResultSection(title: "Suggestions", items: Array(suggested)),
                ResultSection(title: "Applications", items: all.filter { !ids.contains($0.id) }),
                ResultSection(title: "Trash and Commands", items: Self.places.map(\.item)),
            ].filter { !$0.items.isEmpty }
        }

        var out: [ResultSection] = []
        if let value = Calculator.evaluate(q) {
            out.append(ResultSection(title: "Calculator", items: [
                Item(id: "calc", title: Calculator.format(value, grouped: true), subtitle: q, kind: "Answer",
                     icon: .symbol("equal"), action: .copy(Calculator.format(value, grouped: false))),
            ]))
        }

        let prepared = FuzzyMatcher.Query(q), pick = usage.pick(for: q)
        var matches: [(Item, Double)] = apps.compactMap { app in app.score(prepared).map { (appItem(app), $0) } }
        matches += Self.places.compactMap { place in
            FuzzyMatcher.score(prepared, place.target).map { (place.item, $0) }
        }
        let ranked = matches.map { ($0.0, $0.1 + usage.boost($0.0.id, pick: pick)) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.title < $1.0.title }
            .map(\.0)
        let found = fileItems(q, limit: 20)
        // Keep files within reach when a short query matches many apps.
        let top = Array(ranked.prefix(found.isEmpty ? 30 : 8))
        if !top.isEmpty { out.append(ResultSection(title: "Results", items: top)) }
        if !found.isEmpty { out.append(ResultSection(title: "Files", items: found)) }

        var web: [Item] = []
        if let url = Self.webAddress(q) {
            web.append(Item(id: "url", title: "Open \(q)", kind: "Website", icon: .symbol("globe"), action: .browse(url)))
        }
        var search = URLComponents(string: "https://www.google.com/search")!
        search.queryItems = [URLQueryItem(name: "q", value: q)]
        // URLComponents leaves "+" alone, which servers read as a space.
        search.percentEncodedQuery = search.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        web.append(Item(id: "google", title: "Search Google for “\(q)”", kind: "Web Search",
                        icon: .symbol("magnifyingglass"), action: .browse(search.url!)))
        out.append(ResultSection(title: "Web", items: web))
        return out
    }

    static func webAddress(_ q: String) -> URL? {
        let address = #"^(https?://\S+|localhost(:\d+)?(/\S*)?|([a-z0-9-]+\.)+[a-z]{2,}(:\d+)?([/?#]\S*)?)$"#
        guard q.range(of: address, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        if q.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil { return URL(string: q) }
        return URL(string: (q.lowercased().hasPrefix("localhost") ? "http://" : "https://") + q)
    }
}
