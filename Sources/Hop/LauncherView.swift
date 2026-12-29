import SwiftUI

struct LauncherView: View {
    @ObservedObject var model: SearchModel
    @ObservedObject var settings: Settings
    /// Previews show the query as plain text so they never take keyboard focus.
    var isPreview = false
    var openSettings: () -> Void = {}

    private var theme: Theme { settings.theme }
    private var glow: Color {
        settings.glowFollowsApp ? model.selected.flatMap(model.glow) ?? theme.accent : theme.accent
    }

    var body: some View {
        VStack(spacing: 0) {
            searchField
            if !theme.isMinimal { separator }
            results
            if !theme.isMinimal {
                separator
                footer
            }
        }
        .foregroundStyle(theme.text)
        .tint(theme.accent)
        .frame(width: LauncherPanel.size.width, height: LauncherPanel.size.height)
        .background(ThemeBackground(theme: theme, glow: glow).animation(.easeOut(duration: 0.25), value: glow))
    }

    private var searchField: some View {
        HStack(spacing: 14) {
            Image(systemName: model.folder == nil ? "magnifyingglass" : "folder.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.accent)
            if let folder = model.folder {
                Text((folder.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 15, weight: .semibold, design: theme.design))
                    .lineLimit(1)
                    .truncationMode(.head)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(theme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: min(theme.radius, 8)))
                    .frame(maxWidth: 330, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Browsing \(folder.path)")
            }
            if isPreview {
                Text(model.query)
                Spacer()
            } else {
                TextField("", text: $model.query,
                          prompt: Text(model.folder == nil ? "Search apps, files or the web" : "Filter").foregroundStyle(theme.secondary))
                    .textFieldStyle(.plain)
                    .accessibilityLabel(model.folder == nil ? "Search" : "Filter this folder")
            }
            // Beside the path because these act on the folder being browsed, not the selected row.
            if model.folder != nil { folderHints }
        }
        .font(.system(size: 24, weight: .medium, design: theme.design))
        .padding(.horizontal, 24)
        .frame(height: 72)
    }

    @ViewBuilder private var folderHints: some View {
        if let terminal = settings.terminal { hint(terminal.name, "⌘T") }
        if let app = settings.folderApp { hint(app.name, "⌘E") }
    }

    private var separator: some View {
        Rectangle().fill(theme.border).frame(height: 1)
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.sections) { section in
                        Text(section.title)
                            .font(.system(size: 12, weight: .semibold, design: theme.design))
                            .foregroundStyle(theme.secondary)
                            .padding(.horizontal, 14)
                            .padding(.top, 12)
                            .padding(.bottom, 4)
                        ForEach(section.items) { item in
                            Row(item: item, model: model, theme: theme, isSelected: item.id == model.selected?.id)
                                .id(item.id)
                                .onTapGesture { model.run(item) }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .scrollIndicators(isPreview ? .never : .automatic)
            .onChange(of: model.selection) { scroll(proxy) }
            .onChange(of: model.query) { scroll(proxy) }
            .onChange(of: model.openCount) { scroll(proxy) }
            .onChange(of: model.folder) { scroll(proxy) }
            .overlay {
                if model.sections.isEmpty, let message = model.emptyMessage {
                    Text(message)
                        .font(.system(size: 14, design: theme.design))
                        .foregroundStyle(theme.secondary)
                        .multilineTextAlignment(.center)
                        .padding(40)
                }
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        guard let id = model.selected?.id else { return }
        // Anchoring the first row low keeps its section title in view.
        proxy.scrollTo(id, anchor: model.selection == 0 ? .bottom : nil)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Button(action: openSettings) { hint("Settings", "⌘,") }.buttonStyle(.plain)
            if let folder = model.folder {
                hint(settings.pins.contains(folder.path) ? "Unpin" : "Pin", "⌘P")
                hint("Float", "⌘O")
            }
            Spacer()
            if let item = model.selected {
                if model.folder != nil {
                    hint("Up", "⇧⇥")
                } else if item.workingFolder != nil {
                    folderHints
                    hint("Browse", "⇥")
                }
                if item.appURL != nil { hint("Copy Path", "⇧⌘C") }
                if item.diskURL != nil { hint("Show in Finder", "⌘↩") }
                hint(item.actionLabel, "↩")
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 44)
    }

    private func hint(_ label: String, _ keys: String) -> some View {
        HStack(spacing: 7) {
            Text(label).foregroundStyle(theme.secondary)
            Text(keys)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(theme.text.opacity(0.12), in: RoundedRectangle(cornerRadius: min(theme.radius, 5)))
        }
        .font(.system(size: 12, weight: .medium, design: theme.design))
    }
}

private struct Row: View {
    let item: Item
    let model: SearchModel
    let theme: Theme
    let isSelected: Bool
    @State private var hovering = false

    /// The kind, where the icon and name don't already make it obvious.
    private var detail: String { item.appURL == nil && (item.diskURL != nil || item.id.hasPrefix("command:")) ? item.kind : "" }
    private var isAnswer: Bool { item.id == "calc" }
    private var foreground: Color { isSelected ? theme.selectionText : theme.text }
    private var faint: Color { isSelected ? theme.selectionText.opacity(0.72) : theme.secondary }

    var body: some View {
        HStack(spacing: 14) {
            if isAnswer { answer } else { standard }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, isAnswer ? 20 : 12)
        .frame(height: isAnswer ? 96 : 48)
        .background {
            let shape = RoundedRectangle(cornerRadius: max(2, theme.radius - 7), style: .continuous)
            if isSelected {
                shape.fill(LinearGradient(colors: theme.selection, startPoint: .leading, endPoint: .trailing))
                if theme.isGlass {
                    // A lit top edge, so the selection reads as a raised piece of the same glass.
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.05)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
            } else if hovering {
                shape.fill(theme.text.opacity(0.035))
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.subtitle).font(.system(size: 14, design: theme.design)).foregroundStyle(faint)
            Text(item.title)
                .font(.system(size: 40, weight: .bold, design: theme.design))
                .minimumScaleFactor(0.4)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var standard: some View {
        icon.frame(width: 32, height: 32)
        Text(item.title).font(.system(size: 15, weight: .medium, design: theme.design)).lineLimit(1)
            .truncationMode(.middle).layoutPriority(1)
        if model.isRunning(item) {
            Circle().fill(isSelected ? theme.selectionText : theme.accent).frame(width: 6, height: 6).help("Running")
                .accessibilityLabel("Running")
        }
        Spacer(minLength: 12)
        Text(detail).font(.system(size: 12, design: theme.design)).foregroundStyle(faint)
            .lineLimit(1).truncationMode(.head)
        if let keys = item.keys {
            Text(keys).font(.system(size: 11, weight: .semibold)).foregroundStyle(faint)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(foreground.opacity(0.12), in: RoundedRectangle(cornerRadius: min(theme.radius, 5)))
        }
    }

    @ViewBuilder private var icon: some View {
        switch item.icon {
        case .file(let path): Image(nsImage: model.icon(path)).resizable()
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(foreground.opacity(0.14), in: RoundedRectangle(cornerRadius: min(theme.radius, 7)))
        }
    }
}
