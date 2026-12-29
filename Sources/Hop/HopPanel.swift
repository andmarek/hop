import AppKit
import Combine
import SwiftUI

/// A borderless, themed window that takes keyboard input without deactivating the app underneath.
class HopPanel: NSPanel {
    let model: SearchModel
    private let openSettings: () -> Void
    private var themeChanges: AnyCancellable?
    private var surface: NSView?

    init(model: SearchModel, size: NSSize, extraStyle: NSWindow.StyleMask = [], view: some View, openSettings: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: extraStyle.union([.borderless, .nonactivatingPanel]), backing: .buffered, defer: false)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none // Appear the instant the shortcut is pressed.

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        // Clipping makes the window's shadow follow the rounded corners.
        content.wantsLayer = true
        content.layer?.cornerCurve = .continuous
        content.layer?.masksToBounds = true
        let host = FirstClickHostingView(rootView: view)
        host.sizingOptions = []
        host.frame = content.bounds
        host.autoresizingMask = [.width, .height]
        content.addSubview(host)
        contentView = content
        themeChanges = Settings.shared.$themeID.sink { [weak self, weak content] id in
            guard let self, let content else { return }
            let theme = Theme.find(id)
            appearance = theme.appearance
            content.layer?.cornerRadius = theme.radius
            surface?.removeFromSuperview()
            surface = Self.surface(for: theme)
            if let surface {
                surface.frame = content.bounds
                surface.autoresizingMask = [.width, .height]
                content.addSubview(surface, positioned: .below, relativeTo: nil)
            }
            invalidateShadow()
        }
    }

    override var canBecomeKey: Bool { true }

    /// Escape.
    func stepBack() {}
    /// Command-O: turns the launcher into the folder panel, or back.
    func switchView() {}
    /// Command-W.
    func dismiss() { orderOut(nil) }

    func focusTextField() {
        // SwiftUI's @FocusState is unreliable while the app is inactive, so focus the field directly.
        contentView?.layoutSubtreeIfNeeded()
        if let field = contentView.flatMap(Self.textField) { makeFirstResponder(field) }
    }

    private static func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap(textField).first
    }

    // MARK: Keyboard

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handle(event) { return }
        super.sendEvent(event)
    }

    private func handle(_ event: NSEvent) -> Bool {
        // Leave keys alone while an input method (e.g. Japanese) is composing.
        if (firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch event.keyCode {
        case 125: model.move(1)
        case 126: model.move(-1)
        case 36, 76:
            if mods == .command { model.revealSelected() } else if let item = model.selected { model.run(item) }
        case 53:
            stepBack()
        case 48 where mods == .shift: model.browseUp()
        case 48 where mods.isEmpty: model.browseSelected()
        default:
            switch (mods, event.charactersIgnoringModifiers?.lowercased()) {
            case (.control, "n"): model.move(1)
            case (.control, "p"): model.move(-1)
            case ([.command, .shift], "c"): model.copySelectedPath()
            case (.command, "t"): model.openWorkingFolder(in: Settings.shared.terminal)
            case (.command, "e"): 
                if let app = Settings.shared.folderApp { model.openWorkingFolder(in: app) } else { openSettings() }
            case (.command, "p"): model.togglePin()
            case (.command, "o"): switchView()
            case (.command, "w"): dismiss()
            case (.command, let key?) where Int(key).map((1...9).contains) == true: model.openPin(Int(key)!)
            case (.command, ","): openSettings()
            // Menu-bar apps have no Edit menu to provide these.
            case (.command, "a"): return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)
            case (.command, "c"): return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
            case (.command, "x"): return NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self)
            case (.command, "v"): return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
            default: return false
            }
        }
        return true
    }

    /// The see-through layer behind the content, or nil for solid themes.
    private static func surface(for theme: Theme) -> NSView? {
        guard case .glass(let tint) = theme.surface else { return nil }
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = theme.radius
            glass.tintColor = tint.map { NSColor($0) }
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.maskImage = roundedMask(radius: theme.radius)
        return blur
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// Lets the first click act on what it hits even when the panel doesn't have the keyboard.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
