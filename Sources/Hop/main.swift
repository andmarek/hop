import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = SearchModel()
    private lazy var panels = Panels(model: model) { [weak self] in self?.settingsWindow.show() }
    private var panel: LauncherPanel { panels.launcher }
    private let settingsWindow = SettingsWindow()
    private lazy var hotKey = HotKey { [weak self] in
        MainActor.assumeIsolated { self?.panel.toggle() }
    }
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "hare.fill", accessibilityDescription: "Hop")
        statusItem.menu = NSMenu()
        statusItem.menu?.delegate = self

        model.indexFiles()
        NSApp.mainMenu = Self.mainMenu()
        Settings.shared.registerShortcut = { [weak self] in self?.hotKey.register($0) ?? false }
        Settings.shared.applyShortcut()
        if Settings.shared.shortcutFailed { settingsWindow.show() }
        panels.restore()
        // Introduce itself once; afterwards start silently, e.g. at login.
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            panel.present()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.present()
        return false
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(to: menu, "Open Hop (\(Settings.shared.shortcut.label))", #selector(openPanel))
        menu.addItem(.separator())
        add(to: menu, "Settings…", #selector(openSettings))
        menu.addItem(.separator())
        add(to: menu, "Quit Hop", #selector(quit))
    }

    private func add(to menu: NSMenu, _ title: String, _ action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    @objc private func openPanel() { panel.present() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openSettings() { settingsWindow.show() }

    /// Never shown (Hop has no Dock presence), but gives the settings window its usual shortcut.
    private static func mainMenu() -> NSMenu {
        let window = NSMenu()
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let root = NSMenu()
        let item = NSMenuItem()
        item.submenu = window
        root.addItem(item)
        return root
    }
}

MainActor.assumeIsolated {
    DevTools.runIfRequested()
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { NSApplication.shared.run() }
}
