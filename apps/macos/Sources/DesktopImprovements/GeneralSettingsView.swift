import SwiftUI

struct GeneralSettingsView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at login", isOn: $app.config.login.launchAtLogin)
                HStack {
                    Text("System status")
                    Spacer()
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
                if let error = app.login.lastError {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }

            Section("About") {
                LabeledContent("Version", value: Core.version)
                LabeledContent("Config", value: app.configPath)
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
        }
    }
}
