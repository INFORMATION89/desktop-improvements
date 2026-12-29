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

    private var ignoreTitles: Binding<String> {
        Binding(
            get: { app.config.focus.ignoreTitles.joined(separator: "\n") },
            set: { value in
                app.config.focus.ignoreTitles = value
                    .split(separator: "\n")
                    .map(String.init)
                    .filter { !$0.isEmpty }
            }
        )
    }

    private var raiseAllWindows: Binding<Bool> {
        Binding(
            get: { app.config.focus.raiseWindow },
            set: { enabled in
                app.config.focus.raiseWindow = enabled
                if enabled {
                    app.config.focus.silentFocus = false
                }
            }
        )
    }

    private var silentFocus: Binding<Bool> {
        Binding(
            get: { app.config.focus.silentFocus },
            set: { enabled in
                app.config.focus.silentFocus = enabled
                if enabled {
                    app.config.focus.raiseWindow = false
                }
            }
        )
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
                LabeledContent("Settle time") {
                    HStack {
                        Slider(value: settle, in: 0...100)
                        Text("\(app.config.focus.settleMs) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(app.config.focus.clickToFocus)
                LabeledContent("Extra delay") {
                    HStack {
                        Slider(value: delay, in: 0...300)
                        Text("\(app.config.focus.delayMs) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(app.config.focus.clickToFocus)
                LabeledContent("Cooldown") {
                    HStack {
                        Slider(value: cooldown, in: 0...1000)
                        Text("\(app.config.focus.cooldownMs) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Require the pointer to stop", isOn: $app.config.focus.requireMouseStop)
                    .disabled(app.config.focus.clickToFocus)
            } header: {
                Text("Timing")
            } footer: {
                Text(
                    app.config.focus.clickToFocus
                        ? "Timing applies to hover mode. Click-to-focus activates the window you click."
                        : "The engine is event-driven, so these are real delays, not a polling interval."
                )
            }

            Section {
                Toggle("Focus follows mouse", isOn: $app.config.focus.enabled)
                Toggle("Bring the hovered window forward", isOn: $app.config.focus.focusWindow)
                    .disabled(!app.config.focus.enabled)
                Toggle("Bring all of the app's windows forward", isOn: raiseAllWindows)
                    .disabled(!app.config.focus.enabled)
                Toggle("Focus without raising (experimental)", isOn: silentFocus)
                    .disabled(
                        !app.config.focus.enabled
                            || !app.config.focus.focusWindow
                            || !silentFocusAvailable
                    )
                Toggle("Focus on click instead of hover", isOn: $app.config.focus.clickToFocus)
                    .disabled(!app.config.focus.enabled)
            } header: {
                Text("Behaviour")
            } footer: {
                if silentFocusAvailable {
                    Text("Bringing a window forward activates its app. Focus without raising is experimental, uses undocumented macOS calls, needs \"Bring the hovered window forward\" on, and falls back to raising the window.")
                } else {
                    Text("Bringing a window forward activates its app. Focus without raising is unavailable on this macOS version.")
                }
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
                AppAllowList(bundleIDs: $app.config.focus.ignoreApps)
            } header: {
                Text("Ignored apps")
            } footer: {
                Text("These apps never get raised or focused.")
            }

            Section {
                TextField("One per line", text: ignoreTitles, axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("Ignored window titles")
            } footer: {
                Text("Applied to the title of the window under the pointer.")
            }

            Section {
                AppAllowList(bundleIDs: $app.config.focus.stayFocusedBundleIds)
            } header: {
                Text("Keep focus in these apps")
            } footer: {
                Text("These apps keep focus even while another window is hovered.")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            app.focus.refreshPermissions()
            if app.config.focus.enabled {
                app.focus.start()
            }
        }
    }
}
