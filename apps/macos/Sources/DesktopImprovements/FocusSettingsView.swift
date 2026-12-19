import SwiftUI

struct FocusSettingsView: View {
    @EnvironmentObject private var app: AppState

    private var settle: Binding<Double> {
        Binding(
            get: { Double(app.config.focus.settleMs) },
            set: { app.config.focus.settleMs = UInt64($0) }
        )
    }

    private var delay: Binding<Double> {
        Binding(
            get: { Double(app.config.focus.delayMs) },
            set: { app.config.focus.delayMs = UInt64($0) }
        )
    }

    private var cooldown: Binding<Double> {
        Binding(
            get: { Double(app.config.focus.cooldownMs) },
            set: { app.config.focus.cooldownMs = UInt64($0) }
        )
    }

    private var ignoreApps: Binding<String> {
        Binding(
            get: { app.config.focus.ignoreApps.joined(separator: "\n") },
            set: { value in
                app.config.focus.ignoreApps = value
                    .split(separator: "\n")
                    .map(String.init)
                    .filter { !$0.isEmpty }
            }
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

    private var stayFocused: Binding<String> {
        Binding(
            get: { app.config.focus.stayFocusedBundleIds.joined(separator: "\n") },
            set: { value in
                app.config.focus.stayFocusedBundleIds = value
                    .split(separator: "\n")
                    .map(String.init)
                    .filter { !$0.isEmpty }
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle("Focus follows mouse", isOn: $app.config.focus.enabled)

                HStack {
                    Text("Engine")
                    Spacer()
                    Text(app.focus.running ? "Running" : "Stopped")
                        .foregroundStyle(app.focus.running ? Color.green : Color.gray)
                }
                HStack {
                    Text("Accessibility")
                    Spacer()
                    Text(app.focus.trusted ? "Granted" : "Not granted")
                        .foregroundStyle(app.focus.trusted ? Color.green : Color.orange)
                }
                HStack {
                    Text("Input Monitoring")
                    Spacer()
                    Text(app.focus.inputMonitoring ? "Granted" : "Not granted")
                        .foregroundStyle(app.focus.inputMonitoring ? Color.green : Color.orange)
                }
                HStack {
                    Text("Activations")
                    Spacer()
                    Text("\(app.focus.activations)")
                        .monospacedDigit()
                }

                if let error = app.focus.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack {
                    Button("Grant Accessibility…") {
                        app.focus.requestAccessibility()
                    }
                    Button("Grant Input Monitoring…") {
                        app.focus.requestInputMonitoring()
                    }
                }
                Button("Refresh permissions") {
                    app.focus.refreshPermissions()
                }
            }

            Section("Timing") {
                LabeledContent("Settle time") {
                    HStack {
                        Slider(value: settle, in: 0...100, step: 1)
                        Text("\(app.config.focus.settleMs) ms")
                            .monospacedDigit()
                            .frame(width: 58, alignment: .trailing)
                    }
                }
                LabeledContent("Extra delay") {
                    HStack {
                        Slider(value: delay, in: 0...300, step: 5)
                        Text("\(app.config.focus.delayMs) ms")
                            .monospacedDigit()
                            .frame(width: 58, alignment: .trailing)
                    }
                }
                LabeledContent("Cooldown") {
                    HStack {
                        Slider(value: cooldown, in: 0...1000, step: 20)
                        Text("\(app.config.focus.cooldownMs) ms")
                            .monospacedDigit()
                            .frame(width: 58, alignment: .trailing)
                    }
                }
                Toggle("Require the pointer to stop", isOn: $app.config.focus.requireMouseStop)
            }

            Section("Behaviour") {
                Toggle("Raise the hovered window", isOn: $app.config.focus.raiseWindow)
                Toggle("Focus the hovered window", isOn: $app.config.focus.focusWindow)
            }

            Section("Ignore apps (one per line, globs allowed)") {
                TextEditor(text: ignoreApps)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 54)
            }

            Section("Ignore window titles") {
                TextEditor(text: ignoreTitles)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 42)
            }

            Section("Keep focus in these apps") {
                TextEditor(text: stayFocused)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 42)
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
