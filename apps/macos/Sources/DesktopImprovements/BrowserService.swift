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
        // Browsers may register for http, https, or both. Querying only https
        // missed some of them (Browserino #24), and the same bundle can be
        // returned twice (#39), so dedupe by bundle id.
        var bundleIDs = Set<String>()
        for scheme in ["http", "https"] {
            if let handlers = LSCopyAllHandlersForURLScheme(
                scheme as CFString
            )?.takeRetainedValue() as? [String] {
                bundleIDs.formUnion(handlers)
            }
        }

        var byID: [String: InstalledBrowser] = [:]
        for bundleID in bundleIDs {
            guard let url = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: bundleID
            ) else { continue }
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            byID[bundleID] = InstalledBrowser(name: name, bundleID: bundleID)
        }

        browsers = byID.values.sorted {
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
