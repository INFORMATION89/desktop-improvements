import SwiftUI

struct LayoutSettingsView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        Form {
            Section {
                Toggle("Keep windows tidy", isOn: $app.config.window.enabled)
                Toggle("Keep windows on screen", isOn: $app.config.window.keepOnScreen)
                    .disabled(!app.config.window.enabled)
                Toggle(
                    "Keep maximized windows maximized",
                    isOn: $app.config.window.preserveMaximized
                )
                .disabled(!app.config.window.enabled)
            } header: {
                Text("Window Keeper")
            } footer: {
                Text("Only makes small corrections. An intentional resize or move is kept. Requires Accessibility.")
            }

            Section {
                presetPicker(
                    "Snap-back threshold",
                    keyPath: \.driftTolerance,
                    presets: [4, 8, 16]
                )
                presetPicker(
                    "Intentional resize",
                    keyPath: \.intentionalThreshold,
                    presets: [16, 24, 48]
                )
                LabeledContent("Edge margin") {
                    Stepper(value: margin, in: 0...64) {
                        Text("\(Int(app.config.window.edgeMargin)) pt")
                            .monospacedDigit()
                    }
                }
            } header: {
                Text("Tolerance")
            } footer: {
                Text("A maximized window snaps back when it drifts less than the snap-back threshold. A larger change counts as intentional. The Edge margin follows the system \"Tiled windows have margins\" setting.")
            }

            Section {
                presetPicker("Gap", keyPath: \.gap, presets: [0, 8, 16])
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

    private var margin: Binding<Int> {
        Binding(
            get: { Int(app.config.window.edgeMargin) },
            set: { app.config.window.edgeMargin = Double($0) }
        )
    }

    private func presetPicker(
        _ title: String,
        keyPath: WritableKeyPath<WindowSettings, Double>,
        presets: [Double]
    ) -> some View {
        LabeledContent(title) {
            Picker(title, selection: presetBinding(keyPath, presets: presets)) {
                ForEach(presets, id: \.self) { value in
                    Text("\(Int(value)) pt").tag(value)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    /// Map a stored value onto the nearest of three presets.
    private func presetBinding(
        _ keyPath: WritableKeyPath<WindowSettings, Double>,
        presets: [Double]
    ) -> Binding<Double> {
        Binding(
            get: {
                let current = app.config.window[keyPath: keyPath]
                return presets.min {
                    abs($0 - current) < abs($1 - current)
                } ?? presets[0]
            },
            set: { app.config.window[keyPath: keyPath] = $0 }
        )
    }
}
