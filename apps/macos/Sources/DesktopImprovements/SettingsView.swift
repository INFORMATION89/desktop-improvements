import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        tabs
            .onChange(of: app.config) { _, _ in
                app.apply()
            }
            .onAppear {
                bringWindowsForward()
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: NSApplication.didBecomeActiveNotification
                )
            ) { _ in
                // Returning from System Settings should not leave our window
                // buried behind other apps.
                bringWindowsForward()
            }
    }

    @ViewBuilder
    private var tabs: some View {
        if #available(macOS 15.0, *) {
            tabView.containerBackground(.ultraThinMaterial, for: .window)
        } else {
            tabView.glassWindowBackground()
        }
    }

    private var tabView: some View {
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
    }

    private func bringWindowsForward() {
        NSApp.activate()
        DispatchQueue.main.async {
            for window in NSApp.windows where window.isVisible && window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }
}
