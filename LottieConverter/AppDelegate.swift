import Cocoa

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 这个宿主 App 只负责承载 Finder Sync Extension，不需要任何可见 UI。
        NSApp.setActivationPolicy(.prohibited)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
