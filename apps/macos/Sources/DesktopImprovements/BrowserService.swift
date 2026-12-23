import AppKit
import Combine
import Foundation

struct InstalledBrowser: Identifiable, Hashable {
    let name: String
    let bundleID: String

    var id: String { bundleID }
}

struct BrowserProfile: Identifiable, Hashable {
    /// The directory name Chromium expects in `--profile-directory`.
    let directory: String
    let name: String

    var id: String { directory }
}

/// Browser discovery and URL routing (the Browserino behaviour).
final class BrowserService: ObservableObject {
    @Published private(set) var browsers: [InstalledBrowser] = []
    @Published private(set) var hiddenBrowserIDs: Set<String> = []
    @Published private(set) var defaultBrowserError: String?

    private var profileCache: [String: [BrowserProfile]] = [:]
    private var preferredOrder: [String] = []

    private static let orderKey = "browser.order"
    private static let hiddenKey = "browser.hidden"

    init() {
        preferredOrder = UserDefaults.standard.stringArray(forKey: Self.orderKey) ?? []
        hiddenBrowserIDs = Set(
            UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? []
        )
        refresh()
    }

    /// Browsers offered in menus and the picker, in the saved order.
    var visibleBrowsers: [InstalledBrowser] {
        browsers.filter { !hiddenBrowserIDs.contains($0.bundleID) }
    }

    /// Native list reordering. Hidden browsers stay at the end of the array,
    /// so the visible section's indices map directly onto the prefix.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var ordered = browsers
        ordered.move(fromOffsets: source, toOffset: destination)
        browsers = ordered
        preferredOrder = ordered.map(\.bundleID)
        UserDefaults.standard.set(preferredOrder, forKey: Self.orderKey)
    }

    /// Drag reordering by identity. Dropping onto a row below the source puts
    /// the source after it; dropping above puts it before.
    func move(_ source: InstalledBrowser, to target: InstalledBrowser) {
        guard source != target,
              let from = browsers.firstIndex(of: source),
              let to = browsers.firstIndex(of: target)
        else { return }

        var ordered = browsers
        let item = ordered.remove(at: from)
        ordered.insert(item, at: to)
        browsers = ordered
        preferredOrder = ordered.map(\.bundleID)
        UserDefaults.standard.set(preferredOrder, forKey: Self.orderKey)
    }

    private func sorted(_ list: [InstalledBrowser]) -> [InstalledBrowser] {
        list.sorted { first, second in
            let firstHidden = hiddenBrowserIDs.contains(first.bundleID)
            let secondHidden = hiddenBrowserIDs.contains(second.bundleID)
            if firstHidden != secondHidden {
                return !firstHidden
            }

            let firstIndex = preferredOrder.firstIndex(of: first.bundleID)
            let secondIndex = preferredOrder.firstIndex(of: second.bundleID)
            switch (firstIndex, secondIndex) {
            case let (a?, b?):
                return a < b
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return first.name.localizedCaseInsensitiveCompare(second.name)
                    == .orderedAscending
            }
        }
    }

    func setHidden(_ browser: InstalledBrowser, hidden: Bool) {
        if hidden {
            hiddenBrowserIDs.insert(browser.bundleID)
        } else {
            hiddenBrowserIDs.remove(browser.bundleID)
        }
        UserDefaults.standard.set(
            Array(hiddenBrowserIDs),
            forKey: Self.hiddenKey
        )
        browsers = sorted(browsers)
    }

    func appURL(for bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    /// Ask macOS to make this app the http/https handler. It then receives
    /// links and routes them, which is Browserino's core behaviour.
    func setAsDefaultBrowser() {
        defaultBrowserError = nil
        let bundleURL = Bundle.main.bundleURL
        for scheme in ["http", "https"] {
            NSWorkspace.shared.setDefaultApplication(
                at: bundleURL,
                toOpenURLsWithScheme: scheme
            ) { [weak self] error in
                guard let error else { return }
                Diagnostics.log(
                    "default-browser.error \(scheme) \(error.localizedDescription)"
                )
                DispatchQueue.main.async {
                    self?.defaultBrowserError = error.localizedDescription
                }
            }
        }
    }

    /// Drop the custom order and return to the alphabetical default.
    func sortAlphabetically() {
        preferredOrder = []
        UserDefaults.standard.removeObject(forKey: Self.orderKey)
        refresh()
    }

    func refresh() {
        profileCache.removeAll()
        // Browsers may register for http, https, or both. Querying only https
        // missed some of them (Browserino #24), and the same bundle can be
        // returned twice (#39), so dedupe by bundle id.
        var bundleIDs = Set<String>()
        for scheme in ["http", "https"] {
            guard let probe = URL(string: "\(scheme)://example.com") else { continue }
            for url in NSWorkspace.shared.urlsForApplications(toOpen: probe) {
                if let bundleID = Bundle(url: url)?.bundleIdentifier {
                    bundleIDs.insert(bundleID)
                }
            }
        }

        var byID: [String: InstalledBrowser] = [:]
        let ownBundleID = Bundle.main.bundleIdentifier
        for bundleID in bundleIDs {
            // This app routes links; it must never be offered as a target.
            guard bundleID != ownBundleID else { continue }
            guard let url = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: bundleID
            ) else { continue }
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            byID[bundleID] = InstalledBrowser(name: name, bundleID: bundleID)
        }

        browsers = sorted(Array(byID.values))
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
              let browser = browsers.first(where: { $0.bundleID == bundleID })
        else {
            // Unknown target: use a real browser, never ourselves.
            if let fallback = visibleBrowsers.first {
                open(url: url, in: fallback)
            }
            return
        }
        open(url: url, in: browser, profile: target.profile)
    }

    func open(url: URL, in browser: InstalledBrowser, profile: String? = nil) {
        // Never hand a link back to ourselves: that would loop.
        guard browser.bundleID != Bundle.main.bundleIdentifier else {
            if let fallback = visibleBrowsers.first {
                open(url: url, in: fallback)
            }
            return
        }
        guard let appURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: browser.bundleID
        ) else {
            NSWorkspace.shared.open(url)
            return
        }

        // Chromium browsers accept a profile directory on the command line.
        // NSWorkspace cannot pass arguments, so launch the executable directly
        // and let the running browser instance handle it.
        if let profile,
           !profile.isEmpty,
           Self.supportsProfiles.contains(browser.bundleID),
           let executable = Bundle(url: appURL)?.executableURL {
            let process = Process()
            process.executableURL = executable
            process.arguments = [
                "--profile-directory=\(profile)",
                "--new-window",
                url.absoluteString,
            ]
            do {
                try process.run()
                return
            } catch {
                // Fall back to a plain open below.
            }
        }

        NSWorkspace.shared.open(
            [url],
            withApplicationAt: appURL,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    /// Chromium profiles, read from the browser's Local State file. Cached
    /// until the browser list is refreshed.
    func profiles(for bundleID: String) -> [BrowserProfile] {
        if let cached = profileCache[bundleID] {
            return cached
        }
        guard let url = Self.profileStateURL(for: bundleID),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let info = (root["profile"] as? [String: Any])?["info_cache"] as? [String: Any] else {
            profileCache[bundleID] = []
            return []
        }
        let profiles = info.compactMap { directory, value -> BrowserProfile? in
            guard let dictionary = value as? [String: Any] else { return nil }
            return BrowserProfile(
                directory: directory,
                name: dictionary["name"] as? String ?? directory
            )
        }.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        profileCache[bundleID] = profiles
        return profiles
    }

    private static func profileStateURL(for bundleID: String) -> URL? {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
        switch bundleID {
        case "com.google.Chrome":
            return base.appendingPathComponent("Google/Chrome/Local State")
        case "com.google.Chrome.beta":
            return base.appendingPathComponent("Google/Chrome Beta/Local State")
        case "com.google.Chrome.canary":
            return base.appendingPathComponent("Google/Chrome Canary/Local State")
        case "com.microsoft.edgemac":
            return base.appendingPathComponent("Microsoft Edge/Local State")
        case "com.brave.Browser":
            return base.appendingPathComponent("BraveSoftware/Brave-Browser/Local State")
        case "org.chromium.Chromium":
            return base.appendingPathComponent("Chromium/Local State")
        case "com.vivaldi.Vivaldi":
            return base.appendingPathComponent("Vivaldi/Local State")
        default:
            return nil
        }
    }

    private static let supportsProfiles: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.beta",
        "com.google.Chrome.canary",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "org.chromium.Chromium",
        "com.vivaldi.Vivaldi",
    ]
}
