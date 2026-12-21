import AppKit
import Combine
import Foundation

@MainActor
final class AppState: ObservableObject {
    @Published var config = AppConfig()
    @Published var configPath = ""
    @Published var configError: String?

    let focus = FocusService()
    let login = LoginItemManager()
    let browser = BrowserService()
    let emoji = EmojiService()
    let windowKeeper = WindowKeeperService()
    let wallpaper = WallpaperService()

    private var cancellables = Set<AnyCancellable>()
    private var pendingPersist: DispatchWorkItem?
    /// Last wallpaper settings handed to the service, so unrelated toggles
    /// (like focus-follows-mouse) do not re-apply the picture.
    private var appliedWallpaper: WallpaperSettings?

    init() {
        configPath = Self.defaultConfigPath()
        load()
        focus.apply(settings: config.focus)
        focus.start()
        emoji.apply(settings: config.emoji)
        windowKeeper.apply(settings: config.window)
        wallpaper.apply(settings: config.wallpaper, force: false)
        appliedWallpaper = config.wallpaper
        // Self-heal the login item on every launch, even if the user never
        // opens settings.
        login.reconcile(desired: config.login.launchAtLogin)

        // Re-publish changes from the child services so views observing
        // AppState update when permissions or engine state change.
        focus.objectWillChange
            .merge(
                with: emoji.objectWillChange,
                login.objectWillChange,
                browser.objectWillChange,
                windowKeeper.objectWillChange,
                wallpaper.objectWillChange
            )
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        // A slider drag changes the config many times per second; persist the
        // latest value once it settles, and flush on quit.
        NotificationCenter.default
            .publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                self?.persistNow()
            }
            .store(in: &cancellables)

        AppRouter.shared.app = self
    }

    private static func defaultConfigPath() -> String {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser

        return base
            .appendingPathComponent("DesktopImprovements/config.toml")
            .path
    }

    func load() {
        let result = Core.loadConfig(path: configPath)
        if let loaded = result.config {
            config = loaded
            configError = nil
            if seedSystemMarginIfNeeded() {
                _ = Core.saveConfig(config, path: configPath)
            }
        } else {
            configError = result.error
        }
    }

    /// Earlier builds defaulted the margin to 0, which silently disabled the
    /// gap even though macOS has "Tiled windows have margins" enabled. Seed
    /// the standard 8 pt once; the Layout slider can still change it.
    private func seedSystemMarginIfNeeded() -> Bool {
        let key = "WindowEdgeMarginSeeded"
        guard !UserDefaults.standard.bool(forKey: key) else { return false }
        UserDefaults.standard.set(true, forKey: key)
        guard config.window.edgeMargin == 0 else { return false }
        config.window.edgeMargin = 8
        return true
    }

    func apply() {        // Live services see every change immediately …
        focus.apply(settings: config.focus)
        emoji.apply(settings: config.emoji)
        windowKeeper.apply(settings: config.window)
        if config.wallpaper != appliedWallpaper {
            appliedWallpaper = config.wallpaper
            wallpaper.apply(settings: config.wallpaper)
        }
        // … but disk writes and login-item reconciliation are debounced.
        pendingPersist?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.persistNow()
        }
        pendingPersist = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300), execute: work)
    }

    func rememberBrowser(_ browser: InstalledBrowser, for host: String) {
        let rule = BrowserRuleSettings(
            pattern: host,
            browser: browser.bundleID,
            profile: nil
        )
        if let index = config.browser.rules.firstIndex(where: { $0.pattern == host }) {
            config.browser.rules[index] = rule
        } else {
            config.browser.rules.append(rule)
        }
        apply()
    }

    func resetSettings() {
        config = AppConfig()
        apply()
        persistNow()
    }

    private func persistNow() {
        pendingPersist?.cancel()
        pendingPersist = nil
        if let error = Core.saveConfig(config, path: configPath) {
            configError = error
        } else {
            configError = nil
        }
        login.reconcile(desired: config.login.launchAtLogin)
    }
}
