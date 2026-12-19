import Foundation

// Mirrors `di_core::config::Config`. JSON goes through snake_case conversion,
// so `delayMs` maps to `delay_ms` on the Rust side.

struct AppConfig: Codable, Equatable {
    var focus = FocusSettings()
    var browser = BrowserSettings()
    var emoji = EmojiSettings()
    var login = LoginSettings()
    var window = WindowSettings()
}

struct FocusSettings: Codable, Equatable {
    var enabled = true
    var delayMs: UInt64 = 0
    var settleMs: UInt64 = 16
    var cooldownMs: UInt64 = 120
    var requireMouseStop = true
    var clickToFocus = false
    var mouseDelta = 0.0
    var ignoreApps: [String] = []
    var ignoreTitles: [String] = []
    var stayFocusedBundleIds: [String] = []
    var warpX = 0.0
    var warpY = 0.0
    var raiseWindow = true
    var focusWindow = true
}

struct BrowserSettings: Codable, Equatable {
    var enabled = true
    var defaultBrowser: String? = nil
    var showPicker = true
    var rules: [BrowserRuleSettings] = []
}

struct BrowserRuleSettings: Codable, Equatable, Identifiable {
    var pattern = ""
    var browser = ""
    var profile: String? = nil

    var id: String { "\(pattern)|\(browser)|\(profile ?? "")" }
}

struct EmojiSettings: Codable, Equatable {
    var enabled = true
    var symbols = true
    var gifs = false
}

struct LoginSettings: Codable, Equatable {
    var launchAtLogin = false
}

/// Mirrors `di_core::config::WindowConfig` (macOS Window Keeper).
struct WindowSettings: Codable, Equatable {
    var enabled = false
    var keepOnScreen = true
    var preserveMaximized = true
    var driftTolerance = 8.0
    var intentionalThreshold = 24.0
    var edgeMargin = 8.0
    var gap = 8.0
}
