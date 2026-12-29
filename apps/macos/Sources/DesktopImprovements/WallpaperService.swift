import AppKit
import Combine
import DICore
import Foundation
import ImageIO
import IOKit.ps

private struct WallpaperChoicePayload: Decodable {
    let slot: String
    let path: String
}

/// Sets the desktop picture on every screen and re-applies it when the theme,
/// time of day, rotation interval or Space changes.
///
/// The light/dark/time/rotation decision is made by the Rust core; this class
/// only expands folders and calls `NSWorkspace.setDesktopImageURL`.
final class WallpaperService: ObservableObject {
    @Published private(set) var lastImage: String?
    @Published private(set) var lastSlot: String?
    @Published private(set) var lastApplied: Date?
    @Published private(set) var lastError: String?
    /// Recently applied images, newest first, capped at
    /// `Metrics.wallpaperHistoryLimit`.
    @Published private(set) var history: [String] = []
    /// The next image the rotation would show, when it is known.
    @Published private(set) var nextImage: String?
    /// True when the active source has more than one picture to pick from.
    @Published private(set) var canChooseAnother = false
    @Published private(set) var sourceWarning: String?
    @Published private(set) var rotationPaused = false
    private var folderWatchers: [String: DispatchSourceFileSystemObject] = [:]

    private var settings = WallpaperSettings()
    private var timer: DispatchSourceTimer?
    private var themeObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var lightFiles: [String] = []
    private var darkFiles: [String] = []
    private var pixelSizeCache: [String: CGSize] = [:]
    private var folderCache: [String: [String]] = [:]
    private let folderQueue = DispatchQueue(
        label: "dev.desktopimprovements.wallpaper-folders",
        qos: .utility
    )
    private var folderScanInFlight = false
    private var folderScanRequested = false
    private var folderScanRequestedForce = false

    private struct ScreenPlan {
        let screen: NSScreen
        let lightFiles: [String]
        let darkFiles: [String]
        let scaling: WallpaperScaling
    }
    /// Per-launch random seed for rotation; the same seed is used for the
    /// "next" preview so it matches what rotation will pick.
    private let rotationSeed = UInt64.random(in: UInt64.min...UInt64.max)
    private var writeGeneration = 0
    /// Slot + rotation tick of the last automatic choice. Manual picks are not
    /// overridden until this key actually changes.
    private var lastAutomaticKey: String?
    /// Last hand-picked picture per light/dark slot, kept across launches.
    private var manualChoices: [String: String] = [:]
    /// Remaining shuffle bag per slot, kept across launches so rotation shows
    /// every picture once before repeating.
    private var bags: [String: [String]] = [:]

    private static let historyKey = "wallpaper.history"
    private static let automaticKeyDefaultsKey = "wallpaper.automaticKey"
    private static let manualKey = "wallpaper.manualChoices"
    private static let bagKey = "wallpaper.bag"
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp",
    ]

    init() {
        let savedHistory = UserDefaults.standard.stringArray(
            forKey: Self.historyKey
        ) ?? []
        history = Array(savedHistory.prefix(Metrics.wallpaperHistoryLimit))
        lastAutomaticKey = UserDefaults.standard.string(
            forKey: Self.automaticKeyDefaultsKey
        )
        manualChoices = UserDefaults.standard.dictionary(
            forKey: Self.manualKey
        ) as? [String: String] ?? [:]
        bags = UserDefaults.standard.dictionary(
            forKey: Self.bagKey
        ) as? [String: [String]] ?? [:]
        lastImage = NSScreen.screens.first.flatMap {
            NSWorkspace.shared.desktopImageURL(for: $0)?.path
        }
        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.requestApply(force: true)
        }

        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Each Space may keep its own picture; re-apply the current one.
            self?.reapplyCurrent()
        }
    }

    deinit {
        stop()
        stopWatchingFolders()
        if let themeObserver {
            DistributedNotificationCenter.default().removeObserver(themeObserver)
        }
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
        }
    }

    func apply(settings: WallpaperSettings, force: Bool = true) {
        self.settings = settings
        if settings.enabled {
            watchFolders()
            start()
            // AppState may still be initializing here; wait until the app
            // exists before touching appearances or the desktop.
            DispatchQueue.main.async { [weak self] in
                self?.requestApply(force: force)
            }
        } else {
            stop()
            stopWatchingFolders()
            sourceWarning = nil
        }
    }

    func start() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(
            deadline: .now() + .seconds(Metrics.wallpaperPollSeconds),
            repeating: .seconds(Metrics.wallpaperPollSeconds),
            leeway: .seconds(Metrics.wallpaperPollLeewaySeconds)
        )
        source.setEventHandler { [weak self] in
            self?.requestApply(force: false)
        }
        source.resume()
        timer = source
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    /// Pause folder rotation without disabling light/dark switching.
    func toggleRotationPause() {
        rotationPaused.toggle()
        if !rotationPaused {
            applyNow(force: false)
        }
    }

    /// Re-apply the previous picture from the history.
    func previousWallpaper() {
        guard history.count > 1 else { return }
        setWallpaper(history[1], remember: true)
        updateNext(at: UInt64(Date().timeIntervalSince1970 / 60))
    }

    func revealCurrent() {
        guard let lastImage else { return }
        reveal(path: lastImage)
    }

    func reveal(path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func copyPath(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    func removeFromHistory(path: String) {
        history.removeAll { $0 == path }
        UserDefaults.standard.set(history, forKey: Self.historyKey)
    }

    /// Pick the current image and apply it if it changed (or `force`).
    func applyNow(force: Bool) {
        guard settings.enabled else { return }
        let plans = screenPlans()
        guard let mainScreen = NSScreen.main ?? plans.first?.screen,
              let mainPlan = plans.first(where: {
                  $0.screen.localizedName == mainScreen.localizedName
              }) ?? plans.first
        else { return }

        lightFiles = mainPlan.lightFiles
        darkFiles = mainPlan.darkFiles
        updateSourceWarning()

        let epochMinutes = UInt64(Date().timeIntervalSince1970 / 60)
        guard let choice = choose(at: epochMinutes) else { return }
        let previousSlot = lastSlot
        let slotChanged = previousSlot != nil && previousSlot != choice.slot
        lastSlot = choice.slot

        // A folder means a random picture. Re-roll when the slot is first
        // used, when the appearance changes, or when the saved one is gone;
        // otherwise keep the picture already showing.
        let ownSlotFiles = ownFiles(for: choice.slot)
        var chosenPath = choice.path
        var repairedSource = false
        if settings.rotateMinutes == 0 {
            let folderFiles = files(for: choice.slot)
            if let saved = manualChoices[choice.slot],
               !slotChanged,
               folderFiles.contains(saved) {
                chosenPath = saved
            } else if !folderFiles.isEmpty {
                let savedIsValid = manualChoices[choice.slot]
                    .map(folderFiles.contains) ?? false
                if folderFiles.count > 1 {
                    let candidates = folderFiles.filter { $0 != lastImage }
                    chosenPath = (candidates.isEmpty ? folderFiles : candidates)
                        .randomElement() ?? choice.path
                } else {
                    chosenPath = folderFiles[0]
                }
                if !ownSlotFiles.isEmpty {
                    manualChoices[choice.slot] = chosenPath
                    UserDefaults.standard.set(manualChoices, forKey: Self.manualKey)
                }
                if !savedIsValid, !ownSlotFiles.isEmpty,
                   let lastImage, !ownSlotFiles.contains(lastImage) {
                    repairedSource = true
                }
            }
        }

        let tick = settings.rotateMinutes > 0
            ? epochMinutes / UInt64(settings.rotateMinutes)
            : 0
        // While paused, keep the current tick for this slot so nothing rotates;
        // a slot change (appearance or time) still applies.
        let held = rotationPaused || shouldHoldRotation()
        let automaticKey: String
        if held,
           let existing = lastAutomaticKey,
           existing.hasPrefix("\(choice.slot)-") {
            automaticKey = existing
        } else {
            automaticKey = "\(choice.slot)-\(tick)"
        }

        // Nothing due: keep whatever the person chose by hand unless the
        // active folder now has its own pictures after a fallback.
        let due = automaticKey != lastAutomaticKey
        if !force && !due && !repairedSource {
            canChooseAnother = files(for: choice.slot).count > 1
            updateNext(at: epochMinutes)
            return
        }
        lastAutomaticKey = automaticKey
        UserDefaults.standard.set(automaticKey, forKey: Self.automaticKeyDefaultsKey)

        // Rotation walks a shuffle bag instead of re-rolling at random, so a
        // picture cannot win twice until every other one has been shown.
        if settings.rotateMinutes > 0 {
            if due {
                chosenPath = nextFromBag(slot: choice.slot, tick: tick) ?? choice.path
            } else {
                chosenPath = lastImage ?? choice.path
            }
        }

        if force || chosenPath != lastImage {
            setWallpaper(chosenPath)
        }
        canChooseAnother = files(for: choice.slot).count > 1
        updateNext(at: epochMinutes)
    }

    /// Pop the next picture from a slot's shuffle bag and remember the rest.
    /// The bag is refilled (and reshuffled) by the core when it runs out.
    private func nextFromBag(slot: String, tick: UInt64) -> String? {
        guard let step = Core.bagNext(
            files: files(for: slot),
            bag: bags[slot] ?? [],
            last: lastImage,
            seed: rotationSeed &+ tick
        ) else { return nil }
        bags[slot] = step.bag
        UserDefaults.standard.set(bags, forKey: Self.bagKey)
        return step.path
    }

    /// Apply another picture from the currently active folder.
    func chooseRandom() {
        let epochMinutes = UInt64(Date().timeIntervalSince1970 / 60)
        // Ask the core which slot is active right now instead of trusting a
        // cached one: the mode may have changed while nothing was applied.
        guard let current = choose(at: epochMinutes) else { return }
        let files = files(for: current.slot)
        let tick = settings.rotateMinutes > 0
            ? epochMinutes / UInt64(settings.rotateMinutes)
            : epochMinutes
        guard let pick = nextFromBag(slot: current.slot, tick: tick)
            ?? files.randomElement() else {
            return
        }

        lastSlot = current.slot
        setWallpaper(pick, remember: true)
        canChooseAnother = files.count > 1
        updateNext(at: epochMinutes)
    }

    /// Apply one specific image, for example from the history carousel.
    func select(path: String) {
        setWallpaper(path, remember: true)
        canChooseAnother = files(for: lastSlot ?? "").count > 1
        let epochMinutes = UInt64(Date().timeIntervalSince1970 / 60)
        updateNext(at: epochMinutes)
    }

    private var isDarkAppearance: Bool {
        if let application = NSApp {
            return application.effectiveAppearance
                .bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        }
        return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    private func ownFiles(for slot: String) -> [String] {
        switch slot {
        case "dark":
            return darkFiles
        case "light":
            return lightFiles
        default:
            return []
        }
    }

    private func files(for slot: String) -> [String] {
        let own = ownFiles(for: slot)
        if !own.isEmpty {
            return own
        }
        switch slot {
        case "dark":
            return lightFiles
        default:
            return lightFiles.isEmpty ? darkFiles : lightFiles
        }
    }

    private func choose(at epochMinutes: UInt64) -> WallpaperChoicePayload? {
        choose(at: epochMinutes, light: lightFiles, dark: darkFiles)
    }

    private func choose(
        at epochMinutes: UInt64,
        light: [String],
        dark: [String]
    ) -> WallpaperChoicePayload? {
        let now = Date()
        let components = Calendar.current.dateComponents([.hour, .minute], from: now)
        let nowMinutes = UInt32((components.hour ?? 0) * 60 + (components.minute ?? 0))

        let isDark = isDarkAppearance

        // Sunrise/sunset is resolved to concrete times before the core decides.
        var effective = settings
        if settings.switchBy == .solar {
            let day = UInt32(
                Calendar.current.ordinality(of: .day, in: .year, for: now) ?? 1
            )
            if let times = Core.solarTimes(
                latitude: settings.latitude,
                longitude: settings.longitude,
                dayOfYear: day,
                utcOffsetMinutes: Int32(TimeZone.current.secondsFromGMT() / 60)
            ) {
                effective.switchBy = .time
                effective.dayStartMinutes = UInt32(times.sunrise)
                effective.nightStartMinutes = UInt32(times.sunset)
            } else {
                effective.switchBy = .time
            }
        }

        let configJSON = encode(effective)
        let lightJSON = encode(light)
        let darkJSON = encode(dark)

        let raw = configJSON.withCString { configPointer in
            lightJSON.withCString { lightPointer in
                darkJSON.withCString { darkPointer in
                    takeString(
                        di_wallpaper_choose(
                            configPointer,
                            nowMinutes,
                            epochMinutes,
                            isDark,
                            lightPointer,
                            darkPointer,
                            rotationSeed
                        )
                    )
                }
            }
        }

        guard raw != "null",
              let data = raw.data(using: .utf8),
              let choice = try? Core.decoder.decode(WallpaperChoicePayload.self, from: data)
        else { return nil }
        return choice
    }

    private func updateNext(at epochMinutes: UInt64) {
        guard settings.rotateMinutes > 0, let slot = lastSlot else {
            nextImage = nil
            return
        }
        let tick = epochMinutes / UInt64(settings.rotateMinutes)
        // Peek at the bag without consuming it: a copy is discarded below.
        guard let step = Core.bagNext(
            files: files(for: slot),
            bag: bags[slot] ?? [],
            last: lastImage,
            seed: rotationSeed &+ tick
        ), step.path != lastImage else {
            nextImage = nil
            return
        }
        nextImage = step.path
    }

    private func reapplyCurrent() {
        guard settings.enabled, let lastImage else { return }
        scheduleWrite(lastImage)
    }

    private func expand(_ source: String) -> [String] {
        let kind = pathKind(source)
        guard kind.exists else { return [] }

        let files = kind.isFolder ? folderImages(at: source) : [source]
        return filterBySize(filterExcluded(files))
    }

    private func folderImages(at path: String) -> [String] {
        folderCache[path] ?? []
    }

    /// Refresh folder listings off the main thread. Cloud folders can be slow
    /// to list and can change contents without updating the directory's
    /// modification date, so metadata is not a reliable cache key.
    private func requestApply(force: Bool) {
        guard settings.enabled else { return }
        folderScanRequested = true
        folderScanRequestedForce = folderScanRequestedForce || force
        guard !folderScanInFlight else { return }
        startFolderScan()
    }

    private func startFolderScan() {
        folderScanRequested = false
        let force = folderScanRequestedForce
        folderScanRequestedForce = false
        folderScanInFlight = true
        let folders = folderSources()
        folderQueue.async { [weak self] in
            var listings: [String: [String]] = [:]
            for path in folders {
                listings[path] = Self.listImages(in: path)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.folderScanInFlight = false
                for (path, files) in listings {
                    self.folderCache[path] = files
                }
                if self.folderScanRequested {
                    self.folderScanRequestedForce =
                        self.folderScanRequestedForce || force
                    self.startFolderScan()
                } else {
                    self.applyNow(force: force)
                }
            }
        }
    }

    private func folderSources() -> [String] {
        var sources = [settings.light, settings.dark]
        if settings.perDisplay {
            for display in settings.displays {
                sources.append(display.light)
                sources.append(display.dark)
            }
        }
        return Set(sources.filter { !$0.isEmpty && isFolder($0) }).sorted()
    }

    private static func listImages(in path: String) -> [String] {
        let url = URL(fileURLWithPath: path)
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: nil
        )) ?? []
        return contents
            .filter { Self.imageExtensions.contains($0.pathExtension.lowercased()) }
            .map(\.path)
            .sorted()
    }

    private func filterExcluded(_ files: [String]) -> [String] {
        guard !settings.exclude.isEmpty else { return files }
        let filesJSON = encode(files)
        let excludeJSON = encode(settings.exclude)
        let raw = filesJSON.withCString { filesPointer in
            excludeJSON.withCString { excludePointer in
                takeString(di_wallpaper_filter(filesPointer, excludePointer))
            }
        }
        guard let data = raw.data(using: .utf8),
              let filtered = try? Core.decoder.decode([String].self, from: data)
        else { return files }
        return filtered
    }

    private func filterBySize(_ files: [String]) -> [String] {
        guard settings.minPixels > 0 else { return files }
        let minimum = CGFloat(settings.minPixels)
        return files.filter { path in
            guard let size = pixelSize(of: path) else { return true }
            return size.width >= minimum && size.height >= minimum
        }
    }

    private func pixelSize(of path: String) -> CGSize? {
        if let cached = pixelSizeCache[path] {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(
            URL(fileURLWithPath: path) as CFURL,
            nil
        ),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let size = CGSize(width: width, height: height)
        pixelSizeCache[path] = size
        return size
    }

    /// Rotation is held while a full-screen app is in front or the battery is low.
    private func shouldHoldRotation() -> Bool {
        if settings.pauseOnFullscreen && frontmostAppIsFullScreen() {
            return true
        }
        if settings.pauseOnLowBattery && isLowBattery() {
            return true
        }
        return false
    }

    private func frontmostAppIsFullScreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return false }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, Metrics.axMessagingTimeout)
        var windowValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            appElement, kAXFocusedWindowAttribute as CFString, &windowValue
        ) == .success,
            let windowValue,
            let window = axElement(windowValue)
        else { return false }

        var fullScreenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window, "AXFullScreen" as CFString, &fullScreenValue
        ) == .success else { return false }
        return fullScreenValue as? Bool ?? false
    }

    private func isLowBattery() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue()
                as? [CFTypeRef]
        else { return false }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?
                .takeUnretainedValue() as? [String: Any],
                let state = description[kIOPSPowerSourceStateKey] as? String,
                state == kIOPSBatteryPowerValue
            else { continue }

            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 100
            let maximum = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let percent = maximum > 0 ? current * 100 / maximum : 100
            return percent <= Int(settings.lowBatteryPercent)
        }
        return false
    }

    private func watchFolders() {        let folders = Set(
            [settings.light, settings.dark].filter { isFolder($0) }
        )
        let stale = folderWatchers.keys.filter { !folders.contains($0) }
        for path in stale {
            folderWatchers[path]?.cancel()
            folderWatchers.removeValue(forKey: path)
        }
        for path in folders where folderWatchers[path] == nil {
            let descriptor = open(path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor,
                eventMask: [.write, .rename, .delete],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                self?.applyNow(force: false)
            }
            source.setCancelHandler {
                close(descriptor)
            }
            source.resume()
            folderWatchers[path] = source
        }
    }

    private func stopWatchingFolders() {
        for watcher in folderWatchers.values {
            watcher.cancel()
        }
        folderWatchers.removeAll()
    }

    private var sourceKindCache: [String: Bool] = [:]

    /// Cached folder check; repeated SwiftUI renders must not hit the disk.
    func isFolder(_ path: String) -> Bool {
        pathKind(path).isFolder
    }

    private func pathKind(_ path: String) -> (exists: Bool, isFolder: Bool) {
        guard !path.isEmpty else { return (false, false) }
        if let cached = sourceKindCache[path] {
            return (true, cached)
        }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        let folder = exists && isDirectory.boolValue
        if exists {
            sourceKindCache[path] = folder
        }
        return (exists, folder)
    }

    private func updateSourceWarning() {
        guard settings.enabled else {
            sourceWarning = nil
            return
        }
        if settings.light.isEmpty && settings.dark.isEmpty {
            sourceWarning = "Choose a picture or folder."
        } else if !settings.light.isEmpty && lightFiles.isEmpty {
            sourceWarning = "No pictures found in the light source."
        } else if !settings.dark.isEmpty && darkFiles.isEmpty {
            sourceWarning = "No pictures found in the dark source."
        } else {
            sourceWarning = nil
        }
    }

    private func setWallpaper(_ path: String, remember: Bool = false) {
        guard FileManager.default.fileExists(atPath: path) else {
            lastError = "The wallpaper file no longer exists."
            return
        }
        lastError = nil
        // Update the UI immediately; the (slow) system write is coalesced.
        lastImage = path
        lastApplied = Date()
        history.removeAll { $0 == path }
        history.insert(path, at: 0)
        if history.count > Metrics.wallpaperHistoryLimit {
            history.removeLast(
                history.count - Metrics.wallpaperHistoryLimit
            )
        }
        UserDefaults.standard.set(history, forKey: Self.historyKey)
        if remember, let lastSlot, ownFiles(for: lastSlot).contains(path) {
            manualChoices[lastSlot] = path
            UserDefaults.standard.set(manualChoices, forKey: Self.manualKey)
        }
        scheduleWrite(path)
    }

    /// Rapid clicks used to queue one expensive desktop write each. Only the
    /// last request within the debounce window is written.
    private func scheduleWrite(_ path: String) {
        writeGeneration += 1
        let generation = writeGeneration
        DispatchQueue.main.asyncAfter(
            deadline: .now() + .milliseconds(Metrics.wallpaperWriteDebounceMs)
        ) { [weak self] in
            guard let self, self.writeGeneration == generation else { return }
            self.writeAssignments(mainPath: path)
        }
    }

    /// Write the main picture to the main screen and each other screen's own
    /// choice when per-display sources are on.
    private func writeAssignments(mainPath: String) {
        let started = Date()
        let plans = screenPlans()
        let mainScreen = NSScreen.main ?? plans.first?.screen
        let epochMinutes = UInt64(Date().timeIntervalSince1970 / 60)
        var failure: String?
        var wroteAny = false

        for plan in plans {
            let path: String
            if plan.screen.localizedName == mainScreen?.localizedName {
                path = mainPath
            } else if let choice = choose(
                at: epochMinutes,
                light: plan.lightFiles,
                dark: plan.darkFiles
            ) {
                path = choice.path
            } else {
                continue
            }

            let url = URL(fileURLWithPath: path).standardizedFileURL
            if NSWorkspace.shared.desktopImageURL(for: plan.screen)?.standardizedFileURL == url {
                continue
            }
            let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
                .imageScaling: plan.scaling.imageScaling.rawValue,
                .allowClipping: plan.scaling.allowsClipping,
            ]
            do {
                try NSWorkspace.shared.setDesktopImageURL(
                    url,
                    for: plan.screen,
                    options: options
                )
                wroteAny = true
            } catch {
                failure = error.localizedDescription
            }
        }

        guard wroteAny || failure != nil else { return }
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        Diagnostics.log(
            "wallpaper.apply \(mainPath) screens=\(plans.count) \(elapsed)ms\(failure.map { " error=\($0)" } ?? "")"
        )
        if let failure {
            lastError = failure
        }
    }

    private func screenPlans() -> [ScreenPlan] {
        NSScreen.screens.map { screen in
            let override = settings.perDisplay
                ? settings.displays.first(where: { $0.name == screen.localizedName })
                : nil
            return ScreenPlan(
                screen: screen,
                lightFiles: expand(source(override?.light, fallback: settings.light)),
                darkFiles: expand(source(override?.dark, fallback: settings.dark)),
                scaling: override?.scaling ?? settings.imageScaling
            )
        }
    }

    private func source(_ value: String?, fallback: String) -> String {
        guard let value, !value.isEmpty else { return fallback }
        return value
    }

    private func encode<T: Encodable>(_ value: T) -> String {
        guard let data = try? Core.encoder.encode(value),
              let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return text
    }
}
