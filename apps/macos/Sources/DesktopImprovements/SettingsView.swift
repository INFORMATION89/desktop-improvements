import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject var selection: SettingsSelection

    var body: some View {
        content(for: selection.pane)
            .frame(minWidth: Metrics.contentMinWidth, minHeight: Metrics.contentMinHeight)
            .onChange(of: app.config) { _, _ in
                app.apply()
            }
    }

    @ViewBuilder
    private func content(for pane: SettingsPane) -> some View {
        switch pane {
        case .focus: FocusSettingsView()
        case .browsers: BrowserSettingsView()
        case .emoji: EmojiSettingsView()
        case .general: GeneralSettingsView()
        case .layout: LayoutSettingsView()
        case .wallpaper: WallpaperSettingsView()
        }
    }
}
