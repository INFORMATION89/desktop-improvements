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

    private var cancellables = Set<AnyCancellable>()

    init() {
        configPath = Self.defaultConfigPath()
        load()
        focus.apply(settings: config.focus)
        focus.start()
        emoji.apply(settings: config.emoji)
        // Self-heal the login item on every launch, even if the user never
        // opens settings.
        login.reconcile(desired: config.login.launchAtLogin)

        // Re-publish changes from the child services so views observing
        // AppState update when permissions or engine state change.
        focus.objectWillChange
            .merge(
                with: emoji.objectWillChange,
                login.objectWillChange,
                browser.objectWillChange
            )
            .sink { [weak self] _ in
                self?.objectWillChange.send()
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
        if let error = Core.saveConfig(config, path: configPath) {
            configError = error
        } else {
            configError = nil
        }
        focus.apply(settings: config.focus)
        emoji.apply(settings: config.emoji)
        login.reconcile(desired: config.login.launchAtLogin)
    }
}
