import SwiftUI

struct EmojiSettingsView: View {
    @EnvironmentObject private var app: AppState
    @State private var sample = "Ship it :rocket: ::check::"

    private let examples = [
        ":smile:", ":rocket:", ":fire:", "::check::", "::::shrug::::",
    ]

    var body: some View {
        Form {
            Section {
                Toggle("Expand emoji shortcodes", isOn: $app.config.emoji.enabled)
                Toggle("Expand ::symbols::", isOn: $app.config.emoji.symbols)
            } footer: {
                Text("Type :smile: in any app to expand it. Also ::symbols:: and ::::ascii::::. Needs Accessibility and Input Monitoring.")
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

            Section("Examples") {
                ForEach(examples, id: \.self) { token in
                    LabeledContent(token) {
                        Text(
                            Core.expandEmoji(
                                token,
                                symbols: app.config.emoji.symbols,
                                gifs: app.config.emoji.gifs
                            )
                        )
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
