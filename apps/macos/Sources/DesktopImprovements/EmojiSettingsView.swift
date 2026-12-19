import SwiftUI

struct EmojiSettingsView: View {
    @EnvironmentObject private var app: AppState
    @State private var sample = "Ship it :rocket: ::check::"

    var body: some View {
        Form {
            Section {
                Toggle("Expand emoji shortcodes", isOn: $app.config.emoji.enabled)
                Toggle("Expand ::symbols::", isOn: $app.config.emoji.symbols)
                Toggle("Expand :::gifs::: (needs assets)", isOn: $app.config.emoji.gifs)
            } footer: {
                Text("Type :smile: in any app to expand it. Also ::symbols::, :::gifs::: and ::::ascii::::. Needs Accessibility and Input Monitoring.")
            }

            Section("Try it") {
                TextField("Text", text: $sample)
                Text(
                    Core.expandEmoji(
                        sample,
                        symbols: app.config.emoji.symbols,
                        gifs: app.config.emoji.gifs
                    )
                )
                .textSelection(.enabled)
                .font(.title3)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}
