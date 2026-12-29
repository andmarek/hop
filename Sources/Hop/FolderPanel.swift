import AppKit
import Combine
import SwiftUI

/// A slim view of one folder that floats above other windows and keeps itself up to date.
final class FolderPanel: HopPanel, NSWindowDelegate {
    private var folderChanges: AnyCancellable?
    private var watcher: FolderWatcher?
    private var isMorphing = false
    /// Turns the panel back into the launcher.
    var onSwitchView: () -> Void = {}

    init(openSettings: @escaping () -> Void) {
        let model = SearchModel(remembersUsage: false)
        let actions = FolderView.Actions()
        super.init(model: model, size: NSSize(width: 300, height: 460), extraStyle: .resizable,
                   view: FolderView(model: model, settings: .shared, actions: actions), openSettings: openSettings)
        level = .floating
        contentMinSize = NSSize(width: 230, height: 180)
        // Clicking files leaves the keyboard with the editor; clicking the filter field takes it.
        becomesKeyOnlyIfNeeded = true
        delegate = self
        actions.expand = { [weak self] in self?.switchView() }
        actions.close = { [weak self] in self?.dismiss() }
        folderChanges = model.$folder.removeDuplicates().sink { [weak self] folder in
            self?.watcher = folder.flatMap { FolderWatcher(path: $0.path) { [weak model] in model?.reloadFolder() } }
            if let folder { Settings.shared.panelFolder = folder.path }
        }
    }

    /// Shows a folder. Given a starting frame, the panel shrinks into place from there and takes the keyboard.
    func show(_ folder: URL, from start: NSRect? = nil) {
        let wasVisible = isVisible
        model.browse(folder)
        Settings.shared.isPanelOpen = true
        let home = wasVisible ? frame : restingFrame
        guard let start else {
            setFrame(home, display: true)
            return orderFrontRegardless()
        }
        if !wasVisible { setFrame(start, display: true) }
        makeKeyAndOrderFront(nil)
        focusTextField()
        if !wasVisible { morph(to: home) {} }
    }

    /// Grows to the given frame, then disappears so the launcher can take its place.
    func expand(to end: NSRect, then done: @escaping () -> Void) {
        morph(to: end) { [self] in
            dismiss()
            done()
        }
    }

    private func morph(to end: NSRect, then done: @escaping () -> Void) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            setFrame(end, display: true)
            return done()
        }
        isMorphing = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            animator().setFrame(end, display: true)
        } completionHandler: { [self] in
            MainActor.assumeIsolated {
                isMorphing = false
                invalidateShadow()
                done()
            }
        }
    }

    /// Where the user last left it, or the top right of the screen.
    private var restingFrame: NSRect {
        if let saved = Settings.shared.panelFrame, NSScreen.screens.contains(where: { $0.visibleFrame.intersection(saved).width > 80 }) {
            return saved
        }
        let area = NSScreen.main?.visibleFrame ?? .zero
        return NSRect(x: area.maxX - 320, y: area.maxY - 480, width: 300, height: 460)
    }

    override func dismiss() {
        orderOut(nil)
        Settings.shared.isPanelOpen = false
    }

    override func switchView() { onSwitchView() }

    /// Clears the filter, then hands the keyboard back to the app underneath, staying on screen.
    override func stepBack() {
        if !model.query.isEmpty { return model.query = "" }
        orderOut(nil)
        orderFrontRegardless()
    }

    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowDidResize(_ notification: Notification) { saveFrame() }
    private func saveFrame() { if isVisible, !isMorphing { Settings.shared.panelFrame = frame } }
}

/// Calls back shortly after anything is added to, removed from or renamed in a folder.
final class FolderWatcher {
    private let source: DispatchSourceFileSystemObject
    private var pending: DispatchWorkItem?

    init?(path: String, onChange: @escaping @MainActor () -> Void) {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
        source.setCancelHandler { close(descriptor) }
        source.setEventHandler { [weak self] in
            // Builds touch many files at once; wait for a pause.
            self?.pending?.cancel()
            let work = DispatchWorkItem { MainActor.assumeIsolated { onChange() } }
            self?.pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
        source.resume()
    }

    deinit {
        pending?.cancel()
        source.cancel()
    }
}

struct FolderView: View {
    final class Actions {
        var expand: () -> Void = {}
        var close: () -> Void = {}
    }

    @ObservedObject var model: SearchModel
    @ObservedObject var settings: Settings
    let actions: Actions

    private var theme: Theme { settings.theme }
    private var isPinned: Bool { model.folder.map { settings.pins.contains($0.path) } ?? false }

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.secondary)
                TextField("", text: $model.query, prompt: Text("Filter").foregroundStyle(theme.secondary))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: theme.design))
                    .accessibilityLabel("Filter this folder")
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(theme.text.opacity(0.07), in: RoundedRectangle(cornerRadius: min(theme.radius, 8)))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            if !theme.isMinimal { Rectangle().fill(theme.border).frame(height: 1) }
            list
        }
        .foregroundStyle(theme.text)
        .tint(theme.accent)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ThemeBackground(theme: theme, glow: theme.accent))
    }

    private var header: some View {
        HStack(spacing: 2) {
            button("chevron.up", "Go up a folder (⇧⇥)") { model.browseUp() }
            Menu {
                ForEach(Array(settings.pins.enumerated()), id: \.element) { index, path in
                    Button("\((path as NSString).lastPathComponent)\(index < 9 ? "   ⌘\(index + 1)" : "")") {
                        model.browse(URL(fileURLWithPath: path))
                    }
                }
                Divider()
                Button(isPinned ? "Unpin This Folder" : "Pin This Folder") { model.togglePin() }
            } label: {
                Text(model.folder?.path == "/" ? "/" : model.folder?.lastPathComponent ?? "")
                    .font(.system(size: 13, weight: .semibold, design: theme.design))
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: false, vertical: true)
            .help(model.folder?.path ?? "")
            Spacer(minLength: 4)
            if let terminal = settings.terminal {
                button("terminal", "Open in \(terminal.name) (⌘T)") { model.openWorkingFolder(in: terminal) }
            }
            button("arrow.up.left.and.arrow.down.right", "Back to the launcher (⌘O)", action: actions.expand)
            button("xmark", "Close (⌘W)", action: actions.close)
        }
        .padding(.horizontal, 8)
        .frame(height: 42)
        .background(WindowDragArea())
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(model.items) { item in
                        row(item)
                            .id(item.id)
                            .onTapGesture(count: 2) { model.run(item) }
                            .simultaneousGesture(TapGesture().onEnded { model.select(item.id) })
                            .onDrag { item.diskURL.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
                            .accessibilityAction { model.run(item) }
                    }
                }
                .padding(6)
            }
            .onChange(of: model.selection) { if let id = model.selected?.id { proxy.scrollTo(id) } }
            .onChange(of: model.folder) { if let id = model.selected?.id { proxy.scrollTo(id) } }
            .overlay {
                if model.items.isEmpty, let message = model.emptyMessage {
                    Text(message).font(.system(size: 12, design: theme.design)).foregroundStyle(theme.secondary)
                        .multilineTextAlignment(.center).padding(20)
                }
            }
        }
    }

    private func row(_ item: Item) -> some View {
        let isSelected = item.id == model.selected?.id
        return HStack(spacing: 8) {
            if case .file(let path) = item.icon { Image(nsImage: model.icon(path)).resizable().frame(width: 18, height: 18) }
            Text(item.title).font(.system(size: 13, design: theme.design)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            if case .enter = item.action {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).opacity(0.5)
            }
        }
        .foregroundStyle(isSelected ? theme.selectionText : theme.text)
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: max(2, min(theme.radius - 7, 9)), style: .continuous)
                    .fill(LinearGradient(colors: theme.selection, startPoint: .leading, endPoint: .trailing))
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Lets a borderless window be moved by dragging this area.
private struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}
}
