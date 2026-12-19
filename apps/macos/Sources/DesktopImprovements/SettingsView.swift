import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        TabView {
            FocusSettingsView()
                .tabItem { Label("Focus", systemImage: "cursorarrow.motionlines") }
            BrowserSettingsView()
                .tabItem { Label("Browsers", systemImage: "safari") }
            EmojiSettingsView()
                .tabItem { Label("Emoji", systemImage: "face.smiling") }
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
        }
        .padding(12)
        .onChange(of: app.config) { _, _ in
            app.apply()
        }
        .onAppear {
            // Accessory (menu-bar) apps are not active by default, so a newly
            // created Settings window can stay hidden behind other apps.
            NSApp.activate()
            DispatchQueue.main.async {
                for window in NSApp.windows where window.isVisible && window.canBecomeMain {
                    window.makeKeyAndOrderFront(nil)
                }
            }
        }
    }
}
