import AppKit
import LauncherCore
import SwiftUI

/// Development aids, none of which touch saved settings or a running Hop:
///   Hop --snapshot out.png [query] [theme] [folder]    picture of the launcher over a bright and a dark backdrop
///   Hop --snapshot-settings out.png [theme]    draw the settings window to a file
///   Hop --snapshot-panel out.png folder [theme]    picture of the floating folder panel
///   Hop --self-test [app name]                 drive the launcher by keyboard, optionally launching an app
///   Hop --open-folder path bundle-id           open a folder in a terminal or chosen app
@MainActor
enum DevTools {
    static func runIfRequested() {
        let args = Array(CommandLine.arguments.dropFirst())
        func arg(_ i: Int) -> String? { args.indices.contains(i) ? args[i] : nil }
        guard let mode = args.first, ["--snapshot", "--snapshot-settings", "--self-test", "--open-folder", "--snapshot-panel"].contains(mode) else { return }
        NSApplication.shared.setActivationPolicy(.accessory)
        Settings.shared.persists = false
        var ok = true
        switch mode {
        case "--snapshot":
            if let theme = arg(3) { Settings.shared.themeID = theme }
            let (model, panel) = launcher()
            model.setFiles(FileIndex.scan(NSHomeDirectory()))
            if let folder = arg(4) { model.browse(URL(fileURLWithPath: folder)) }
            model.query = arg(2) ?? ""
            ok = photograph(panel, to: arg(1) ?? "launcher.png")
        case "--snapshot-settings":
            if let theme = arg(2) { Settings.shared.themeID = theme }
            let window = SettingsWindow().make()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            wait(1)
            ok = capture([window], to: arg(1) ?? "settings.png")
        case "--snapshot-panel":
            if let theme = arg(3) { Settings.shared.themeID = theme }
            let panel = FolderPanel {}
            panel.model.browse(URL(fileURLWithPath: arg(2) ?? NSHomeDirectory()))
            ok = photograph(panel, to: arg(1) ?? "panel.png")
        case "--open-folder":
            var result: Error??
            ExternalApp(id: arg(2) ?? "", name: "").open(folder: URL(fileURLWithPath: arg(1) ?? "")) { result = .some($0) }
            for _ in 0..<300 where result == nil { wait(0.1) }
            if case .some(.none) = result {} else { print("failed: \(String(describing: result))"); ok = false }
        default: ok = selfTest(launching: arg(1))
        }
        exit(ok ? 0 : 1)
    }

    private static func launcher(openSettings: @escaping () -> Void = {}) -> (SearchModel, LauncherPanel) {
        let model = SearchModel(remembersUsage: false)
        model.setApps(AppIndex.scan())
        let panel = LauncherPanel(model: model, openSettings: openSettings)
        model.prepareToOpen()
        return (model, panel)
    }

    private static func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// Pictures Hop's own windows, front to back, as they look on screen. Glass is drawn by the window server, so drawing
    /// the views to an image would miss it. An app may capture its own windows without Screen Recording permission.
    private static func capture(_ windows: [NSWindow], to path: String) -> Bool {
        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return false }
        let ids = windows.map { UnsafeRawPointer(bitPattern: $0.windowNumber) }
        let list = ids.withUnsafeBufferPointer { CFArrayCreate(nil, UnsafeMutablePointer(mutating: $0.baseAddress!), ids.count, nil)! }
        guard let image = unsafeBitCast(symbol, to: Capture.self)(.null, list, 0)?.takeRetainedValue(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }

    /// Shows the launcher over a backdrop that is half bright and half dark, to check that text stays readable.
    private static func photograph(_ panel: HopPanel, to path: String) -> Bool {
        let area = NSRect(x: 100, y: 100, width: panel.frame.width + 80, height: panel.frame.height + 80)
        let backdrop = NSPanel(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        backdrop.level = .modalPanel
        backdrop.contentView = NSHostingView(rootView: HStack(spacing: 0) {
            ForEach([true, false], id: \.self) { bright in
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(0..<16) { i in
                        Text("The quick brown fox jumps over").font(.system(size: 22, weight: .bold))
                            .foregroundStyle(i % 4 == 0 ? Color.orange : bright ? .black : .white)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(bright ? Color.white : Color(white: 0.08))
            }
        })
        backdrop.orderFrontRegardless()
        panel.setFrameOrigin(NSPoint(x: area.minX + 40, y: area.minY + 40))
        panel.makeKeyAndOrderFront(nil)
        wait(1)
        return capture([panel, backdrop], to: path)
    }

    private static func draw(_ view: NSView, to path: String) {
        wait(0.8)
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        do { try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path)) }
        catch { print(error); exit(1) }
    }

    /// Opens the panel as the shortcut does, then feeds it key events directly, so it needs no permissions.
    private static func selfTest(launching appName: String?) -> Bool {
        var settingsOpened = false, ok = true
        let (model, panel) = launcher { settingsOpened = true }
        panel.present()

        func check(_ passed: Bool, _ label: String) { ok = ok && passed; print(passed ? "ok    \(label)" : "FAIL  \(label)") }
        func press(_ code: UInt16, _ chars: String = "", _ mods: NSEvent.ModifierFlags = []) {
            panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0,
                                             windowNumber: panel.windowNumber, context: nil, characters: chars,
                                             charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!)
            wait(0.05)
        }

        check(panel.firstResponder is NSTextView, "search field is focused on open")
        press(1, "s"); press(0, "a")
        check(model.query == "sa", "typing reaches the search field (got '\(model.query)')")
        check(model.selected?.title == "Safari", "'sa' selects Safari")
        press(125)
        check(model.selection == 1, "down arrow")
        press(126); press(126)
        check(model.selection == model.items.count - 1, "up arrow wraps to the end")
        press(45, "n", .control)
        check(model.selection == 0, "control-N wraps to the start")
        press(43, ",", .command)
        check(settingsOpened, "command-comma opens settings")
        press(53)
        check(model.query.isEmpty && panel.isVisible, "escape clears the query")
        press(53)
        check(!panel.isVisible, "second escape closes")
        panel.present()
        press(1, "s"); press(0, "a")
        check(model.query == "sa", "typing works after reopening (got '\(model.query)')")
        press(53); press(53)

        panel.present()
        model.query = "trash"
        check(model.selected?.title == "Trash", "'trash' finds the Trash")
        press(36, "\r")
        check(model.folder?.lastPathComponent == ".Trash" && (!model.items.isEmpty || model.emptyMessage != nil),
              "return shows the Trash (\(model.items.count) items; \(model.items.isEmpty ? model.emptyMessage ?? "" : "readable"))")
        press(53); press(53); press(53)

        // The app list used in settings.
        var picked: ExternalApp?
        let host = NSHostingView(rootView: AppPicker { picked = $0 })
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        wait(0.8)
        check(window.firstResponder is NSTextView, "app list: search field is focused")
        if let path = ProcessInfo.processInfo.environment["HOP_PICKER_IMAGE"] { draw(host.superview!, to: path) }
        for (code, chars) in [(17, "t"), (14, "e"), (7, "x"), (17, "t"), (14, "e"), (36, "\r")] as [(UInt16, String)] {
            window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                              windowNumber: window.windowNumber, context: nil, characters: chars,
                                              charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!)
            wait(0.05)
        }
        check(picked?.id == "com.apple.TextEdit", "app list: typing and return picks an app (got \(picked?.name ?? "nothing"))")
        window.orderOut(nil)

        // Files and browsing, against a throwaway folder.
        let root = NSTemporaryDirectory() + "hop-self-test-\(ProcessInfo.processInfo.processIdentifier)"
        defer { try? FileManager.default.removeItem(atPath: root) }
        for file in ["web/src/ZebraView.swift", "web/src/Other.swift", "web/README.md"] {
            let url = URL(fileURLWithPath: root + "/" + file)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data().write(to: url)
        }
        model.setFiles(FileIndex.scan(root))
        var opened: [String] = []
        model.openFolder = { app, folder in opened.append("\(app.name) \(folder.path)") }
        let terminal = Settings.shared.terminal?.name ?? ""
        func fieldText() -> String { (panel.firstResponder as? NSTextView)?.string ?? "no field" }

        panel.present()
        model.query = "zebrav"
        check(model.selected?.title == "ZebraView.swift", "search finds a file")
        press(48, "\t")
        check(model.folder?.path == root + "/web/src" && model.selected?.title == "ZebraView.swift",
              "tab shows its folder with the file still selected")
        check(fieldText() == "", "the text clears for filtering (field shows '\(fieldText())')")
        press(31, "o")
        check(model.items.map(\.title) == ["Other.swift"], "typing filters the folder")
        press(53)
        check(model.folder != nil && model.items.count == 2, "escape clears the filter first")
        press(48, "\u{19}", .shift)
        check(model.folder?.path == root + "/web" && model.selected?.title == "src", "shift-tab goes up and selects where you were")
        press(36, "\r")
        check(model.folder?.path == root + "/web/src" && panel.isVisible, "return steps into a folder")
        press(17, "t", .command)
        check(opened == ["\(terminal) \(root)/web/src"] && !panel.isVisible, "command-T opens the browsed folder in \(terminal)")

        panel.present()
        check(model.folder == nil, "reopening starts a fresh search")
        model.query = "zebrav"
        Settings.shared.folderApp = nil
        settingsOpened = false
        press(14, "e", .command)
        check(settingsOpened && opened.count == 1, "command-E opens settings until an app is chosen")
        Settings.shared.folderApp = ExternalApp(bundleID: "com.apple.TextEdit")
        press(14, "e", .command)
        check(opened.last == "TextEdit \(root)/web/src", "command-E opens a result's folder in the chosen app")
        panel.present()
        model.query = "zebrav"
        press(48, "\t"); press(53)
        check(model.folder == nil && model.query == "zebrav" && fieldText() == "zebrav", "escape returns to the search")
        press(53)
        press(50, "~"); press(44, "/")
        check(model.folder?.path == NSHomeDirectory() && fieldText() == "", "typing ~/ browses home (field shows '\(fieldText())')")
        model.query = root + "/web/s"; wait(0.05)
        check(model.folder?.path == root + "/web" && model.query == "s" && model.selected?.title == "src", "a pasted path is followed")
        press(53); press(53); press(49, " ")
        check(model.items.isEmpty && model.emptyMessage != nil, "a leading space searches files only")
        press(53); press(53)

        // Pins, and turning the launcher into the folder panel.
        Settings.shared.pins = []
        Settings.shared.panelFolder = nil
        Settings.shared.panelFrame = nil
        let pinModel = SearchModel(remembersUsage: false)
        pinModel.setApps(AppIndex.scan())
        let panels = Panels(model: pinModel) {}
        let main = panels.launcher, floating = panels.folder
        func press(_ window: NSWindow, _ code: UInt16, _ chars: String = "", _ mods: NSEvent.ModifierFlags = []) {
            window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0,
                                              windowNumber: window.windowNumber, context: nil, characters: chars,
                                              charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!)
            wait(0.05)
        }
        main.present(browsing: URL(fileURLWithPath: root + "/web"))
        press(main, 35, "p", .command)
        check(Settings.shared.pins == [root + "/web"], "command-P pins the folder")
        main.present()
        check(pinModel.selected?.id == "pin:" + root + "/web", "pins come first when Hop opens")
        press(main, 18, "1", .command)
        check(pinModel.folder?.path == root + "/web", "command-1 opens the first pin")
        press(main, 31, "o", .command)
        wait(0.5)
        check(floating.isVisible && !main.isVisible && floating.model.folder?.path == root + "/web", "command-O floats the folder")
        check(floating.frame.width == 300 && floating.level == .floating, "the panel shrinks into place, on top (\(floating.frame.size))")
        try? Data().write(to: URL(fileURLWithPath: root + "/web/added.txt"))
        wait(0.6)
        check(floating.model.items.contains { $0.title == "added.txt" }, "a new file appears by itself")
        try? FileManager.default.removeItem(atPath: root + "/web/added.txt")
        wait(0.6)
        check(!floating.model.items.contains { $0.title == "added.txt" }, "a deleted file disappears by itself")
        press(floating, 2, "s")
        check(floating.model.query == "s", "typing filters the panel")
        press(floating, 53); press(floating, 53)
        check(floating.isVisible && floating.model.folder != nil && !floating.isKeyWindow, "escape gives the keyboard back but keeps the panel")
        func click(row: Int, times: Int) {
            // Header 42, filter 28 + 8, divider 1, list padding 6, then rows of 28 + 1.
            let y = floating.frame.height - CGFloat(42 + 36 + 1 + 6 + row * 29 + 14)
            for n in 1...times {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    floating.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: 120, y: y), modifierFlags: [],
                                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: floating.windowNumber,
                                                          context: nil, eventNumber: 0, clickCount: n, pressure: 1)!)
                    wait(0.04)
                }
            }
            wait(0.4)
        }
        click(row: 1, times: 1)
        check(floating.model.selection == 1 && floating.model.folder?.path == root + "/web", "one click selects")
        check(!floating.isKeyWindow, "clicking a file doesn't take the keyboard")
        click(row: 0, times: 2)
        check(floating.model.folder?.path == root + "/web/src", "a double click opens a folder")
        floating.model.browseUp()
        main.present()
        check(floating.isVisible, "the panel stays while the launcher opens")
        main.orderOut(nil)
        press(floating, 31, "o", .command)
        wait(0.5)
        check(!floating.isVisible && main.isVisible && pinModel.folder?.path == root + "/web", "command-O turns it back into the launcher")
        press(main, 35, "p", .command)
        check(Settings.shared.pins.isEmpty, "command-P again unpins")
        main.orderOut(nil)

        let realRoot = URL(fileURLWithPath: root).path.withCString { realpath($0, nil).map { p in defer { free(p) }; return String(cString: p) } } ?? root
        let watcher = FileWatcher(root: realRoot)
        wait(2.5) // Let events from creating the files above arrive.
        _ = watcher.takeChanges()
        try? FileManager.default.createDirectory(atPath: root + "/.hidden/deep", withIntermediateDirectories: true)
        try? Data().write(to: URL(fileURLWithPath: root + "/.hidden/deep/x"))
        wait(2.5)
        _ = watcher.takeChanges() // Adding .hidden itself changes the root folder.
        try? Data().write(to: URL(fileURLWithPath: root + "/.hidden/deep/y"))
        wait(2.5)
        check(!watcher.takeChanges(), "changes inside hidden folders are ignored")
        try? Data().write(to: URL(fileURLWithPath: root + "/web/new.txt"))
        wait(2.5)
        check(watcher.takeChanges(), "a new file is noticed")

        if let appName {
            func running() -> NSRunningApplication? {
                NSWorkspace.shared.runningApplications.first { $0.localizedName == appName }
            }
            guard running() == nil else { print("skip  \(appName) is already running"); return ok }
            model.query = appName
            press(36, "\r")
            for _ in 0..<50 where running() == nil { wait(0.1) }
            check(running() != nil, "return launches \(appName)")
            wait(0.5)
            running()?.terminate()
        }
        return ok
    }
}
