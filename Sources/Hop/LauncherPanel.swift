import AppKit

/// The launcher: opens over everything with the shortcut, and closes as soon as it loses the keyboard.
final class LauncherPanel: HopPanel, NSWindowDelegate {
    static let size = NSSize(width: 760, height: 520)
    /// Turns the launcher into the folder panel.
    var onSwitchView: () -> Void = {}

    init(model: SearchModel, openSettings: @escaping () -> Void) {
        super.init(model: model, size: Self.size,
                   view: LauncherView(model: model, settings: .shared, openSettings: openSettings), openSettings: openSettings)
        level = .modalPanel
        delegate = self
        model.onDismiss = { [weak self] in self?.orderOut(nil) }
    }

    func toggle() { isVisible && isKeyWindow ? orderOut(nil) : present() }

    /// Where the launcher opens: a little above the middle of the screen with the pointer.
    static var openingFrame: NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        return NSRect(origin: NSPoint(x: area.midX - size.width / 2, y: area.minY + (area.height - size.height) * 0.65), size: size)
    }

    func present(browsing folder: URL? = nil) {
        setFrameOrigin(Self.openingFrame.origin)
        model.prepareToOpen()
        if let folder { model.browse(folder) }
        makeKeyAndOrderFront(nil)
        focusTextField()
    }

    func windowDidResignKey(_ notification: Notification) { orderOut(nil) }
    override func stepBack() { if !model.escape() { orderOut(nil) } }
    override func switchView() { onSwitchView() }
}
