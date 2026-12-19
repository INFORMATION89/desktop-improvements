import SwiftUI

struct FocusSettingsView: View {
    @EnvironmentObject private var app: AppState

    private var settle: Binding<Double> {
        Binding(
            get: { Double(app.config.focus.settleMs) },
            set: { app.config.focus.settleMs = UInt64($0.rounded()) }
        )
    }

    private var delay: Binding<Double> {
        Binding(
            get: { Double(app.config.focus.delayMs) },
            set: { app.config.focus.delayMs = UInt64($0.rounded()) }
        )
    }

    private var cooldown: Binding<Double> {
        Binding(
            get: { Double(app.config.focus.cooldownMs) },
            set: { app.config.focus.cooldownMs = UInt64($0.rounded()) }
        )
    }

    private func lines(
        _ keyPath: WritableKeyPath<FocusSettings, [String]>
    ) -> Binding<String> {
        Binding(
            get: {
                app.config.focus[keyPath: keyPath].joined(separator: "\n")
            },
            set: { value in
                app.config.focus[keyPath: keyPath] = value
                    .split(separator: "\n")
                    .map(String.init)
                    .filter { !$0.isEmpty }
            }
        )
    }

    private func statusText(_ text: String, ok: Bool) -> some View {
        Text(text)
            .foregroundStyle(ok ? Color.green : Color.orange)
    }

    private var warpEnabled: Binding<Bool> {
        Binding(
            get: { app.config.focus.warpX > 0 || app.config.focus.warpY > 0 },
            set: { enabled in
                app.config.focus.warpX = enabled ? 0.5 : 0
                app.config.focus.warpY = enabled ? 0.5 : 0
            }
        )
    }

    private func warpAxis(
        _ keyPath: WritableKeyPath<FocusSettings, Double>
    ) -> Binding<Double> {
        Binding(
            get: { app.config.focus[keyPath: keyPath] },
            set: { app.config.focus[keyPath: keyPath] = ($0 * 20).rounded() / 20 }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle("Focus follows mouse", isOn: $app.config.focus.enabled)
            } footer: {
                Text("Hover a window to bring it to the front.")
            }

            Section("Permissions") {
                LabeledContent("Engine") {
                    statusText(app.focus.running ? "Running" : "Stopped", ok: app.focus.running)
                }
                LabeledContent("Accessibility") {
                    statusText(
                        app.focus.trusted ? "Granted" : "Not granted",
                        ok: app.focus.trusted
                    )
                }
                LabeledContent("Input Monitoring") {
                    statusText(
                        app.focus.inputMonitoring ? "Granted" : "Not granted",
                        ok: app.focus.inputMonitoring
                    )
                }
                LabeledContent("Activations") {
                    Text("\(app.focus.activations)")
                        .monospacedDigit()
                }

                if let error = app.focus.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack {
                    if !app.focus.trusted {
                        Button("Grant Accessibility…") {
                            app.focus.requestAccessibility()
                        }
                    }
                    if !app.focus.inputMonitoring {
                        Button("Grant Input Monitoring…") {
                            app.focus.requestInputMonitoring()
                        }
                    }
                    Button("Refresh") {
                        app.focus.refreshPermissions()
                    }
                }
            }

            Section {
                LabeledContent("Settle time") {
                    HStack {
                        Slider(value: settle, in: 0...100)
                        Text("\(app.config.focus.settleMs) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Extra delay") {
                    HStack {
                        Slider(value: delay, in: 0...300)
                        Text("\(app.config.focus.delayMs) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Cooldown") {
                    HStack {
                        Slider(value: cooldown, in: 0...1000)
                        Text("\(app.config.focus.cooldownMs) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Require the pointer to stop", isOn: $app.config.focus.requireMouseStop)
            } header: {
                Text("Timing")
            } footer: {
                Text("The engine is event-driven, so these are real delays, not a polling interval.")
            }

            Section {
                Toggle("Raise the hovered window", isOn: $app.config.focus.raiseWindow)
                Toggle("Focus the hovered window", isOn: $app.config.focus.focusWindow)
                Toggle("Focus on click instead of hover", isOn: $app.config.focus.clickToFocus)
            } header: {
                Text("Behaviour")
            } footer: {
                Text("Focusing a window also brings it forward on macOS. Click-to-focus only activates the window you click.")
            }

            Section {
                Toggle("Warp the pointer into the focused window", isOn: warpEnabled)
                if warpEnabled.wrappedValue {
                    LabeledContent("Horizontal") {
                        HStack {
                            Slider(value: warpAxis(\.warpX), in: 0...1)
                            Text("\(app.config.focus.warpX, specifier: "%.2f")")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Vertical") {
                        HStack {
                            Slider(value: warpAxis(\.warpY), in: 0...1)
                            Text("\(app.config.focus.warpY, specifier: "%.2f")")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Pointer warp")
            } footer: {
                Text("0 keeps the pointer at the left or top edge, 1 at the right or bottom edge.")
            }

            Section {
                TextField("One per line", text: lines(\.ignoreApps), axis: .vertical)
                    .lineLimit(3...6)
            } header: {
                Text("Ignored apps")
            } footer: {
                Text("Bundle ids, app names or window titles. Globs such as com.apple.* are supported.")
            }

            Section {
                TextField("One per line", text: lines(\.ignoreTitles), axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("Ignored window titles")
            } footer: {
                Text("Applied to the title of the window under the pointer.")
            }

            Section {
                TextField("One per line", text: lines(\.stayFocusedBundleIds), axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("Keep focus in these apps")
            } footer: {
                Text("These apps keep focus even while another window is hovered.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear {
            app.focus.refreshPermissions()
            if app.config.focus.enabled {
                app.focus.start()
            }
        }
    }
}
