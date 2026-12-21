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
    private var profileCache: [String: [BrowserProfile]] = [:]

    init() {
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

        // Chromium browsers accept a profile directory on the command line.
        // NSWorkspace cannot pass arguments, so launch the executable directly
        // and let the running browser instance handle it.
        if let profile = target.profile,
           !profile.isEmpty,
           Self.supportsProfiles.contains(bundleID),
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
