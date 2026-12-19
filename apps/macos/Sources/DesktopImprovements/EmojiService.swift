import AppKit
import ApplicationServices
import Carbon
import Combine
import CoreGraphics
import DICore
import Foundation

/// Global `:shortcode:` expansion (the Mojito behaviour).
///
/// A listen-only key tap builds a small text buffer; when the closing colon
/// arrives the token is looked up in the Rust core and replaced with synthetic
/// backspaces plus a Unicode insertion. Synthetic events carry a marker so the
/// tap ignores its own output.
final class EmojiService: ObservableObject {
    @Published private(set) var running = false

    private var settings = EmojiSettings()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var buffer = ""
    private static let marker: Int64 = 0x4449_454D_4F4A_49 // "DIEMOJI"

    /// Keys that move the insertion point or commit text: the buffer no longer
    /// describes the text around the caret after any of them.
    private static let boundaryKeys: Set<Int64> = [
        36, 48, 51, 53, 76, 115, 116, 117, 119, 121, 123, 124, 125, 126,
    ]

    func apply(settings: EmojiSettings) {
        self.settings = settings
        if settings.enabled {
            start()
        } else {
            stop()
            buffer = ""
        }
    }

    func start() {
        guard eventTap == nil else {
            running = true
            return
        }
        guard AXIsProcessTrusted() else { return }

        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: emojiTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        running = true
    }

    func stop() {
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

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return
        }
        guard type == .keyDown else {
            if type == .leftMouseDown {
                buffer.removeAll()
            }
            return
        }
        guard event.getIntegerValueField(.eventSourceUserData) != Self.marker else {
            return
        }
        // Do not buffer keystrokes typed into password fields or other
        // secure input contexts.
        if IsSecureEventInputEnabled() {
            buffer.removeAll()
            return
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if Self.boundaryKeys.contains(keyCode) {
            buffer.removeAll()
            return
        }

        var length = 0
        var characters = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(
            maxStringLength: 8,
            actualStringLength: &length,
            unicodeString: &characters
        )
        guard length > 0 else { return }

        let typed = String(utf16CodeUnits: characters, count: length)
        buffer.append(typed)
        if buffer.count > 64 {
            buffer = String(buffer.suffix(64))
        }
        guard typed == ":" else { return }
        expandIfPossible()
    }

    private func expandIfPossible() {
        guard let range = buffer.range(
            of: #":[A-Za-z0-9_+\-.]+:$"#,
            options: .regularExpression
        ) else { return }

        let token = String(buffer[range])
        let expanded = Core.expandEmoji(
            token,
            symbols: settings.symbols,
            gifs: settings.gifs
        )
        guard expanded != token else { return }

        replaceLast(token.count, with: expanded)
        buffer.removeSubrange(range)
    }

    private func replaceLast(_ count: Int, with text: String) {
        let source = CGEventSource(stateID: .hidSystemState)

        for _ in 0..<count {
            for keyDown in [true, false] {
                let event = CGEvent(
                    keyboardEventSource: source,
                    virtualKey: 51, // delete
                    keyDown: keyDown
                )
                event?.setIntegerValueField(.eventSourceUserData, value: Self.marker)
                event?.post(tap: .cghidEventTap)
            }
        }

        let utf16 = Array(text.utf16)
        for keyDown in [true, false] {
            let event = CGEvent(
                keyboardEventSource: source,
                virtualKey: 0,
                keyDown: keyDown
            )
            event?.keyboardSetUnicodeString(
                stringLength: utf16.count,
                unicodeString: utf16
            )
            event?.setIntegerValueField(.eventSourceUserData, value: Self.marker)
            event?.post(tap: .cghidEventTap)
        }
    }
}

private func emojiTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let userInfo {
        let service = Unmanaged<EmojiService>.fromOpaque(userInfo).takeUnretainedValue()
        service.handle(type: type, event: event)
    }
    return Unmanaged.passUnretained(event)
}
