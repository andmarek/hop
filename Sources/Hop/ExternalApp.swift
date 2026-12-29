import AppKit

/// A terminal, or an app the user picked, that Hop can open a folder in.
struct ExternalApp: Identifiable, Equatable {
    let id: String // bundle identifier
    let name: String

    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    /// Any installed app, or nil if it isn't installed.
    init?(bundleID: String) {
        guard !bundleID.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        self.init(id: bundleID, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
    }

    private static let allTerminals = [
        ExternalApp(id: "com.superlogical.rex", name: "Rex"),
        ExternalApp(id: "com.mitchellh.ghostty", name: "Ghostty"),
        ExternalApp(id: "com.googlecode.iterm2", name: "iTerm"),
        ExternalApp(id: "net.kovidgoyal.kitty", name: "kitty"),
        ExternalApp(id: "org.alacritty", name: "Alacritty"),
        ExternalApp(id: "com.apple.Terminal", name: "Terminal"),
    ]
    /// Installed ones only, in order of preference.
    static let terminals = allTerminals.filter { $0.url != nil }

    @MainActor func open(folder: URL, completion: @escaping @MainActor @Sendable (Error?) -> Void) {
        guard let url else { return completion(CocoaError(.fileNoSuchFile)) }
        let config = NSWorkspace.OpenConfiguration()
        let done: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in
            DispatchQueue.main.async { completion(error) }
        }
        if id == "org.alacritty" {
            // Alacritty ignores folders it is asked to open, but takes one at launch.
            config.arguments = ["--working-directory", folder.path]
            config.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: done)
        } else {
            NSWorkspace.shared.open([folder], withApplicationAt: url, configuration: config, completionHandler: done)
        }
    }
}
