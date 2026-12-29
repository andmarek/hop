import LauncherCore
import SwiftUI

/// Searchable list for picking one installed app.
struct AppPicker: View {
    let choose: (ExternalApp) -> Void
    @State private var query = ""
    @State private var highlighted = 0
    @State private var apps: [AppEntry] = []
    @FocusState private var searchFocused: Bool

    var body: some View {
        let matches = Self.matches(query, in: apps)
        VStack(spacing: 0) {
            TextField("Search apps", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
                .padding(12)
                .onSubmit { pick(matches) }
                .onKeyPress(.downArrow) { move(1, matches.count) }
                .onKeyPress(.upArrow) { move(-1, matches.count) }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(Array(matches.enumerated()), id: \.element.url) { index, app in
                            Button { highlighted = index; pick(matches) } label: { row(app, index == highlighted) }
                                .buttonStyle(.plain)
                                .id(index)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: highlighted) { proxy.scrollTo(highlighted) }
            }
            .overlay { if matches.isEmpty, !apps.isEmpty { Text("No apps match “\(query)”.").foregroundStyle(.secondary) } }
        }
        .frame(width: 300, height: 320)
        .onChange(of: query) { highlighted = 0 }
        .onAppear {
            apps = Self.folderAppsFirst(AppIndex.scan())
            searchFocused = true
        }
    }

    private func row(_ app: AppEntry, _ isHighlighted: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 22, height: 22)
            Text(app.name).lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .foregroundStyle(isHighlighted ? Color.white : .primary)
        .background(isHighlighted ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    private func move(_ delta: Int, _ count: Int) -> KeyPress.Result {
        if count > 0 { highlighted = (highlighted + delta + count) % count }
        return .handled
    }

    private func pick(_ matches: [AppEntry]) {
        guard matches.indices.contains(highlighted),
              let app = ExternalApp(bundleID: Bundle(url: matches[highlighted].url)?.bundleIdentifier ?? "") else { return NSSound.beep() }
        choose(app)
    }

    /// Apps that say they open folders come first, since that is what the choice is for.
    private static func folderAppsFirst(_ apps: [AppEntry]) -> [AppEntry] {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let able = Set(NSWorkspace.shared.urlsForApplications(toOpen: home).map { $0.resolvingSymlinksInPath().path })
        let isAble = { (app: AppEntry) in able.contains(app.url.resolvingSymlinksInPath().path) }
        return apps.filter(isAble) + apps.filter { !isAble($0) }
    }

    private static func matches(_ query: String, in apps: [AppEntry]) -> [AppEntry] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return apps }
        let prepared = FuzzyMatcher.Query(query)
        return apps.compactMap { app in app.score(prepared).map { (app, $0) } }
        .sorted { $0.1 > $1.1 }.map(\.0)
    }
}
