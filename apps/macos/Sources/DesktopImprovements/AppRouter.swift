import AppKit
import Foundation

/// Entry point for links delivered by macOS when this app is the default
/// browser. Routes them through the rules, or offers the picker.
@MainActor
final class AppRouter {
    static let shared = AppRouter()
    weak var app: AppState?

    func handle(_ url: URL) {
        guard let app else { return }
        let settings = app.config.browser
        // Hold Option to force the picker even when a browser or rule is set.
        let forcePicker = NSEvent.modifierFlags.contains(.option)

        if settings.enabled && !forcePicker {
            let target = Core.routeBrowser(
                url: url.absoluteString,
                rules: settings.rules,
                defaultBrowser: settings.defaultBrowser
            )
            if let target,
               let bundleID = target.bundleId,
               let browser = app.browser.browsers.first(
                   where: { $0.bundleID == bundleID }
               ) {
                app.browser.open(url: url, in: browser, profile: target.profile)
                return
            }
        }

        let browsers = app.browser.visibleBrowsers
        guard let fallback = browsers.first else { return }
        if browsers.count == 1 {
            app.browser.open(url: url, in: fallback)
            return
        }
        BrowserPickerWindowController.shared.show(
            url: url,
            browsers: browsers
        ) { picked, remember in
            if remember, let host = url.host {
                app.rememberBrowser(picked, for: host)
            }
            app.browser.open(url: url, in: picked)
        }
    }
}
