import AppKit
import Foundation

// Mirrors `di_core::config::Config`. JSON goes through snake_case conversion,
// so `delayMs` maps to `delay_ms` on the Rust side.

struct AppConfig: Codable, Equatable {
    var focus = FocusSettings()
    var browser = BrowserSettings()
    var emoji = EmojiSettings()
    var login = LoginSettings()
    var window = WindowSettings()
    var wallpaper = WallpaperSettings()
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
    var silentFocus = false
}

struct BrowserSettings: Codable, Equatable {
    var enabled = true
    var defaultBrowser: String? = nil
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

enum WallpaperSwitch: String, Codable, CaseIterable, Identifiable {
    case appearance
    case time
    case solar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "Appearance"
        case .time: return "Time of day"
        case .solar: return "Sunrise and sunset"
        }
    }
}

enum WallpaperScaling: String, Codable, CaseIterable, Identifiable {
    case fill
    case fit
    case stretch
    case center

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fill: return "Fill"
        case .fit: return "Fit"
        case .stretch: return "Stretch"
        case .center: return "Center"
        }
    }

    var imageScaling: NSImageScaling {
        switch self {
        case .fill, .fit: return .scaleProportionallyUpOrDown
        case .stretch: return .scaleAxesIndependently
        case .center: return .scaleNone
        }
    }

    var allowsClipping: Bool {
        self == .fill
    }
}

/// Mirrors `di_core::config::WallpaperConfig`.
struct WallpaperSettings: Codable, Equatable {
    var enabled = false
    var light = ""
    var dark = ""
    var switchBy: WallpaperSwitch = .appearance
    var dayStartMinutes: UInt32 = 7 * 60
    var nightStartMinutes: UInt32 = 19 * 60
    var latitude = 0.0
    var longitude = 0.0
    var rotateMinutes: UInt32 = 0
    var imageScaling: WallpaperScaling = .fill
    var exclude: [String] = []
    var minPixels: UInt32 = 0
    var pauseOnFullscreen = true
    var pauseOnLowBattery = true
    var lowBatteryPercent: UInt32 = 20
    var collections: [WallpaperCollection] = []
    var perDisplay = false
    var displays: [DisplaySettings] = []
}

/// Mirrors `di_core::config::DisplayWallpaper`.
struct DisplaySettings: Codable, Equatable, Identifiable {
    var name: String
    var light = ""
    var dark = ""
    var scaling: WallpaperScaling?

    var id: String { name }
}

/// Mirrors `di_core::config::WallpaperCollection`.
struct WallpaperCollection: Codable, Equatable, Identifiable {
    var name: String
    var light: String
    var dark: String
    var switchBy: WallpaperSwitch
    var dayStartMinutes: UInt32
    var nightStartMinutes: UInt32
    var rotateMinutes: UInt32
    var imageScaling: WallpaperScaling
    var exclude: [String]
    var minPixels: UInt32

    var id: String { name }

    init(name: String, from config: WallpaperSettings) {
        self.name = name
        light = config.light
        dark = config.dark
        switchBy = config.switchBy
        dayStartMinutes = config.dayStartMinutes
        nightStartMinutes = config.nightStartMinutes
        rotateMinutes = config.rotateMinutes
        imageScaling = config.imageScaling
        exclude = config.exclude
        minPixels = config.minPixels
    }

    /// Restore this snapshot. `enabled` and `collections` stay as they are.
    func apply(to config: inout WallpaperSettings) {
        config.light = light
        config.dark = dark
        config.switchBy = switchBy
        config.dayStartMinutes = dayStartMinutes
        config.nightStartMinutes = nightStartMinutes
        config.rotateMinutes = rotateMinutes
        config.imageScaling = imageScaling
        config.exclude = exclude
        config.minPixels = minPixels
    }
}
