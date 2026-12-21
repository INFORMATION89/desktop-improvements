import AppKit
import CoreLocation
import SwiftUI
import UniformTypeIdentifiers

struct WallpaperSettingsView: View {
    @EnvironmentObject private var app: AppState
    @StateObject private var location = LocationProvider()
    @State private var pairLightDark = false
    @State private var previewPath: String?
    @State private var collectionName = ""
    @State private var selectedCollection: String?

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

    private var hasFolderSource: Bool {
        isFolder(app.config.wallpaper.light) || isFolder(app.config.wallpaper.dark)
    }

    private var excludePatterns: Binding<String> {
        Binding(
            get: { app.config.wallpaper.exclude.joined(separator: "\n") },
            set: { value in
                app.config.wallpaper.exclude = value
                    .split(separator: "\n")
                    .map(String.init)
                    .filter { !$0.isEmpty }
            }
        )
    }

    private var minPixels: Binding<Int> {
        Binding(
            get: { Int(app.config.wallpaper.minPixels) },
            set: { app.config.wallpaper.minPixels = UInt32(max(0, $0)) }
        )
    }

    private var lowBattery: Binding<Int> {
        Binding(
            get: { Int(app.config.wallpaper.lowBatteryPercent) },
            set: { app.config.wallpaper.lowBatteryPercent = UInt32(max(0, $0)) }
        )
    }

    private var switchFooter: String {
        switch app.config.wallpaper.switchBy {
        case .appearance: return "Follows the system appearance."
        case .time: return "Light and dark follow the times above."
        case .solar: return "Uses sunrise and sunset for your location and today's date."
        }
    }

    private var solarTimes: SolarTimes? {
        let day = UInt32(Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1)
        return Core.solarTimes(
            latitude: app.config.wallpaper.latitude,
            longitude: app.config.wallpaper.longitude,
            dayOfYear: day,
            utcOffsetMinutes: Int32(TimeZone.current.secondsFromGMT() / 60)
        )
    }

    private func timeLabel(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    private var carouselItems: [WallpaperCarouselItem] {        var items = app.wallpaper.history.enumerated().map { index, path in
            WallpaperCarouselItem(
                path: path,
                label: index == 0 ? "Current" : "\(index) back"
            )
        }
        if let next = app.wallpaper.nextImage,
           !app.wallpaper.history.contains(next) {
            items.append(WallpaperCarouselItem(path: next, label: "Next"))
        }
        return items
    }

    @ViewBuilder
    private var statusLine: some View {
        if let image = app.wallpaper.lastImage {
            HStack(spacing: Metrics.spacingXS) {
                Text(URL(fileURLWithPath: image).lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let slot = app.wallpaper.lastSlot {
                    Text("·")
                    Text(slot == "dark" ? "Dark" : "Light")
                }
                Spacer()
                if let applied = app.wallpaper.lastApplied {
                    Text(applied, style: .time)
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        if let error = app.wallpaper.lastError {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private func isFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    var body: some View {
        Form {
            Section {
                Toggle("Manage the wallpaper", isOn: $app.config.wallpaper.enabled)
                WallpaperPreview(path: app.wallpaper.lastImage)
                    .onTapGesture(count: 2) {
                        previewPath = app.wallpaper.lastImage
                    }
                    .help("Double-click to preview")
                if !carouselItems.isEmpty {
                    WallpaperCarousel(
                        items: carouselItems,
                        slot: app.wallpaper.lastSlot
                    ) { path in
                        app.wallpaper.select(path: path)
                    }
                }
                if app.wallpaper.canChooseAnother {
                    Button {
                        app.wallpaper.chooseRandom()
                    } label: {
                        Label("Choose Another", systemImage: "shuffle")
                    }
                }
                statusLine
            } footer: {
                Text("Sets the desktop picture on every screen and re-applies it when you change Space.")
            }

            Section {
                sourceRow("Light", keyPath: \.light)
                    .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                        drop(providers, into: \.light)
                    }
                Toggle("Use a different source for dark mode", isOn: $pairLightDark)
                    .onChange(of: pairLightDark) { _, enabled in
                        if enabled {
                            if app.config.wallpaper.dark.isEmpty {
                                app.config.wallpaper.dark = app.config.wallpaper.light
                            }
                        } else {
                            app.config.wallpaper.dark = ""
                        }
                    }
                if pairLightDark {
                    sourceRow("Dark", keyPath: \.dark)
                        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                            drop(providers, into: \.dark)
                        }
                }
                Picker("Scaling", selection: $app.config.wallpaper.imageScaling) {
                    ForEach(WallpaperScaling.allCases) { scaling in
                        Text(scaling.title).tag(scaling)
                    }
                }
                if let warning = app.wallpaper.sourceWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Pictures")
            } footer: {
                Text("Choose a picture or a folder. A single source is used for both appearances. Drop a picture or folder on a row to set it.")
            }

            Section {
                Toggle("Use per-display sources", isOn: $app.config.wallpaper.perDisplay)
                if app.config.wallpaper.perDisplay {
                    ForEach(NSScreen.screens, id: \.localizedName) { screen in
                        DisclosureGroup {
                            sourceRow(
                                "Light",
                                path: displaySource(screen.localizedName, \.light)
                            )
                            sourceRow(
                                "Dark",
                                path: displaySource(screen.localizedName, \.dark)
                            )
                            Picker(
                                "Scaling",
                                selection: displayScaling(screen.localizedName)
                            ) {
                                Text("Use global").tag(WallpaperScaling?.none)
                                ForEach(WallpaperScaling.allCases) { scaling in
                                    Text(scaling.title).tag(Optional(scaling))
                                }
                            }
                        } label: {
                            Label(screen.localizedName, systemImage: "display")
                        }
                    }
                }
            } header: {
                Text("Displays")
            } footer: {
                Text("Unset values use the global sources above.")
            }

            Section {
                TextField("One per line", text: excludePatterns, axis: .vertical)
                    .lineLimit(2...4)
                Stepper(value: minPixels, in: 0...8000, step: 100) {
                    Text(
                        app.config.wallpaper.minPixels == 0
                            ? "Any image size"
                            : "At least \(app.config.wallpaper.minPixels) px"
                    )
                }
            } header: {
                Text("Filtering")
            } footer: {
                Text("Excluded patterns skip matching files (globs allowed). Small images are skipped when a minimum is set.")
            }

            if hasFolderSource {
                Section {
                    Toggle("Rotate folder pictures", isOn: rotationEnabled)
                    if app.config.wallpaper.rotateMinutes > 0 {
                        Stepper(value: rotateMinutes, in: 5...1440, step: 5) {
                            Text("Every \(app.config.wallpaper.rotateMinutes) minutes")
                        }
                    }
                    Toggle(
                        "Pause in full-screen apps",
                        isOn: $app.config.wallpaper.pauseOnFullscreen
                    )
                    Toggle(
                        "Pause on low battery",
                        isOn: $app.config.wallpaper.pauseOnLowBattery
                    )
                    if app.config.wallpaper.pauseOnLowBattery {
                        Stepper(value: lowBattery, in: 5...50, step: 5) {
                            Text("At \(app.config.wallpaper.lowBatteryPercent)% or less")
                        }
                    }
                } header: {
                    Text("Rotation")
                } footer: {
                    Text("Cycles through the active folder in a random order.")
                }
            }

            if pairLightDark {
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
                    if app.config.wallpaper.switchBy == .solar {
                        if let coordinate = location.coordinate {
                            LabeledContent(
                                "Location",
                                value: String(
                                    format: "%.2f, %.2f",
                                    coordinate.latitude,
                                    coordinate.longitude
                                )
                            )
                        } else {
                            Button("Use My Location") {
                                location.request()
                            }
                        }
                        if let times = solarTimes {
                            LabeledContent("Sunrise", value: timeLabel(times.sunrise))
                            LabeledContent("Sunset", value: timeLabel(times.sunset))
                        }
                    }
                } header: {
                    Text("Light and dark")
                } footer: {
                    Text(switchFooter)
                }
                .onChange(of: location.coordinate?.latitude) { _, _ in
                    guard let coordinate = location.coordinate else { return }
                    app.config.wallpaper.latitude = coordinate.latitude
                    app.config.wallpaper.longitude = coordinate.longitude
                    app.wallpaper.apply(settings: app.config.wallpaper)
                }
            }

            Section {
                if !app.config.wallpaper.collections.isEmpty {
                    Picker("Saved", selection: $selectedCollection) {
                        Text("None").tag(String?.none)
                        ForEach(app.config.wallpaper.collections) { collection in
                            Text(collection.name).tag(Optional(collection.name))
                        }
                    }
                    HStack {
                        Button("Load") {
                            loadCollection()
                        }
                        .disabled(selectedCollection == nil)
                        Button("Delete", role: .destructive) {
                            deleteCollection()
                        }
                        .disabled(selectedCollection == nil)
                    }
                }
                HStack {
                    TextField("Collection name", text: $collectionName)
                    Button("Save Current") {
                        saveCollection()
                    }
                    .disabled(
                        collectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            } header: {
                Text("Collections")
            } footer: {
                Text("Save the current sources and switching settings, then load them later.")
            }

        }
        .formStyle(.grouped)
        .onAppear {
            pairLightDark = !app.config.wallpaper.dark.isEmpty
        }
        .sheet(
            isPresented: Binding(
                get: { previewPath != nil },
                set: { if !$0 { previewPath = nil } }
            )
        ) {
            if let previewPath {
                WallpaperQuickLook(path: previewPath) {
                    self.previewPath = nil
                }
            }
        }
    }

    private func sourceRow(
        _ title: String,
        keyPath: WritableKeyPath<WallpaperSettings, String>
    ) -> some View {
        sourceRow(
            title,
            path: Binding(
                get: { app.config.wallpaper[keyPath: keyPath] },
                set: { app.config.wallpaper[keyPath: keyPath] = $0 }
            )
        )
    }

    private func sourceRow(_ title: String, path: Binding<String>) -> some View {
        let value = path.wrappedValue
        let summary = sourceSummary(for: value)
        return LabeledContent(title) {
            Menu {
                Button("Choose Picture…") {
                    choose(path: path, folders: false)
                }
                Button("Choose Folder…") {
                    choose(path: path, folders: true)
                }
                if !value.isEmpty {
                    Divider()
                    Button("Clear", role: .destructive) {
                        path.wrappedValue = ""
                        app.wallpaper.apply(settings: app.config.wallpaper)
                    }
                }
            } label: {
                Label(summary.label, systemImage: summary.icon)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .help(value.isEmpty ? "No source selected" : value)
        }
    }

    /// `Parent/Name` for the source, with a folder or picture icon.
    private func sourceSummary(for path: String) -> (icon: String, label: String) {
        guard !path.isEmpty else { return ("questionmark", "None") }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(
            atPath: url.path,
            isDirectory: &isDirectory
        )
        let name = url.lastPathComponent
        let parent = url.deletingLastPathComponent().lastPathComponent
        let label = parent.isEmpty ? name : "\(parent)/\(name)"
        let icon = exists && isDirectory.boolValue ? "folder" : "photo"
        return (icon, label)
    }

    private func loadCollection() {
        guard let selectedCollection,
              let collection = app.config.wallpaper.collections.first(
                  where: { $0.name == selectedCollection }
              )
        else { return }
        collection.apply(to: &app.config.wallpaper)
        app.wallpaper.apply(settings: app.config.wallpaper)
    }

    private func saveCollection() {
        let name = collectionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let collection = WallpaperCollection(name: name, from: app.config.wallpaper)
        if let index = app.config.wallpaper.collections.firstIndex(
            where: { $0.name == name }
        ) {
            app.config.wallpaper.collections[index] = collection
        } else {
            app.config.wallpaper.collections.append(collection)
        }
        selectedCollection = name
        collectionName = ""
    }

    private func deleteCollection() {
        guard let selectedCollection else { return }
        app.config.wallpaper.collections.removeAll { $0.name == selectedCollection }
        self.selectedCollection = nil
    }

    private func choose(path: Binding<String>, folders: Bool) {
        let panel = NSOpenPanel()
        panel.title = folders ? "Choose a folder" : "Choose a picture"
        panel.canChooseFiles = !folders
        panel.canChooseDirectories = folders
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = folders ? [.folder] : [.image]
        panel.directoryURL = URL(fileURLWithPath: "/System/Library/Desktop Pictures")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        path.wrappedValue = url.path
        app.wallpaper.apply(settings: app.config.wallpaper)
    }

    private func displayEntry(_ name: String) -> DisplaySettings {
        app.config.wallpaper.displays.first { $0.name == name }
            ?? DisplaySettings(name: name)
    }

    private func updateDisplay(
        _ name: String,
        _ change: (inout DisplaySettings) -> Void
    ) {
        var entry = displayEntry(name)
        change(&entry)
        if let index = app.config.wallpaper.displays.firstIndex(
            where: { $0.name == name }
        ) {
            app.config.wallpaper.displays[index] = entry
        } else {
            app.config.wallpaper.displays.append(entry)
        }
    }

    private func displaySource(
        _ name: String,
        _ keyPath: WritableKeyPath<DisplaySettings, String>
    ) -> Binding<String> {
        Binding(
            get: { displayEntry(name)[keyPath: keyPath] },
            set: { value in
                updateDisplay(name) { $0[keyPath: keyPath] = value }
            }
        )
    }

    private func displayScaling(_ name: String) -> Binding<WallpaperScaling?> {
        Binding(
            get: { displayEntry(name).scaling },
            set: { value in
                updateDisplay(name) { $0.scaling = value }
            }
        )
    }

    /// Accept a picture or folder dropped on a source row.
    private func drop(
        _ providers: [NSItemProvider],
        into keyPath: WritableKeyPath<WallpaperSettings, String>
    ) -> Bool {
        let lock = NSLock()
        var paths: [String] = []
        let group = DispatchGroup()

        for provider in providers
        where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(
                forTypeIdentifier: UTType.fileURL.identifier,
                options: nil
            ) { item, _ in
                defer { group.leave() }
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let itemURL = item as? URL {
                    url = itemURL
                } else {
                    url = nil
                }
                guard let url else { return }
                lock.lock()
                paths.append(url.path)
                lock.unlock()
            }
        }

        group.notify(queue: .main) {
            guard let path = paths.first else { return }
            app.config.wallpaper[keyPath: keyPath] = path
            app.wallpaper.apply(settings: app.config.wallpaper)
        }
        return true
    }
}
