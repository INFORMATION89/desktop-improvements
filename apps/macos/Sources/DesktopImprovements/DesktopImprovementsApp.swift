import SwiftUI

@main
struct DesktopImprovementsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var app: AppState

    init() {
        let state = AppState()
        _app = StateObject(wrappedValue: state)
        // Useful for automation and screenshots: open Settings immediately.
        if CommandLine.arguments.contains("--settings") {
            DispatchQueue.main.async {
                SettingsWindowController.shared.show(app: state)
            }
        }
        if CommandLine.arguments.contains("--ax-probe") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                state.focus.probeCapabilities()
            }
        }
        if CommandLine.arguments.contains("--picker"),
           let url = URL(string: "https://google.com") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                BrowserPickerWindowController.shared.show(
                    url: url,
                    browsers: state.browser.visibleBrowsers
                ) { _, _ in }
            }
        }
    }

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

    /// Links delivered because this app is the default http/https handler.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            AppRouter.shared.handle(url)
        }
    }
}
