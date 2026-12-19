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
            }

            Section("Rules (first match wins)") {
                ForEach($app.config.browser.rules) { $rule in
                    HStack {
                        TextField("github.com", text: $rule.pattern)
                            .textFieldStyle(.roundedBorder)
                        Picker("", selection: $rule.browser) {
                            ForEach(app.browser.browsers) { browser in
                                Text(browser.name).tag(browser.bundleID)
                            }
                            if !rule.browser.isEmpty,
                               !app.browser.browsers.contains(where: { $0.bundleID == rule.browser }) {
                                Text(rule.browser).tag(rule.browser)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                        Button(role: .destructive) {
                            app.config.browser.rules.removeAll { $0.id == rule.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button("Add rule") {
                    app.config.browser.rules.append(
                        BrowserRuleSettings(
                            pattern: "",
                            browser: app.browser.browsers.first?.bundleID ?? ""
                        )
                    )
                }
                Button("Reload installed browsers") {
                    app.browser.refresh()
                }
            }

            Section("Test a URL") {
                HStack {
                    TextField("https://example.com", text: $testURL)
                        .textFieldStyle(.roundedBorder)
                    Button("Open") {
                        if let url = URL(string: testURL) {
                            app.browser.open(url: url, settings: app.config.browser)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
