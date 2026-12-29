import AppKit

/// Owns the launcher and the floating folder panel, and turns one into the other.
@MainActor
final class Panels {
    let launcher: LauncherPanel
    let folder: FolderPanel

    init(model: SearchModel, openSettings: @escaping () -> Void) {
        launcher = LauncherPanel(model: model, openSettings: openSettings)
        folder = FolderPanel(openSettings: openSettings)
        launcher.onSwitchView = { [unowned self] in float() }
        folder.onSwitchView = { [unowned self] in unfloat() }
    }

    /// Puts back a panel that was open when Hop last quit.
    func restore() {
        if Settings.shared.isPanelOpen, let path = Settings.shared.panelFolder { folder.show(URL(fileURLWithPath: path)) }
    }

    /// Floats the folder in view or selected; failing that, the one floated last, or the first pin.
    private func float() {
        let fallback = Settings.shared.panelFolder ?? Settings.shared.pins.first
        guard let target = launcher.model.workingFolder ?? fallback.map({ URL(fileURLWithPath: $0) }) else { return NSSound.beep() }
        let start = launcher.frame
        folder.show(target, from: start)
        launcher.orderOut(nil)
    }

    private func unfloat() {
        let shown = folder.model.folder
        folder.expand(to: LauncherPanel.openingFrame) { [launcher] in launcher.present(browsing: shown) }
    }
}
