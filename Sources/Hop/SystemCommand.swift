import AppKit

enum SystemCommand: String, CaseIterable {
    case lock = "Lock Screen"
    case sleep = "Sleep"
    case displayOff = "Turn Off Display"
    case screenSaver = "Start Screen Saver"

    var symbol: String {
        switch self {
        case .lock: return "lock.fill"
        case .sleep: return "moon.fill"
        case .displayOff: return "display"
        case .screenSaver: return "sparkles.tv"
        }
    }

    /// Returns false if the command could not be started.
    func run() -> Bool {
        switch self {
        case .lock:
            guard let lock = Self.lockFunction else { return false }
            return lock() == 0
        case .sleep: return pmset("sleepnow")
        case .displayOff: return pmset("displaysleepnow")
        case .screenSaver:
            return NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"))
        }
    }

    /// macOS has no public API for locking; this is the private call behind the Apple menu item.
    static var lockFunction: (@convention(c) () -> Int32)? {
        guard let h = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY),
              let f = dlsym(h, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(f, to: (@convention(c) () -> Int32).self)
    }

    private func pmset(_ argument: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = [argument]
        return (try? p.run()) != nil
    }
}
