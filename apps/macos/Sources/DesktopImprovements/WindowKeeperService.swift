import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import DICore
import Foundation

/// Rectangle in AX (top-left origin) coordinates.
struct AXRectPayload: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(_ rect: CGRect) {
        x = rect.origin.x
        y = rect.origin.y
        width = rect.width
        height = rect.height
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

private struct WindowDecisionPayload: Decodable {
    let decision: String
    let frame: AXRectPayload?
}

/// Subtle window keeper: preserves maximized windows, keeps the frontmost
/// window inside the screen, and can arrange an app's windows in a grid.
///
/// Decisions come from the tested Rust geometry (`di_window_keeper_*`); this
/// class only enumerates windows with Accessibility and applies frames.
final class WindowKeeperService: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var corrections = 0
    @Published private(set) var lastAction: String?

    private var timer: DispatchSourceTimer?
    private var settings = WindowSettings()
    private var keeper: OpaquePointer?
    private var keeperKey: String?
    private var axApps: [pid_t: AXUIElement] = [:]
    private var lastApplied: (frame: CGRect, at: UInt64)?
    private var animationTimer: DispatchSourceTimer?
    private var mouseUpMonitor: Any?
    private var suppressCorrectionsUntil: UInt64 = 0
    private var lastPointerLocation: NSPoint?
    private var idlePolls = 0
    private let startedAt = DispatchTime.now().uptimeNanoseconds
    private let mainDisplayHeight = CGDisplayBounds(CGMainDisplayID()).height

    deinit {
        stop()
        if let keeper {
            di_window_keeper_free(keeper)
        }
    }

    func apply(settings: WindowSettings) {
        self.settings = settings
        let configJSON = encode(effectiveSettings)
        if let keeper {
            configJSON.withCString { di_window_keeper_set_config(keeper, $0) }
        }
        if settings.enabled {
            start()
        } else {
            stop()
        }
    }

    func start() {
        guard AXIsProcessTrusted() else {
            lastAction = "Accessibility permission is required."
            return
        }
        guard timer == nil else {
            running = true
            return
        }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(
            deadline: .now() + .milliseconds(Metrics.keeperPollMs),
            repeating: .milliseconds(Metrics.keeperPollMs),
            leeway: .milliseconds(Metrics.keeperPollLeewayMs)
        )
        source.setEventHandler { [weak self] in
            self?.tick()
        }
        source.resume()
        timer = source
        running = true

        // Apply the correction after a drag ends, not on the next poll. The
        // grace period lets Loop's snap/split animation finish first.
        if mouseUpMonitor == nil {
            mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseUp]
            ) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.suppressCorrectionsUntil = self.nowMs() + Metrics.keeperPostDropGraceMs
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Metrics.keeperPostDropTickMs)) {
                        [weak self] in
                        self?.tick()
                    }
                }
            }
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
        running = false
        if let mouseUpMonitor {
            NSEvent.removeMonitor(mouseUpMonitor)
        }
        mouseUpMonitor = nil
        animationTimer?.cancel()
        animationTimer = nil
    }

    /// One-shot grid layout for the frontmost app's windows.
    func arrangeWindows() {
        guard AXIsProcessTrusted() else {
            lastAction = "Accessibility permission is required."
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            lastAction = "Open another app first."
            return
        }

        let windows = windowElements(of: appElement(pid: app.processIdentifier))
            .filter { isStandard($0) && !isMinimized($0) }
        let frames = windows.compactMap { frame(of: $0) }
        guard windows.count >= 2, frames.count == windows.count else {
            lastAction = "Not enough windows to arrange."
            return
        }

        let visible = visibleAXFrame(for: frames[0])
        let framesJSON = encode(frames.map(AXRectPayload.init))
        let boundsJSON = encode(AXRectPayload(visible))
        let raw = framesJSON.withCString { framesPointer in
            boundsJSON.withCString { boundsPointer in
                takeString(di_window_arrange(framesPointer, boundsPointer, settings.gap))
            }
        }
        guard let data = raw.data(using: .utf8),
              let arranged = try? Core.decoder.decode([AXRectPayload].self, from: data),
              arranged.count == windows.count
        else { return }

        for (window, rect) in zip(windows, arranged) {
            apply(rect.cgRect, to: window)
        }
        corrections += windows.count
        lastAction = "Arranged \(windows.count) windows of \(app.localizedName ?? "the app")."
    }

    // MARK: - Observation

    private func tick() {
        guard settings.enabled, AXIsProcessTrusted(), animationTimer == nil else { return }
        // Never fight an active drag or resize: wait for the drop.
        guard NSEvent.pressedMouseButtons & 0x1 == 0 else { return }
        // Give another window manager (Loop, Raycast) time to finish.
        guard nowMs() >= suppressCorrectionsUntil else { return }

        // AX calls are the main idle cost. Stop polling once the pointer has
        // been still long enough that there is nothing to correct.
        let location = NSEvent.mouseLocation
        if location == lastPointerLocation {
            idlePolls += 1
        } else {
            lastPointerLocation = location
            idlePolls = 0
        }
        if idlePolls * Metrics.keeperPollMs >= Metrics.keeperIdleThresholdMs {
            return
        }

        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return }

        let appElement = appElement(pid: app.processIdentifier)
        guard let window = focusedWindow(of: appElement),
              isStandard(window),
              let frame = frame(of: window)
        else { return }

        let identifier = axWindowID(of: window).map(String.init) ?? "0"
        let key = "\(app.processIdentifier)-\(identifier)"
        if key != keeperKey {
            if let keeper {
                di_window_keeper_free(keeper)
            }
            let configJSON = encode(effectiveSettings)
            keeper = configJSON.withCString { di_window_keeper_new($0) }
            keeperKey = key
            lastApplied = nil
        }
        guard let keeper else { return }

        let now = nowMs()
        if let applied = lastApplied, now &- applied.at < Metrics.keeperApplyGuardMs {
            return
        }

        let visible = visibleAXFrame(for: frame)

        // A window dropped across two displays is completed on the display
        // that holds most of it: centered if it fits, maximized if it doesn't.
        if settings.keepOnScreen, straddlesDisplays(frame) {
            let target = frame.width <= visible.width && frame.height <= visible.height
                ? CGRect(
                    x: visible.midX - frame.width / 2,
                    y: visible.midY - frame.height / 2,
                    width: frame.width,
                    height: frame.height
                )
                : visible
            if target.deviation(from: frame) >= Metrics.animationMinimumFrameDelta {
                lastApplied = (target, now)
                animate(to: target, window: window)
                corrections += 1
                lastAction = "Finished \(app.localizedName ?? "a window") on the destination display"
            }
            return
        }

        let frameJSON = encode(AXRectPayload(frame))
        let visibleJSON = encode(AXRectPayload(visible))
        let raw = frameJSON.withCString { framePointer in
            visibleJSON.withCString { visiblePointer in
                takeString(di_window_keeper_observe(keeper, framePointer, visiblePointer))
            }
        }
        guard let data = raw.data(using: .utf8),
              let decision = try? Core.decoder.decode(WindowDecisionPayload.self, from: data),
              decision.decision != "keep",
              let target = decision.frame?.cgRect
        else { return }

        lastApplied = (target, now)
        animate(to: target, window: window)
        corrections += 1
        lastAction = decision.decision == "snap"
            ? "Kept \(app.localizedName ?? "a window") maximized"
            : "Moved \(app.localizedName ?? "a window") on screen"
    }

    /// Short ease-out interpolation of the AX frame. macOS does not animate a
    /// foreign window's frame for us, and Reduce Motion disables it entirely.
    private func animate(to target: CGRect, window: AXUIElement) {
        animationTimer?.cancel()
        animationTimer = nil

        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let start = frame(of: window),
              start != target
        else {
            apply(target, to: window)
            return
        }

        // Same shape as Loop's window animation: a 0.3 s ease-out cubic,
        // stepped at the display refresh rate, rounded, and only writing
        // frames that actually changed.
        let duration = Metrics.animationDuration
        let refreshRate = max(Metrics.minimumRefreshRate, NSScreen.main?.maximumFramesPerSecond ?? Metrics.minimumRefreshRate)
        let intervalMs = max(
            Metrics.animationMinimumIntervalMs,
            Int((1000.0 / Double(refreshRate)).rounded())
        )
        let steps = max(1, Int((duration * 1000.0) / Double(intervalMs)))
        var step = 0
        var lastFrame = start

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now() + .milliseconds(intervalMs),
            repeating: .milliseconds(intervalMs),
            leeway: .milliseconds(Metrics.animationLeewayMs)
        )
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            // A new drag wins over the animation.
            if NSEvent.pressedMouseButtons & 0x1 != 0 {
                self.animationTimer?.cancel()
                self.animationTimer = nil
                return
            }
            step += 1
            let progress = min(1.0, Double(step) / Double(steps))
            let eased = CGFloat(1 - pow(1 - progress, 3))
            let frame = CGRect(
                x: (start.minX + (target.minX - start.minX) * eased).rounded(),
                y: (start.minY + (target.minY - start.minY) * eased).rounded(),
                width: (start.width + (target.width - start.width) * eased).rounded(),
                height: (start.height + (target.height - start.height) * eased).rounded()
            )
            if frame.deviation(from: lastFrame) >= Metrics.animationMinimumFrameDelta {
                self.apply(frame, to: window)
                lastFrame = frame
            }
            if progress >= 1 {
                self.apply(target, to: window)
                self.animationTimer?.cancel()
                self.animationTimer = nil
            }
        }
        animationTimer = timer
        timer.resume()
    }

    /// Apple's "Tiled windows have margins" preference. The exact margin size
    /// is not public, so the Edge margin slider provides it.
    private var systemTilingMarginsEnabled: Bool {
        let value = CFPreferencesCopyAppValue(
            "EnableTiledWindowMargins" as CFString,
            "com.apple.WindowManager" as CFString
        )
        return (value as? NSNumber)?.boolValue ?? true
    }

    private var effectiveSettings: WindowSettings {
        var effective = settings
        if !systemTilingMarginsEnabled {
            effective.edgeMargin = 0
        }
        return effective
    }

    // MARK: - Accessibility helpers

    private func appElement(pid: pid_t) -> AXUIElement {
        if let cached = axApps[pid] {
            return cached
        }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, Metrics.axMessagingTimeout)
        axApps[pid] = element
        return element
    }

    private func focusedWindow(of app: AXUIElement) -> AXUIElement? {
        axFocusedWindow(of: app)
    }

    private func windowElements(of app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            app, kAXWindowsAttribute as CFString, &value
        ) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private func isStandard(_ window: AXUIElement) -> Bool {
        var roleValue: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXRoleAttribute as CFString, &roleValue)
        guard (roleValue as? String) == "AXWindow" else { return false }

        var subroleValue: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXSubroleAttribute as CFString, &subroleValue)
        guard (subroleValue as? String) == "AXStandardWindow" else { return false }

        var fullScreenValue: CFTypeRef?
        // AXFullScreen is a documented AX attribute without a C constant on
        // every SDK.
        if AXUIElementCopyAttributeValue(
            window, "AXFullScreen" as CFString, &fullScreenValue
        ) == .success, let fullScreen = fullScreenValue as? Bool, fullScreen {
            return false
        }
        return true
    }

    private func isMinimized(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window, kAXMinimizedAttribute as CFString, &value
        ) == .success else { return false }
        return value as? Bool ?? false
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window, kAXPositionAttribute as CFString, &positionValue
        ) == .success,
            AXUIElementCopyAttributeValue(
                window, kAXSizeAttribute as CFString, &sizeValue
            ) == .success,
            let positionValue, let sizeValue
        else { return nil }

        var point = CGPoint.zero
        var size = CGSize.zero
        guard let position = axValue(positionValue),
              let sizeAX = axValue(sizeValue),
              AXValueGetValue(position, .cgPoint, &point),
              AXValueGetValue(sizeAX, .cgSize, &size)
        else { return nil }
        return CGRect(origin: point, size: size)
    }

    private func apply(_ frame: CGRect, to window: AXUIElement) {
        var point = frame.origin
        var size = frame.size
        if let position = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        }
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        }
    }

    private func cocoaFrame(for axFrame: CGRect) -> CGRect {
        CGRect(
            x: axFrame.minX,
            y: mainDisplayHeight - axFrame.maxY,
            width: axFrame.width,
            height: axFrame.height
        )
    }

    private func axCoordinates(from cocoa: CGRect) -> CGRect {
        CGRect(
            x: cocoa.minX,
            y: mainDisplayHeight - cocoa.maxY,
            width: cocoa.width,
            height: cocoa.height
        )
    }

    private func bestScreen(for cocoa: CGRect) -> NSScreen? {
        var best: (screen: NSScreen, area: CGFloat)?
        for screen in NSScreen.screens {
            let intersection = screen.frame.intersection(cocoa)
            let area = intersection.isNull ? 0 : intersection.width * intersection.height
            if area > (best?.area ?? 0) {
                best = (screen, area)
            }
        }
        if let best, best.area > 0 {
            return best.screen
        }
        return NSScreen.screens.first {
            $0.frame.contains(CGPoint(x: cocoa.midX, y: cocoa.midY))
        } ?? NSScreen.main
    }

    private func straddlesDisplays(_ axFrame: CGRect) -> Bool {
        let cocoa = cocoaFrame(for: axFrame)
        let overlapping = NSScreen.screens.filter {
            let intersection = $0.frame.intersection(cocoa)
            return !intersection.isNull && intersection.width > 1 && intersection.height > 1
        }
        return overlapping.count > 1
    }

    /// Convert the Cocoa visible frame (bottom-left origin) into AX coordinates
    /// (top-left origin) for the screen that holds most of the window.
    private func visibleAXFrame(for axFrame: CGRect) -> CGRect {
        let cocoa = cocoaFrame(for: axFrame)
        guard let visible = bestScreen(for: cocoa)?.visibleFrame else { return axFrame }
        return axCoordinates(from: visible)
    }

    // MARK: - Utilities

    private func nowMs() -> UInt64 {
        (DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000
    }

    private func encode<T: Encodable>(_ value: T) -> String {
        guard let data = try? Core.encoder.encode(value),
              let text = String(data: data, encoding: .utf8)
        else { return "{}" }
        return text
    }
}

private extension CGRect {
    func deviation(from other: CGRect) -> CGFloat {
        [
            abs(minX - other.minX),
            abs(minY - other.minY),
            abs(width - other.width),
            abs(height - other.height),
        ].max() ?? 0
    }
}
