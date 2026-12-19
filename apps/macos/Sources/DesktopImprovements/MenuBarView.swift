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
        Menu("Window Keeper") {
            Toggle(
                "Keep windows tidy",
                isOn: Binding(
                    get: { app.config.window.enabled },
                    set: {
                        app.config.window.enabled = $0
                        app.apply()
                    }
                )
            )
            Toggle(
                "Center cursor on focus",
                isOn: Binding(
                    get: { app.config.focus.warpX == 0.5 && app.config.focus.warpY == 0.5 },
                    set: { enabled in
                        app.config.focus.warpX = enabled ? 0.5 : 0
                        app.config.focus.warpY = enabled ? 0.5 : 0
                        app.apply()
                    }
                )
            )
            Divider()
            Button("Arrange front app windows") {
                app.windowKeeper.arrangeWindows()
            }
        }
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
