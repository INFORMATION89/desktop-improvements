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
                presetSlider(
                    "Snap-back threshold",
                    keyPath: \.driftTolerance,
                    presets: [4, 8, 16],
                    labels: ["Strict", "Balanced", "Relaxed"],
                    explanation: "How far a maximized window may drift before it is pulled back. Strict corrects tiny drift; Relaxed allows more."
                )
                presetSlider(
                    "Intentional resize",
                    keyPath: \.intentionalThreshold,
                    presets: [16, 24, 48],
                    labels: ["Eager", "Balanced", "Patient"],
                    explanation: "Changes larger than this are treated as intentional and kept. Eager respects your resize sooner; Patient keeps windows maximized more stubbornly."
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
                Text("The Edge margin follows the system \"Tiled windows have margins\" setting.")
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

    private func presetSlider(
        _ title: String,
        keyPath: WritableKeyPath<WindowSettings, Double>,
        presets: [Double],
        labels: [String],
        explanation: String
    ) -> some View {
        let index = nearestIndex(app.config.window[keyPath: keyPath], presets: presets)
        return VStack(alignment: .leading, spacing: Metrics.spacingXS) {
            HStack {
                Text(title)
                Spacer()
                Text("\(labels[index]) · \(Int(presets[index])) pt")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: sliderBinding(keyPath, presets: presets),
                in: 0...Double(presets.count - 1),
                step: 1
            )
            Text(explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func presetPicker(
        _ title: String,
        keyPath: WritableKeyPath<WindowSettings, Double>,
        presets: [Double]
    ) -> some View {
        LabeledContent(title) {
            Picker(title, selection: sliderBinding(keyPath, presets: presets)) {
                ForEach(Array(presets.enumerated()), id: \.element) { _, value in
                    Text("\(Int(value)) pt").tag(Double(presets.firstIndex(of: value) ?? 0))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func sliderBinding(
        _ keyPath: WritableKeyPath<WindowSettings, Double>,
        presets: [Double]
    ) -> Binding<Double> {
        Binding(
            get: {
                Double(
                    nearestIndex(
                        app.config.window[keyPath: keyPath],
                        presets: presets
                    )
                )
            },
            set: { newIndex in
                let index = min(
                    max(0, Int(newIndex.rounded())),
                    presets.count - 1
                )
                app.config.window[keyPath: keyPath] = presets[index]
            }
        )
    }

    private func nearestIndex(_ value: Double, presets: [Double]) -> Int {
        presets.enumerated()
            .min { abs($0.element - value) < abs($1.element - value) }?
            .offset ?? 0
    }
}
