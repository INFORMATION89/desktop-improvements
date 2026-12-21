import Combine
import Foundation

enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case browsers
    case emoji
    case focus
    case layout
    case wallpaper

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .focus: return "Focus"
        case .browsers: return "Browsers"
        case .emoji: return "Emoji"
        case .layout: return "Layout"
        case .wallpaper: return "Wallpaper"
        }
    }
}

/// Shared selection between the title-bar toolbar and the Settings content.
@MainActor
final class SettingsSelection: ObservableObject {
    @Published var pane: SettingsPane {
        didSet {
            UserDefaults.standard.set(pane.rawValue, forKey: "settings.selectedPane")
        }
    }

    init() {
        let stored = UserDefaults.standard.string(forKey: "settings.selectedPane")
        pane = SettingsPane(rawValue: stored ?? "") ?? .general
    }
}
