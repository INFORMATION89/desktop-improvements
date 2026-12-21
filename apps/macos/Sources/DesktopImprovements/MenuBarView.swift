import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var app: AppState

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
        .keyboardShortcut("f", modifiers: [.command, .shift])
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
        .keyboardShortcut("e", modifiers: [.command, .shift])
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
        Menu("Wallpaper") {
            Button("Next") {
                app.wallpaper.chooseRandom()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Previous") {
                app.wallpaper.previousWallpaper()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(app.wallpaper.history.count < 2)
            Button(app.wallpaper.rotationPaused ? "Resume Rotation" : "Pause Rotation") {
                app.wallpaper.toggleRotationPause()
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            Divider()
            Button("Reveal Current in Finder") {
                app.wallpaper.revealCurrent()
            }
            .disabled(app.wallpaper.lastImage == nil)
        }
        Divider()
        Button("Route Clipboard URL") {
            routeClipboardURL()
        }
        .keyboardShortcut("o", modifiers: [.command, .shift])
        .disabled(clipboardURL() == nil)
        Button("Choose Browser for Clipboard URL…") {
            chooseBrowserForClipboardURL()
        }
        .keyboardShortcut("b", modifiers: [.command, .shift])
        .disabled(clipboardURL() == nil || app.browser.visibleBrowsers.isEmpty)
        Button("Settings…") {
            SettingsWindowController.shared.show(app: app)
        }
        .keyboardShortcut(",", modifiers: .command)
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

    private func chooseBrowserForClipboardURL() {
        guard let url = clipboardURL() else { return }
        BrowserPickerWindowController.shared.show(
            url: url,
            browsers: app.browser.visibleBrowsers
        ) { browser, remember in
            if remember, let host = url.host {
                app.rememberBrowser(browser, for: host)
            }
            app.browser.open(url: url, in: browser)
        }
    }
}
