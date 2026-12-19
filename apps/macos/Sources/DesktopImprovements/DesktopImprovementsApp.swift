import SwiftUI

@main
struct DesktopImprovementsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var app = AppState()

    var body: some Scene {
        MenuBarExtra("Desktop Improvements", systemImage: menuBarIcon) {
            MenuBarView()
                .environmentObject(app)
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    SettingsWindowController.shared.show(app: app)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }

    private var menuBarIcon: String {
        if !app.focus.trusted {
            return "exclamationmark.triangle"
        }
        return app.config.focus.enabled ? "cursorarrow.motionlines" : "pause.circle"
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Also set LSUIElement in Info.plist for the bundled app.
        NSApp.setActivationPolicy(.accessory)
    }
}
