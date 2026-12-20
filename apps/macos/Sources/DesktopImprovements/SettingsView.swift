import AppKit
import SwiftUI

struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable, Hashable {
        case general
        case focus
        case browsers
        case emoji
        case layout
        case wallpaper

        var id: String { rawValue }

        var title: String {
            switch self {
            case .focus: return "Focus"
            case .browsers: return "Browsers"
            case .emoji: return "Emoji"
            case .general: return "General"
            case .layout: return "Layout"
            case .wallpaper: return "Wallpaper"
            }
        }
    }

    @EnvironmentObject private var app: AppState
    @State private var selection: Pane = .focus
    @AppStorage("settings.selectedPane") private var storedPane = Pane.focus.rawValue

    var body: some View {
        detail
            .frame(minWidth: 560, minHeight: 420)
            .toolbar {
                // HIG: a settings window uses a noncustomizable toolbar whose
                // active item always indicates the visible pane.
                ToolbarItem(placement: .principal) {
                    Picker("Settings pane", selection: $selection) {
                        ForEach(Pane.allCases) { pane in
                            Text(pane.title).tag(pane)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .onChange(of: app.config) { _, _ in
                app.apply()
            }
            .onChange(of: selection) { _, newValue in
                storedPane = newValue.rawValue
            }
            .onAppear {
                selection = Pane(rawValue: storedPane) ?? .focus
            }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .focus: FocusSettingsView()
        case .browsers: BrowserSettingsView()
        case .emoji: EmojiSettingsView()
        case .general: GeneralSettingsView()
        case .layout: LayoutSettingsView()
        case .wallpaper: WallpaperSettingsView()
        }
    }
}
