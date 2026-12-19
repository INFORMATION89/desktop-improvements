import AppKit
import SwiftUI

struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable, Hashable {
        case focus
        case browsers
        case emoji
        case general

        var id: String { rawValue }

        var title: String {
            switch self {
            case .focus: return "Focus"
            case .browsers: return "Browsers"
            case .emoji: return "Emoji"
            case .general: return "General"
            }
        }

        var icon: String {
            switch self {
            case .focus: return "cursorarrow.motionlines"
            case .browsers: return "safari"
            case .emoji: return "face.smiling"
            case .general: return "gearshape"
            }
        }
    }

    @EnvironmentObject private var app: AppState
    @State private var selection: Pane? = .focus
    @AppStorage("settings.selectedPane") private var storedPane = Pane.focus.rawValue

    var body: some View {
        split
            .onChange(of: app.config) { _, _ in
                app.apply()
            }
            .onChange(of: selection) { _, newValue in
                if let newValue {
                    storedPane = newValue.rawValue
                }
            }
            .onAppear {
                selection = Pane(rawValue: storedPane) ?? .focus
                bringWindowsForward()
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: NSApplication.didBecomeActiveNotification
                )
            ) { _ in
                // Returning from System Settings should not leave our window
                // buried behind other apps.
                bringWindowsForward()
            }
    }

    @ViewBuilder
    private var split: some View {
        if #available(macOS 15.0, *) {
            layout.containerBackground(.ultraThinMaterial, for: .window)
        } else {
            layout.glassWindowBackground()
        }
    }

    private var layout: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(Pane.allCases) { pane in
                    Label(pane.title, systemImage: pane.icon)
                        .tag(pane)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
        } detail: {
            detail
                .frame(minWidth: 480, minHeight: 440)
        }
        .navigationTitle("Desktop Improvements")
    }

    @ViewBuilder
    private var detail: some View {
        switch selection ?? .focus {
        case .focus: FocusSettingsView()
        case .browsers: BrowserSettingsView()
        case .emoji: EmojiSettingsView()
        case .general: GeneralSettingsView()
        }
    }

    private func bringWindowsForward() {
        NSApp.activate()
        DispatchQueue.main.async {
            for window in NSApp.windows where window.isVisible && window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }
}
