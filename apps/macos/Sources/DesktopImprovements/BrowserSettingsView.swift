import SwiftUI

struct BrowserSettingsView: View {
    @EnvironmentObject private var app: AppState
    @State private var testURL = "https://github.com"

    var body: some View {
        Form {
            Section {
                Toggle("Enable browser routing", isOn: $app.config.browser.enabled)
                Picker(
                    "Default browser",
                    selection: Binding(
                        get: { app.config.browser.defaultBrowser ?? "" },
                        set: { app.config.browser.defaultBrowser = $0.isEmpty ? nil : $0 }
                    )
                ) {
                    Text("System default").tag("")
                    ForEach(app.browser.browsers) { browser in
                        Text(browser.name).tag(browser.bundleID)
                    }
                }
            } footer: {
                Text("Used when no rule matches.")
            }

            Section {
                ForEach($app.config.browser.rules) { $rule in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            TextField("github.com", text: $rule.pattern)
                            Picker("Browser", selection: $rule.browser) {
                                ForEach(app.browser.browsers) { browser in
                                    Text(browser.name).tag(browser.bundleID)
                                }
                                if !rule.browser.isEmpty,
                                   !app.browser.browsers.contains(where: { $0.bundleID == rule.browser }) {
                                    Text(rule.browser).tag(rule.browser)
                                }
                            }
                            .labelsHidden()
                            Button(role: .destructive) {
                                app.config.browser.rules.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove rule")
                        }
                        TextField(
                            "Profile (optional, e.g. Default or Profile 1)",
                            text: Binding(
                                get: { $rule.wrappedValue.profile ?? "" },
                                set: { $rule.wrappedValue.profile = $0.isEmpty ? nil : $0 }
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }

                HStack {
                    Button("Add rule") {
                        app.config.browser.rules.append(
                            BrowserRuleSettings(
                                pattern: "",
                                browser: app.browser.browsers.first?.bundleID ?? ""
                            )
                        )
                    }
                    Button("Reload browsers") {
                        app.browser.refresh()
                    }
                }
            } header: {
                Text("Rules")
            } footer: {
                Text("First match wins. Patterns match the full URL or its host, with * and ? wildcards. Profiles are passed as --profile-directory to Chromium browsers.")
            }

            Section("Test a URL") {
                HStack {
                    TextField("https://example.com", text: $testURL)
                    Button("Open") {
                        if let url = URL(string: testURL) {
                            app.browser.open(url: url, settings: app.config.browser)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}
