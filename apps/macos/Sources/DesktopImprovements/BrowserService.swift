import AppKit
import Combine
import Foundation

struct InstalledBrowser: Identifiable, Hashable {
    let name: String
    let bundleID: String

    var id: String { bundleID }
}

/// Browser discovery and URL routing (the Browserino behaviour).
final class BrowserService: ObservableObject {
    @Published private(set) var browsers: [InstalledBrowser] = []

    init() {
        refresh()
    }

    func refresh() {
        guard let handlers = LSCopyAllHandlersForURLScheme(
            "https" as CFString
        )?.takeRetainedValue() as? [String] else {
            browsers = []
            return
        }

        let found = handlers.compactMap { bundleID -> InstalledBrowser? in
            guard let url = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: bundleID
            ) else { return nil }
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            return InstalledBrowser(name: name, bundleID: bundleID)
        }

        browsers = Array(Set(found)).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func open(url: URL, settings: BrowserSettings) {
        guard settings.enabled else {
            NSWorkspace.shared.open(url)
            return
        }

        let target = Core.routeBrowser(
            url: url.absoluteString,
            rules: settings.rules,
            defaultBrowser: settings.defaultBrowser
        )

        guard let target,
              let bundleID = target.bundleId,
              let appURL = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: bundleID
              ) else {
            NSWorkspace.shared.open(url)
            return
        }

        NSWorkspace.shared.open(
            [url],
            withApplicationAt: appURL,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }
}
