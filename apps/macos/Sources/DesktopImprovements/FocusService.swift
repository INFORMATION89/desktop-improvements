import AppKit
import ApplicationServices
import Carbon
import Combine
import CoreGraphics
import DICore
import Foundation

/// Window under the pointer, in the shape the Rust focus engine expects.
struct HoverWindow: Codable, Equatable {
    var pid: Int32
    var windowId: UInt32
    var bundleId: String
    var title: String
}

private struct FocusActionPayload: Decodable {
    let action: String
    let window: HoverWindow?
    let reason: String?
}

/// Virtual key codes used by the focus engine.
private enum KeyCode {
    static let leftControl: Int64 = 59
    static let rightControl: Int64 = 62
}

/// Event-driven replacement for AutoRaise's polling loop.
///
/// A listen-only event tap sees pointer movement immediately, the Rust engine
/// decides when a window should be focused, and only then do we touch the
/// Accessibility API. The same window is never focused twice and AX window
/// lists are cached per process.
final class FocusService: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var trusted = false
    @Published private(set) var inputMonitoring = false
    @Published private(set) var activations = 0
    @Published private(set) var lastError: String?

    private var state: OpaquePointer?
    private var settings = FocusSettings()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var deadlineTimer: DispatchSourceTimer?
    private var lastHit: HoverWindow?
    private var lastHitFrame: CGRect?
    private var lastCursor = CGPoint.zero
    private let startedAt = DispatchTime.now().uptimeNanoseconds
    private var axApps: [pid_t: AXUIElement] = [:]
    private var axWindows: [pid_t: [AXUIElement]] = [:]
    private var currentFocused: HoverWindow?
    private var focusObserver: AXObserver?
    private var focusObserverSource: CFRunLoopSource?
    private var observedFocusPID: pid_t?
    private var focusObservationEnabled = false
    private var focusSyncGeneration: UInt64 = 0
    private var focusObserverRetryGeneration: UInt64 = 0
    private var retryNotBefore: UInt64 = 0
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var controlHeld = false
    private var spaceSuppressed = false
    private var lastLoggedHit: UInt32?
    private let mainDisplaySize = CGDisplayBounds(CGMainDisplayID()).size
    private var lastHitTestPoint: CGPoint?

    init() {
        state = di_focus_new(nil)
        trusted = AXIsProcessTrusted()
        inputMonitoring = CGPreflightListenEventAccess()
        // The user leaves the app to change permissions in System Settings;
        // re-check when they come back.
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshPermissions()
                self?.handleFrontmostAppChange()
            }
        )
        // NSWorkspace posts these on its own center, not the default one.
        // Switching apps or windows changes which window the core should
        // treat as already focused, even when the pointer does not move.
        workspaceObservers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleFrontmostAppChange()
            }
        )
        // Switching spaces can put another window under a stationary pointer.
        workspaceObservers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleSpaceChange()
            }
        )
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        stop()
        if let state {
            di_focus_free(state)
        }
    }

    // MARK: - Lifecycle

    func apply(settings: FocusSettings) {
        self.settings = settings
        guard let state,
              let data = try? Core.encoder.encode(settings),
              let json = String(data: data, encoding: .utf8)
        else { return }
        json.withCString { di_focus_set_config(state, $0) }
    }

    func start() {
        trusted = AXIsProcessTrusted()
        inputMonitoring = CGPreflightListenEventAccess()
        Diagnostics.log("start ax=\(trusted) input=\(inputMonitoring) tap=\(eventTap != nil)")
        guard trusted else {
            running = false
            lastError = "Accessibility permission is required to raise and focus windows."
            return
        }
        guard eventTap == nil else {
            running = true
            startFocusObservation()
            return
        }

        let mask: CGEventMask =
            (CGEventMask(1) << CGEventType.mouseMoved.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: focusTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            running = false
            lastError = "The pointer event tap could not be created. Grant Accessibility and Input Monitoring, then refresh."
            Diagnostics.log("start.tap-failed ax=\(trusted) input=\(inputMonitoring)")
            return
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        running = true
        lastError = nil
        Diagnostics.log("start.tap-ok")
        startFocusObservation()
    }

    func stop() {
        focusObservationEnabled = false
        focusSyncGeneration &+= 1
        detachFocusObserver()
        cancelDeadline()
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        running = false
    }

    func requestAccessibility() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openSettingsPane("Privacy_Accessibility")
        refreshPermissions()
    }

    func requestInputMonitoring() {
        if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        openSettingsPane("Privacy_ListenEvent")
        refreshPermissions()
    }

    func refreshPermissions() {
        trusted = AXIsProcessTrusted()
        inputMonitoring = CGPreflightListenEventAccess()
        if trusted && !running {
            start()
        }
    }

    private func openSettingsPane(_ pane: String) {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Event handling

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
        case .mouseMoved:
            // Never steal focus from a password field or other secure input.
            if IsSecureEventInputEnabled() {
                lastHit = nil
                cancelDeadline()
                return
            }
            // Do not fight a window drag or a text selection.
            guard NSEvent.pressedMouseButtons & 0x1 == 0 else { return }
            let point = event.location
            lastCursor = point
            // Self-heal a missed Control key-up: never stay suppressed.
            if controlHeld
                && !CGEventSource.flagsState(.combinedSessionState).contains(.maskControl) {
                setControlHeld(false)
            }
            // Re-enumerate windows only after a real pointer move. The engine
            // still sees every event, with the cached window in between.
            let distance = lastHitTestPoint.map {
                hypot($0.x - point.x, $0.y - point.y)
            } ?? .greatestFiniteMagnitude
            if distance >= Metrics.hitTestMinimumDelta {
                lastHitTestPoint = point
                let hit = currentHit(at: point)
                lastHit = hit
                if hit?.windowId != lastLoggedHit {
                    lastLoggedHit = hit?.windowId
                    Diagnostics.log(
                        "hit \(hit?.bundleId ?? "none") id=\(hit?.windowId ?? 0) title=\(hit?.title ?? "")"
                    )
                }
            }
            let action = callCore(move: true, hit: lastHit, point: point)
            handle(action: action)
        case .leftMouseDown:
            cancelDeadline()
            scheduleFocusSync()
            guard settings.clickToFocus, !IsSecureEventInputEnabled() else {
                return
            }
            let point = event.location
            // Clicks on the title bar and traffic lights are window
            // management, not "focus this window".
            guard !isWindowChrome(at: point) else {
                return
            }
            lastCursor = point
            let hit = currentHit(at: point)
            lastHit = hit
            handle(action: callCoreClick(hit: hit))
        case .keyDown:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == KeyCode.leftControl || code == KeyCode.rightControl {
                setControlHeld(true)
            }
        case .keyUp:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == KeyCode.leftControl || code == KeyCode.rightControl {
                setControlHeld(false)
            }
        default:
            break
        }
    }

    private func setControlHeld(_ held: Bool) {
        controlHeld = held
        Diagnostics.log("control-held \(held)")
        updateSuppression()
        if !held && !spaceSuppressed, let lastHit {
            _ = callCore(move: false, hit: lastHit, point: lastCursor)
            scheduleDeadline()
        }
    }

    private func handleSpaceChange() {
        spaceSuppressed = true
        lastHit = nil
        Diagnostics.log("space-changed")
        updateSuppression()
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Metrics.spaceChangeSettleMs)) { [weak self] in
            self?.spaceSuppressed = false
            self?.updateSuppression()
        }
    }

    private func updateSuppression() {
        guard let state else { return }
        let suppressed = controlHeld || spaceSuppressed
        di_focus_set_suppressed(state, suppressed)
        if suppressed {
            cancelDeadline()
        }
    }

    private func handle(action: FocusActionPayload?) {
        if IsSecureEventInputEnabled() {
            cancelDeadline()
            return
        }
        defer { scheduleDeadline() }
        guard let action, action.action == "activate", let window = action.window else {
            return
        }
        if activate(window) {
            retryNotBefore = 0
            currentFocused = window
            activations += 1
            Diagnostics.log("activate.ok \(window.bundleId) id=\(window.windowId) raise=\(settings.raiseWindow) focus=\(settings.focusWindow)")
            warpPointer(into: lastHitFrame)
            scheduleFocusSync()
        } else {
            // Put the engine back where it was so a later tick can retry,
            // but back off so a failing AX call cannot spin.
            pushFocusedToCore(currentFocused)
            retryNotBefore = nowMs() + Metrics.focusRetryDelayMs
            scheduleFocusSync()
        }
    }

    // MARK: - Focus tracking

    private func startFocusObservation() {
        focusObservationEnabled = true
        scheduleFocusSync()
    }

    private func handleFrontmostAppChange() {
        guard focusObservationEnabled else { return }
        scheduleFocusSync()
    }

    private func frontmostForeignPID() -> pid_t? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.frontmostApplication.flatMap {
            $0.processIdentifier == ownPID ? nil : $0.processIdentifier
        }
    }

    /// Watch the frontmost app for the window that holds focus. Apps that
    /// only expose a main window still report a change.
    private func attachFocusObserver(to targetPID: pid_t?, attempt: Int) {
        if targetPID == observedFocusPID, focusObserver != nil { return }
        detachFocusObserver()
        guard let targetPID else { return }

        let app = appElement(pid: targetPID)
        var observer: AXObserver?
        guard AXObserverCreate(targetPID, focusObserverCallback, &observer) == .success,
              let observer else {
            Diagnostics.log("focus.observe.create-failed pid=\(targetPID) attempt=\(attempt)")
            scheduleFocusObserverRetry(pid: targetPID, attempt: attempt)
            return
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let focused = AXObserverAddNotification(
            observer,
            app,
            kAXFocusedWindowChangedNotification as CFString,
            refcon
        )
        let main = AXObserverAddNotification(
            observer,
            app,
            kAXMainWindowChangedNotification as CFString,
            refcon
        )
        guard focused == .success || main == .success else {
            Diagnostics.log(
                "focus.observe.add-failed pid=\(targetPID) attempt=\(attempt) focused=\(focused.rawValue) main=\(main.rawValue)"
            )
            scheduleFocusObserverRetry(pid: targetPID, attempt: attempt)
            return
        }
        let source = AXObserverGetRunLoopSource(observer)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        focusObserver = observer
        focusObserverSource = source
        observedFocusPID = targetPID
        Diagnostics.log("focus.observe pid=\(targetPID) attempt=\(attempt)")
    }

    /// A freshly switched-to app can refuse AX notifications for a moment,
    /// for example while it is still starting. Retry a few times if it is
    /// still frontmost.
    private func scheduleFocusObserverRetry(pid: pid_t, attempt: Int) {
        guard attempt < Metrics.focusObserverMaxAttempts else { return }
        let generation = focusObserverRetryGeneration
        DispatchQueue.main.asyncAfter(
            deadline: .now() + .milliseconds(Metrics.focusObserverRetryDelayMs)
        ) { [weak self] in
            guard let self,
                  self.focusObservationEnabled,
                  self.focusObserverRetryGeneration == generation
            else { return }
            let target = self.frontmostForeignPID()
            self.attachFocusObserver(to: target, attempt: target == pid ? attempt + 1 : 1)
            // The first sync may have run before the app answered AX.
            if let target, self.observedFocusPID == target {
                self.scheduleFocusSync()
            }
        }
    }

    private func detachFocusObserver() {
        focusObserverRetryGeneration &+= 1
        if let source = focusObserverSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        focusObserverSource = nil
        focusObserver = nil
        observedFocusPID = nil
    }

    private func scheduleFocusSync() {
        guard focusObservationEnabled else { return }
        focusSyncGeneration &+= 1
        let generation = focusSyncGeneration
        DispatchQueue.main.asyncAfter(
            deadline: .now() + .milliseconds(Metrics.focusSyncDelayMs)
        ) { [weak self] in
            guard let self,
                  self.focusObservationEnabled,
                  self.focusSyncGeneration == generation
            else { return }
            self.syncFocusedWindowToCore()
        }
    }

    fileprivate func focusObserverFired() {
        scheduleFocusSync()
    }

    /// Read the window that has focus now and hand it to the core. A frontmost
    /// app other than this one without a focused window clears the value; this
    /// app's own windows are never engine targets, so they clear it too.
    private func syncFocusedWindowToCore() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        let targetPID = frontmostForeignPID()
        // Workspace notifications can arrive before frontmostApplication
        // updates, and self-activated windows may not post one at all.
        // Follow whatever is frontmost now.
        if targetPID != observedFocusPID {
            attachFocusObserver(to: targetPID, attempt: 1)
        }
        var resolved: HoverWindow?
        if let frontmost, let pid = targetPID {
            let app = appElement(pid: pid)
            if let axWindow = axFocusedWindow(of: app),
               let windowID = resolveWindowID(of: axWindow, pid: pid) {
                resolved = HoverWindow(
                    pid: pid,
                    windowId: windowID,
                    bundleId: frontmost.bundleIdentifier ?? "",
                    title: ""
                )
            }
        }
        if !sameWindow(resolved, currentFocused) {
            currentFocused = resolved
            Diagnostics.log("focus.sync \(resolved?.bundleId ?? "none") id=\(resolved?.windowId ?? 0)")
        }
        pushFocusedToCore(resolved)
    }

    private func resolveWindowID(of element: AXUIElement, pid: pid_t) -> CGWindowID? {
        if let identifier = axWindowID(of: element), identifier != 0 {
            return identifier
        }
        // `_AXUIElementGetWindow` is private; without it, match the AX frame
        // against the on-screen window list instead.
        guard let frame = axFrame(of: element),
              let list = CGWindowListCopyWindowInfo(
                  [.optionOnScreenOnly, .excludeDesktopElements],
                  kCGNullWindowID
              ) as? [[String: Any]]
        else { return nil }
        var best: (id: CGWindowID, delta: CGFloat)?
        for info in list {
            let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t ?? 0
            let layer = info[kCGWindowLayer as String] as? Int ?? -1
            guard ownerPID == pid,
                  layer == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { continue }
            let delta = abs(rect.minX - frame.minX)
                + abs(rect.minY - frame.minY)
                + abs(rect.width - frame.width)
                + abs(rect.height - frame.height)
            if best.map({ delta < $0.delta }) ?? true {
                let identifier = info[kCGWindowNumber as String] as? CGWindowID ?? 0
                best = (identifier, delta)
            }
        }
        guard let best, best.id != 0, best.delta <= Metrics.windowMatchTolerance else {
            return nil
        }
        return best.id
    }

    private func sameWindow(_ lhs: HoverWindow?, _ rhs: HoverWindow?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case let (lhs?, rhs?): return lhs.pid == rhs.pid && lhs.windowId == rhs.windowId
        default: return false
        }
    }

    // MARK: - Core bridge

    private func currentHit(at point: CGPoint) -> HoverWindow? {
        var hit = windowUnderPointer(at: point)
        if let newHit = hit,
           newHit.pid != lastHit?.pid || newHit.windowId != lastHit?.windowId {
            hit = enrich(newHit, at: point)
        }
        return hit
    }

    private func callCoreClick(hit: HoverWindow?) -> FocusActionPayload? {
        guard let state else { return nil }
        let hitJSON = encode(hit)
        let raw = hitJSON.withCString {
            takeString(di_focus_mouse_down(state, nowMs(), $0))
        }
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? Core.decoder.decode(FocusActionPayload.self, from: data)
    }

    private func callCore(move: Bool, hit: HoverWindow?, point: CGPoint) -> FocusActionPayload? {        guard let state else { return nil }
        let now = nowMs()
        let hitJSON = encode(hit)
        let raw = hitJSON.withCString { pointer -> String in
            if move {
                return takeString(
                    di_focus_mouse_move(state, Double(point.x), Double(point.y), now, pointer)
                )
            }
            return takeString(di_focus_tick(state, now, pointer))
        }
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? Core.decoder.decode(FocusActionPayload.self, from: data)
    }

    private func pushFocusedToCore(_ window: HoverWindow?) {
        guard let state else { return }
        encode(window).withCString { di_focus_set_focused(state, $0) }
    }

    private func encode(_ window: HoverWindow?) -> String {
        guard let window,
              let data = try? Core.encoder.encode(window),
              let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return text
    }

    private func nowMs() -> UInt64 {
        (DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000
    }

    // MARK: - Deadline timer

    private func scheduleDeadline() {
        cancelDeadline()
        guard let state else { return }
        let now = nowMs()
        let raw = di_focus_next_deadline(state, now)
        guard raw >= 0 else { return }
        var target = UInt64(raw)
        if retryNotBefore > now {
            target = max(target, retryNotBefore)
        }
        let delta = Int(max(0, target - now))

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + .milliseconds(delta))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.deadlineTimer = nil
            let action = self.callCore(move: false, hit: self.lastHit, point: self.lastCursor)
            self.handle(action: action)
        }
        timer.resume()
        deadlineTimer = timer
    }

    private func cancelDeadline() {
        deadlineTimer?.cancel()
        deadlineTimer = nil
    }

    // MARK: - Window discovery

    private func windowUnderPointer(at point: CGPoint) -> HoverWindow? {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        let ownPID = ProcessInfo.processInfo.processIdentifier

        for info in list {
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.contains(point)
            else { continue }

            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            if layer > 0 {
                // The cursor and the Dock's full-screen hit region are always
                // above normal windows; they are not popups.
                let owner = info[kCGWindowOwnerName as String] as? String ?? ""
                if owner == "Window Server" || owner == "Dock" {
                    continue
                }

                // Only a popup-sized window owned by the frontmost app is a
                // menu or popover. Full-screen overlays must not block focus.
                let pid = info[kCGWindowOwnerPID as String] as? Int32 ?? 0
                let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
                let coversScreen = rect.width >= mainDisplaySize.width * 0.95
                    && rect.height >= mainDisplaySize.height * 0.95
                if pid == frontPID && !coversScreen {
                    return nil
                }
                continue
            }
            if layer < 0 {
                continue
            }

            let pid = info[kCGWindowOwnerPID as String] as? Int32 ?? 0
            // A window of this app is the topmost window at the pointer.
            // Do not fall through to whatever is visible behind it.
            guard pid != ownPID else {
                lastHitFrame = nil
                return nil
            }

            let windowID = info[kCGWindowNumber as String] as? UInt32 ?? 0
            let title = (info[kCGWindowName as String] as? String)
                ?? (info[kCGWindowOwnerName as String] as? String)
                ?? ""
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
            lastHitFrame = rect
            return HoverWindow(
                pid: pid,
                windowId: windowID,
                bundleId: bundleID,
                title: title
            )
        }
        lastHitFrame = nil
        return nil
    }

    private func warpPointer(into frame: CGRect?) {
        guard settings.warpX > 0 || settings.warpY > 0, let frame else {
            return
        }
        let x = frame.minX + frame.width * CGFloat(settings.warpX > 0 ? settings.warpX : Metrics.warpCenter)
        let y = frame.minY + frame.height * CGFloat(settings.warpY > 0 ? settings.warpY : Metrics.warpCenter)
        let target = CGPoint(x: x, y: y)
        CGWarpMouseCursorPosition(target)
        lastCursor = target
    }

    private func isWindowChrome(at point: CGPoint) -> Bool {
        let system = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(
            system, Float(point.x), Float(point.y), &element
        ) == .success, let element else {
            return false
        }

        var roleValue: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue)
        if (roleValue as? String) == "AXTitleBar" {
            return true
        }

        var subroleValue: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleValue)
        let subrole = subroleValue as? String ?? ""
        // Documented AX subroles of the traffic-light buttons.
        let windowControls: Set<String> = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton"]
        return windowControls.contains(subrole)
    }

    /// Window titles from CGWindowList need Screen Recording permission. We
    /// already have Accessibility, so fetch the title once per window change
    /// through AX instead of requesting another permission.
    private func enrich(_ window: HoverWindow, at point: CGPoint) -> HoverWindow {
        guard window.title.isEmpty else { return window }
        let system = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(
            system, Float(point.x), Float(point.y), &element
        ) == .success, let element else { return window }

        var windowValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXWindowAttribute as CFString, &windowValue
        ) == .success, let windowValue else { return window }

        guard let axWindow = axElement(windowValue) else { return window }
        var titleValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            axWindow, kAXTitleAttribute as CFString, &titleValue
        ) == .success else { return window }

        var copy = window
        copy.title = titleValue as? String ?? ""
        return copy
    }

    // MARK: - Activation

    /// Read-only diagnostic: which apps accept an AX focus request?
    func probeCapabilities() {
        for application in NSWorkspace.shared.runningApplications
        where application.activationPolicy == .regular {
            let element = appElement(pid: application.processIdentifier)
            var appSettable = DarwinBoolean(false)
            let appError = AXUIElementIsAttributeSettable(
                element,
                kAXFocusedWindowAttribute as CFString,
                &appSettable
            )
            let list = windows(of: application.processIdentifier, refresh: true)
            for window in list.prefix(3) {
                var settable = DarwinBoolean(false)
                let error = AXUIElementIsAttributeSettable(
                    window,
                    kAXFocusedAttribute as CFString,
                    &settable
                )
                let frame = axFrame(of: window)?.debugDescription ?? "no-frame"
                var actions: CFArray?
                let actionError = AXUIElementCopyActionNames(window, &actions)
                let names = (actions as? [String])?.joined(separator: ",") ?? ""
                Diagnostics.log(
                    "axprobe \(application.bundleIdentifier ?? "?") appErr=\(appError.rawValue) appSet=\(appSettable.boolValue) winErr=\(error.rawValue) winSet=\(settable.boolValue) actions=\(actionError.rawValue):\(names) frame=\(frame)"
                )
            }
        }
    }

    @discardableResult
    private func activate(_ window: HoverWindow) -> Bool {
        // Do not pull focus out of a full-screen app (video, presentation).
        if frontmostAppIsFullScreen() {
            Diagnostics.log("activate.skip-fullscreen \(window.bundleId)")
            return true
        }
        guard let application = NSRunningApplication(processIdentifier: window.pid) else {
            axApps.removeValue(forKey: window.pid)
            axWindows.removeValue(forKey: window.pid)
            Diagnostics.log("activate.missing-app pid=\(window.pid)")
            return false
        }

        guard settings.raiseWindow else {
            guard settings.focusWindow else { return true }

            var previousWindowID: CGWindowID?
            if application.isActive {
                var focusedValue: CFTypeRef?
                if AXUIElementCopyAttributeValue(
                    appElement(pid: window.pid),
                    kAXFocusedWindowAttribute as CFString,
                    &focusedValue
                ) == .success, let focusedValue, let focusedWindow = axElement(focusedValue) {
                    previousWindowID = axWindowID(of: focusedWindow)
                }
            }
            if previousWindowID == window.windowId { return true }

            let focused = focusWindowWithoutRaising(
                pid: window.pid,
                windowID: window.windowId,
                previousWindowID: previousWindowID
            )
            if !focused {
                Diagnostics.log("activate.focus-only-failed \(window.bundleId) id=\(window.windowId)")
            }
            return focused
        }

        let activated = application.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])

        let appElement = appElement(pid: window.pid)
        let frontmostError = AXUIElementSetAttributeValue(
            appElement,
            kAXFrontmostAttribute as CFString,
            kCFBooleanTrue
        )

        guard let windowElement = windowElement(app: appElement, matching: window) else {
            Diagnostics.log(
                "activate.no-window \(window.bundleId) id=\(window.windowId) ns=\(activated) active=\(application.isActive) front=\(frontmostError.rawValue)"
            )
            return !settings.focusWindow || application.isActive
        }

        let raiseError = AXUIElementPerformAction(windowElement, kAXRaiseAction as CFString)

        var focusError: AXError = .success
        var mainError: AXError = .success
        if settings.focusWindow {
            focusError = AXUIElementSetAttributeValue(
                windowElement,
                kAXFocusedAttribute as CFString,
                kCFBooleanTrue
            )
            mainError = AXUIElementSetAttributeValue(
                windowElement,
                kAXMainAttribute as CFString,
                kCFBooleanTrue
            )
            _ = AXUIElementSetAttributeValue(
                appElement,
                kAXFocusedWindowAttribute as CFString,
                windowElement
            )
        }

        Diagnostics.log(
            "activate \(window.bundleId) id=\(window.windowId) ns=\(activated) active=\(application.isActive) front=\(frontmostError.rawValue) raise=\(raiseError.rawValue) focus=\(focusError.rawValue) main=\(mainError.rawValue)"
        )
        return focusError == .success
            || mainError == .success
            || raiseError == .success
            || application.isActive
    }

    private func frontmostAppIsFullScreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return false }
        let element = appElement(pid: app.processIdentifier)
        guard let window = axFocusedWindow(of: element) else { return false }
        return axIsFullScreen(window)
    }

    private func appElement(pid: pid_t) -> AXUIElement {
        if let cached = axApps[pid] {
            return cached
        }
        let element = AXUIElementCreateApplication(pid)
        // Never let an unresponsive app block our main thread.
        AXUIElementSetMessagingTimeout(element, Metrics.axMessagingTimeout)
        axApps[pid] = element
        return element
    }

    private func windows(of pid: pid_t, refresh: Bool = false) -> [AXUIElement] {
        if !refresh, let cached = axWindows[pid] {
            return cached
        }
        let app = appElement(pid: pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            app, kAXWindowsAttribute as CFString, &value
        ) == .success, let list = value as? [AXUIElement] else {
            return []
        }
        axWindows[pid] = list
        return list
    }

    private func windowElement(app: AXUIElement, matching window: HoverWindow) -> AXUIElement? {
        // The CGWindowID is exact; title and frame are fallbacks.
        let list = windows(of: window.pid, refresh: true)
        if let match = list.first(where: { axWindowID(of: $0) == window.windowId }) {
            Diagnostics.log("window.match \(window.bundleId) strategy=id")
            return match
        }
        if !window.title.isEmpty,
           let match = list.first(where: { title(of: $0) == window.title }) {
            Diagnostics.log("window.match \(window.bundleId) strategy=title")
            return match
        }
        if let target = lastHitFrame {
            let ranked = list.compactMap { element -> (AXUIElement, CGFloat)? in
                guard let frame = axFrame(of: element) else { return nil }
                let delta = abs(frame.minX - target.minX)
                    + abs(frame.minY - target.minY)
                    + abs(frame.width - target.width)
                    + abs(frame.height - target.height)
                return (element, delta)
            }
            if let best = ranked.min(by: { $0.1 < $1.1 }), best.1 <= Metrics.windowMatchTolerance {
                Diagnostics.log("window.match \(window.bundleId) strategy=frame delta=\(Int(best.1))")
                return best.0
            }
        }
        Diagnostics.log("window.match \(window.bundleId) strategy=first")
        return list.first
    }

    private func title(of element: AXUIElement) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXTitleAttribute as CFString, &value
        ) == .success else { return "" }
        return value as? String ?? ""
    }
}

private func focusObserverCallback(
    observer: AXObserver,
    element: AXUIElement,
    notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let service = Unmanaged<FocusService>.fromOpaque(refcon).takeUnretainedValue()
    service.focusObserverFired()
}

private func focusTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let userInfo {
        let service = Unmanaged<FocusService>.fromOpaque(userInfo).takeUnretainedValue()
        service.handle(type: type, event: event)
    }
    return Unmanaged.passUnretained(event)
}
