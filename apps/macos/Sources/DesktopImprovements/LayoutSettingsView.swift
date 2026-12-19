import SwiftUI

struct LayoutSettingsView: View {
    @EnvironmentObject private var app: AppState

    private var drift: Binding<Double> {
        Binding(
            get: { app.config.window.driftTolerance },
            set: { app.config.window.driftTolerance = $0.rounded() }
        )
    }

    private var intentional: Binding<Double> {
        Binding(
            get: { app.config.window.intentionalThreshold },
            set: { app.config.window.intentionalThreshold = $0.rounded() }
        )
    }

    private var margin: Binding<Double> {
        Binding(
            get: { app.config.window.edgeMargin },
            set: { app.config.window.edgeMargin = $0.rounded() }
        )
    }

    private var gap: Binding<Double> {
        Binding(
            get: { app.config.window.gap },
            set: { app.config.window.gap = $0.rounded() }
        )
    }

    private var centerCursor: Binding<Bool> {
        Binding(
            get: { app.config.focus.warpX == 0.5 && app.config.focus.warpY == 0.5 },
            set: { enabled in
                app.config.focus.warpX = enabled ? 0.5 : 0
                app.config.focus.warpY = enabled ? 0.5 : 0
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle("Keep windows tidy", isOn: $app.config.window.enabled)
                Toggle("Keep windows on screen", isOn: $app.config.window.keepOnScreen)
                Toggle(
                    "Keep maximized windows maximized",
                    isOn: $app.config.window.preserveMaximized
                )
                Toggle("Center the cursor on focus", isOn: centerCursor)
            } header: {
                Text("Window Keeper")
            } footer: {
                Text("Only makes small corrections. An intentional resize or move is kept. Requires Accessibility.")
            }

            Section {
                LabeledContent("Snap-back threshold") {
                    HStack {
                        Slider(value: drift, in: 2...30)
                        Text("\(Int(app.config.window.driftTolerance)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Intentional resize") {
                    HStack {
                        Slider(value: intentional, in: 10...80)
                        Text("\(Int(app.config.window.intentionalThreshold)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Edge margin") {
                    HStack {
                        Slider(value: margin, in: 0...32)
                        Text("\(Int(app.config.window.edgeMargin)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Tolerance")
            } footer: {
                Text("A maximized window snaps back when it drifts less than the snap-back threshold. A larger change counts as intentional. The Edge margin follows the system \"Tiled windows have margins\" setting.")
            }

            Section {
                LabeledContent("Gap") {
                    HStack {
                        Slider(value: gap, in: 0...32)
                        Text("\(Int(app.config.window.gap)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button("Arrange windows of the front app") {
                        app.windowKeeper.arrangeWindows()
                    }
                    Spacer()
                    Text("\(app.windowKeeper.corrections) corrections")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if let action = app.windowKeeper.lastAction {
                    Text(action)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Arrange")
            } footer: {
                Text("Lays the front app's windows out in a grid on the current screen.")
            }
        }
        .formStyle(.grouped)
    }
}
