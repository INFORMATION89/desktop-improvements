import SwiftUI

struct BrowserSettingsView: View {
    @EnvironmentObject private var app: AppState
    @State private var testURL = "https://github.com"

    private var matchedTarget: BrowserTarget? {
        guard let url = URL(string: testURL) else { return nil }
        return Core.routeBrowser(
            url: url.absoluteString,
            rules: app.config.browser.rules,
            defaultBrowser: app.config.browser.defaultBrowser
        )
    }

    private func browserName(for target: BrowserTarget) -> String {
        guard let bundleID = target.bundleId else { return target.browser }
        return app.browser.browsers.first { $0.bundleID == bundleID }?.name
            ?? target.browser
    }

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
                    VStack(alignment: .leading, spacing: Metrics.spacingS) {
                        HStack {
                            TextField("github.com", text: $rule.pattern)
                            TextField("Bundle id or app path", text: $rule.browser)
                            Menu {
                                ForEach(app.browser.browsers) { browser in
                                    Button(browser.name) {
                                        $rule.wrappedValue.browser = browser.bundleID
                                    }
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                            .accessibilityLabel("Choose browser")
                            Button(role: .destructive) {
                                app.config.browser.rules.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove rule")
                        }

                        if app.browser.profiles(for: rule.browser).isEmpty {
                            TextField(
                                "Profile (optional, e.g. Default or Profile 1)",
                                text: Binding(
                                    get: { $rule.wrappedValue.profile ?? "" },
                                    set: { $rule.wrappedValue.profile = $0.isEmpty ? nil : $0 }
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        } else {
                            Picker(
                                "Profile",
                                selection: Binding(
                                    get: { $rule.wrappedValue.profile ?? "" },
                                    set: { $rule.wrappedValue.profile = $0.isEmpty ? nil : $0 }
                                )
                            ) {
                                Text("No profile").tag("")
                                ForEach(app.browser.profiles(for: rule.browser)) { profile in
                                    Text("\(profile.name) (\(profile.directory))")
                                        .tag(profile.directory)
                                }
                            }
                            .font(.caption)
                        }
                    }
                    .padding(.vertical, Metrics.spacingXS)
                }

                if app.config.browser.rules.isEmpty {
                    Text("No rules yet. Add one to send a site to a specific browser.")
                        .foregroundStyle(.secondary)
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
                    TextField("URL", text: $testURL)
                        .labelsHidden()
                    Button("Open") {
                        if let url = URL(string: testURL) {
                            app.browser.open(url: url, settings: app.config.browser)
                        }
                    }
                }
                if let target = matchedTarget {
                    Label(
                        "Opens in \(browserName(for: target))",
                        systemImage: "arrow.up.forward.app"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Label(
                        "Opens in the system default browser",
                        systemImage: "safari"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}
