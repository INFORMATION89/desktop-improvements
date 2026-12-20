import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WallpaperSettingsView: View {
    @EnvironmentObject private var app: AppState

    private var rotateMinutes: Binding<Int> {
        Binding(
            get: { Int(app.config.wallpaper.rotateMinutes) },
            set: { app.config.wallpaper.rotateMinutes = UInt32(max(0, $0)) }
        )
    }

    private var rotationEnabled: Binding<Bool> {
        Binding(
            get: { app.config.wallpaper.rotateMinutes > 0 },
            set: { enabled in
                app.config.wallpaper.rotateMinutes = enabled ? 30 : 0
            }
        )
    }

    private var dayStart: Binding<Date> { timeBinding(\.dayStartMinutes) }
    private var nightStart: Binding<Date> { timeBinding(\.nightStartMinutes) }

    private func timeBinding(
        _ keyPath: WritableKeyPath<WallpaperSettings, UInt32>
    ) -> Binding<Date> {
        Binding(
            get: {
                let minutes = app.config.wallpaper[keyPath: keyPath]
                return Calendar.current.date(
                    bySettingHour: Int(minutes / 60),
                    minute: Int(minutes % 60),
                    second: 0,
                    of: Date()
                ) ?? Date()
            },
            set: { date in
                let components = Calendar.current.dateComponents(
                    [.hour, .minute], from: date
                )
                app.config.wallpaper[keyPath: keyPath] =
                    UInt32((components.hour ?? 0) * 60 + (components.minute ?? 0))
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle("Manage the wallpaper", isOn: $app.config.wallpaper.enabled)
            } footer: {
                Text("Sets the desktop picture on every screen and re-applies it when you change Space.")
            }

            Section {
                sourceRow("Light", keyPath: \.light)
                sourceRow("Dark", keyPath: \.dark)
            } header: {
                Text("Pictures")
            } footer: {
                Text("Choose one picture or a folder of pictures. If one side is empty, the other is used.")
            }

            Section {
                Picker("Switch by", selection: $app.config.wallpaper.switchBy) {
                    ForEach(WallpaperSwitch.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                if app.config.wallpaper.switchBy == .time {
                    DatePicker(
                        "Light from",
                        selection: dayStart,
                        displayedComponents: .hourAndMinute
                    )
                    DatePicker(
                        "Dark from",
                        selection: nightStart,
                        displayedComponents: .hourAndMinute
                    )
                }
            } header: {
                Text("Light and dark")
            } footer: {
                Text("Appearance follows the system theme. Time of day uses the two times above.")
            }

            Section {
                Toggle("Rotate folder images", isOn: rotationEnabled)
                if app.config.wallpaper.rotateMinutes > 0 {
                    Stepper(value: rotateMinutes, in: 5...1440, step: 5) {
                        Text("Every \(app.config.wallpaper.rotateMinutes) minutes")
                    }
                    Toggle(
                        "Spread out instead of in order",
                        isOn: $app.config.wallpaper.shuffle
                    )
                }
            } header: {
                Text("Rotation")
            } footer: {
                Text("Applies when the source is a folder. Order is alphabetical unless spread out.")
            }

            Section {
                Button("Apply now") {
                    app.wallpaper.apply(settings: app.config.wallpaper)
                }
                if let image = app.wallpaper.lastImage {
                    LabeledContent(
                        "Current",
                        value: URL(fileURLWithPath: image).lastPathComponent
                    )
                }
                if let slot = app.wallpaper.lastSlot {
                    LabeledContent("Mode", value: slot == "dark" ? "Dark" : "Light")
                }
                if let applied = app.wallpaper.lastApplied {
                    LabeledContent(
                        "Applied",
                        value: applied.formatted(date: .omitted, time: .standard)
                    )
                }
                if let error = app.wallpaper.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func sourceRow(
        _ title: String,
        keyPath: WritableKeyPath<WallpaperSettings, String>
    ) -> some View {
        LabeledContent(title) {
            HStack {
                TextField(
                    "Picture or folder",
                    text: Binding(
                        get: { app.config.wallpaper[keyPath: keyPath] },
                        set: { app.config.wallpaper[keyPath: keyPath] = $0 }
                    )
                )
                Button("Choose…") {
                    choose(keyPath: keyPath)
                }
            }
        }
    }

    private func choose(keyPath: WritableKeyPath<WallpaperSettings, String>) {
        let panel = NSOpenPanel()
        panel.title = "Choose a picture or folder"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .folder]
        panel.directoryURL = URL(fileURLWithPath: "/System/Library/Desktop Pictures")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        app.config.wallpaper[keyPath: keyPath] = url.path
        app.wallpaper.apply(settings: app.config.wallpaper)
    }
}
