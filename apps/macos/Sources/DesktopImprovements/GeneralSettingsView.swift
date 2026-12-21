import AppKit
import SwiftUI

struct GeneralSettingsView: View {
    @EnvironmentObject private var app: AppState
    @State private var confirmReset = false

    private let repositoryURL = URL(
        string: "https://github.com/INFORMATION89/desktop-improvements"
    )

    private func statusText(_ text: String, ok: Bool) -> some View {
        Text(text)
            .foregroundStyle(ok ? Color.green : Color.orange)
    }

    var body: some View {
        Form {
            Section("Permissions") {
                LabeledContent("Engine") {
                    statusText(
                        app.focus.running ? "Running" : "Stopped",
                        ok: app.focus.running
                    )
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
                Button("Open diagnostics log") {
                    NSWorkspace.shared.activateFileViewerSelecting([Diagnostics.logURL])
                }
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: $app.config.login.launchAtLogin)
                LabeledContent("System status") {
                    Text(app.login.status.label)
                        .foregroundStyle(.secondary)
                }
                if app.login.status == .requiresApproval {
                    Button("Approve in Login Items…") {
                        app.login.openSystemSettings()
                    }
                }
                Button("Open Login Items settings") {
                    app.login.openSystemSettings()
                }
                Button("Reveal config in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        [URL(fileURLWithPath: app.configPath)]
                    )
                }
                if let error = app.login.lastError {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }

            Section("About") {
                LabeledContent("Version", value: Core.version)
                LabeledContent("Config", value: app.configPath)
                if let repositoryURL {
                    Link("Open the repository", destination: repositoryURL)
                }
                Button("Reset Settings…", role: .destructive) {
                    confirmReset = true
                }
                .confirmationDialog(
                    "Reset all settings to their defaults?",
                    isPresented: $confirmReset,
                    titleVisibility: .visible
                ) {
                    Button("Reset", role: .destructive) {
                        app.resetSettings()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This replaces the config file, including saved wallpaper collections.")
                }
                if let error = app.configError {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
                Text("An integration inspired by Browserino, Mojito and AutoRaise. Licensed GPL-3.0.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            app.login.refresh()
            app.focus.refreshPermissions()
        }
    }
}
