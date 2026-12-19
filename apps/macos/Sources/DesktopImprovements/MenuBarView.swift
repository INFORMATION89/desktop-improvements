import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Toggle(
            "Focus follows mouse",
            isOn: Binding(
                get: { app.config.focus.enabled },
                set: {
                    app.config.focus.enabled = $0
                    app.apply()
                }
            )
        )
        Toggle(
            "Emoji shortcodes",
            isOn: Binding(
                get: { app.config.emoji.enabled },
                set: {
                    app.config.emoji.enabled = $0
                    app.apply()
                }
            )
        )
        Divider()
        Button("Route Clipboard URL") {
            routeClipboardURL()
        }
        .disabled(clipboardURL() == nil)
        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        Divider()
        Text(app.focus.running ? "Focus engine: running" : "Focus engine: stopped")
            .font(.caption)
            .foregroundStyle(.secondary)
        Button("Quit Desktop Improvements") {
            NSApplication.shared.terminate(nil)
        }
    }

    private func clipboardURL() -> URL? {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            return nil
        }
        return URL(string: text)
    }

    private func routeClipboardURL() {
        guard let url = clipboardURL() else { return }
        app.browser.open(url: url, settings: app.config.browser)
    }
}
