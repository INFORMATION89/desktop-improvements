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

    private var cancellables = Set<AnyCancellable>()
    private var pendingPersist: DispatchWorkItem?

    init() {
        configPath = Self.defaultConfigPath()
        load()
        focus.apply(settings: config.focus)
        focus.start()
        emoji.apply(settings: config.emoji)
        windowKeeper.apply(settings: config.window)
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
                windowKeeper.objectWillChange
            )
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: NSWorkspace.didTerminateApplicationNotification)
            .sink { [weak self] notification in
                guard let running = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      running.bundleIdentifier == "com.apple.systempreferences"
                else { return }
                self?.frontSettingsWindow()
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
        } else {
            configError = result.error
        }
    }

    func apply() {
        // Live services see every change immediately …
        focus.apply(settings: config.focus)
        emoji.apply(settings: config.emoji)
        windowKeeper.apply(settings: config.window)
        // … but disk writes and login-item reconciliation are debounced.
        pendingPersist?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.persistNow()
        }
        pendingPersist = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300), execute: work)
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

    /// When System Settings closes, the app that was frontmost before it may
    /// not be us. Explicitly bring our Settings window back if it exists.
    private func frontSettingsWindow() {
        let windows = NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }
        guard !windows.isEmpty else { return }
        NSApp.activate()
        windows.forEach { $0.makeKeyAndOrderFront(nil) }
    }
}
