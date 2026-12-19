import SwiftUI

@main
struct DesktopImprovementsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var app = AppState()

    var body: some Scene {
        MenuBarExtra("Desktop Improvements", systemImage: "cursorarrow.motionlines") {
            MenuBarView()
                .environmentObject(app)
        }
        Settings {
            SettingsView()
                .environmentObject(app)
                .frame(minWidth: 640, minHeight: 480)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Also set LSUIElement in Info.plist for the bundled app.
        NSApp.setActivationPolicy(.accessory)
    }
}
