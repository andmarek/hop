import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()
    private let defaults = UserDefaults.standard
    /// Turned off by DevTools so test runs leave saved settings alone.
    var persists = true

    @Published var themeID: String { didSet { save(themeID, "theme") } }
    @Published var glowFollowsApp: Bool { didSet { save(glowFollowsApp, "glowFollowsApp") } }
    @Published var shortcut: Shortcut {
        didSet {
            save(shortcut.rawValue, "shortcut")
            applyShortcut()
        }
    }
    @Published var terminalID: String { didSet { save(terminalID, "terminal") } }
    /// The app Command-E opens folders in. Nil until the user picks one.
    @Published var folderApp: ExternalApp? { didSet { save(folderApp?.id ?? "", "folderApp") } }
    /// Paths of pinned folders, in the order they were pinned.
    @Published var pins: [String] { didSet { save(pins, "pins") } }
    /// The folder panel: what it last showed, whether it is on screen, and where.
    var panelFolder: String? { didSet { save(panelFolder ?? "", "panelFolder") } }
    var isPanelOpen: Bool { didSet { save(isPanelOpen, "isPanelOpen") } }
    var panelFrame: NSRect? { didSet { save(panelFrame.map(NSStringFromRect) ?? "", "panelFrame") } }
    @Published private(set) var shortcutFailed = false

    /// Registers a shortcut, returning false if macOS refuses it.
    var registerShortcut: (Shortcut) -> Bool = { _ in true }
    var theme: Theme { Theme.find(themeID) }
    var terminal: ExternalApp? { ExternalApp.terminals.first { $0.id == terminalID } ?? ExternalApp.terminals.first }

    private init() {
        themeID = defaults.string(forKey: "theme") ?? "aurora"
        glowFollowsApp = defaults.object(forKey: "glowFollowsApp") as? Bool ?? true
        terminalID = defaults.string(forKey: "terminal") ?? ExternalApp.terminals.first?.id ?? ""
        folderApp = ExternalApp(bundleID: defaults.string(forKey: "folderApp") ?? "")
        pins = defaults.stringArray(forKey: "pins") ?? []
        panelFolder = defaults.string(forKey: "panelFolder").flatMap { $0.isEmpty ? nil : $0 }
        isPanelOpen = defaults.bool(forKey: "isPanelOpen")
        panelFrame = defaults.string(forKey: "panelFrame").flatMap { $0.isEmpty ? nil : NSRectFromString($0) }
        shortcut = defaults.string(forKey: "shortcut").flatMap(Shortcut.init) ?? .optionSpace
    }

    func applyShortcut() { shortcutFailed = !registerShortcut(shortcut) }

    private func save(_ value: Any, _ key: String) { if persists { defaults.set(value, forKey: key) } }
}

struct SettingsView: View {
    static let size = NSSize(width: 640, height: 750)
    @ObservedObject var settings: Settings
    @ObservedObject var preview: SearchModel
    @Environment(\.colorScheme) private var systemScheme
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var isPickingApp = false

    @State private var wallpaper = NSScreen.main.flatMap(NSWorkspace.shared.desktopImageURL).flatMap(NSImage.init(contentsOf:))

    private let previewScale = 0.62

    var body: some View {
        VStack(spacing: 0) {
            livePreview
            VStack(alignment: .leading, spacing: 18) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 6), spacing: 12) {
                    ForEach(Theme.all) { theme in
                        ThemeCard(theme: theme, isSelected: theme.id == settings.themeID) {
                            withAnimation(.easeOut(duration: 0.2)) { settings.themeID = theme.id }
                        }
                    }
                }
                Divider()
                option("Glow matches the selected app (glass themes)", note: nil) {
                    Toggle("", isOn: $settings.glowFollowsApp).toggleStyle(.switch)
                        .disabled(settings.theme.glow == 0)
                }
                option("Shortcut", note: settings.shortcutFailed ? "Another app is using this one. Pick a different shortcut." : nil) {
                    Picker("", selection: $settings.shortcut) {
                        ForEach(Shortcut.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .fixedSize()
                }
                option("Open folders in terminal (⌘T)", note: nil) {
                    Picker("", selection: $settings.terminalID) {
                        ForEach(ExternalApp.terminals) { Text($0.name).tag($0.id) }
                    }
                    .fixedSize()
                }
                option("Open folders in app (⌘E)", note: nil) {
                    HStack {
                        if settings.folderApp != nil {
                            Button("Remove") { settings.folderApp = nil }
                        }
                        Button(settings.folderApp?.name ?? "Choose App…") { isPickingApp = true }
                            .popover(isPresented: $isPickingApp, arrowEdge: .trailing) {
                                AppPicker { app in
                                    settings.folderApp = app
                                    isPickingApp = false
                                }
                            }
                    }
                }
                option("Open at login", note: loginError) {
                    Toggle("", isOn: Binding(get: { opensAtLogin }, set: setLogin)).toggleStyle(.switch)
                }
            }
            .padding(24)
            Spacer(minLength: 0)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var livePreview: some View {
        let size = LauncherPanel.size
        return LauncherView(model: preview, settings: settings, isPreview: true)
            .themeSurface(settings.theme)
            .environment(\.colorScheme, settings.theme.colorScheme ?? systemScheme)
            .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            .scaleEffect(previewScale)
            .frame(width: size.width * previewScale, height: size.height * previewScale)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .background { desktop }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview of the \(settings.theme.name) theme")
    }

    /// The user's wallpaper, so glass themes look the way they will in use.
    @ViewBuilder private var desktop: some View {
        if let wallpaper { Image(nsImage: wallpaper).resizable().scaledToFill() }
        else {
            LinearGradient(colors: [Color(red: 0.42, green: 0.56, blue: 0.66), Color(red: 0.80, green: 0.66, blue: 0.56)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func option(_ title: String, note: String?, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let note { Text(note).font(.caption).foregroundStyle(.red) }
            }
            Spacer()
            control().labelsHidden().accessibilityLabel(title)
        }
    }

    private func setLogin(_ on: Bool) {
        loginError = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { loginError = error.localizedDescription }
        opensAtLogin = SMAppService.mainApp.status == .enabled
        if on, !opensAtLogin, loginError == nil { loginError = "Allow Hop in System Settings › General › Login Items." }
    }
}

/// A tiny drawing of the launcher in one theme.
private struct ThemeCard: View {
    let theme: Theme
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        let radius = theme.radius / 1.8
        Button(action: choose) {
            VStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Aa").font(.system(size: 15, weight: .semibold, design: theme.design)).foregroundStyle(theme.text)
                    RoundedRectangle(cornerRadius: min(theme.radius / 4, 4))
                        .fill(LinearGradient(colors: theme.selection, startPoint: .leading, endPoint: .trailing))
                        .frame(height: 11)
                    Capsule().fill(theme.secondary.opacity(0.6)).frame(width: 40, height: 4)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 66)
                .background(ThemeBackground(theme: small, glow: theme.accent))
                .background(theme.isGlass && theme.isDark == true ? Color(white: 0.16) : .gray.opacity(theme.isGlass ? 0.35 : 0),
                            in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2))
                Text(theme.name).font(.system(size: 11, weight: isSelected ? .semibold : .regular)).lineLimit(1).fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var small: Theme {
        var copy = theme
        copy.radius = theme.radius / 1.8
        return copy
    }
}

@MainActor
final class SettingsWindow {
    private var window: NSWindow?
    private let preview = SearchModel(remembersUsage: false)

    func show() {
        let window = self.window ?? make()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func make() -> NSWindow {
        preview.setApps(AppIndex.scan())
        preview.query = "s"
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size),
                         styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Hop Settings"
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: SettingsView(settings: .shared, preview: preview))
        w.center()
        return w
    }
}
