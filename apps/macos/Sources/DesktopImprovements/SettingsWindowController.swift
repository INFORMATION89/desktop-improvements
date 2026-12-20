import AppKit
import SwiftUI

/// Owns a single retained Settings window.
///
/// The SwiftUI `Settings` scene can be dismissed by the system when another
/// app (System Settings) takes over. A plain `NSWindow` with
/// `isReleasedWhenClosed = false` stays alive: closing it only orders it out,
/// and `show` brings the same window back. This is the fix for the window
/// disappearing after System Settings closes.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    func show(app: AppState) {
        if window == nil {
            create(app: app)
        }
        // Accessory apps cannot reliably take the menu bar. Become a regular
        // app while Settings is open so the app menu appears at the left, then
        // return to accessory when the window closes.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    private func create(app: AppState) {
        let hosting = NSHostingController(
            rootView: SettingsView()
                .environmentObject(app)
        )
        let window = NSWindow(contentViewController: hosting)
        window.title = "Desktop Improvements"
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.setContentSize(NSSize(width: Metrics.windowDefaultWidth, height: Metrics.windowDefaultHeight))
        window.contentMinSize = NSSize(width: Metrics.windowMinWidth, height: Metrics.windowMinHeight)
        window.center()
        window.delegate = self
        self.window = window
    }
}
