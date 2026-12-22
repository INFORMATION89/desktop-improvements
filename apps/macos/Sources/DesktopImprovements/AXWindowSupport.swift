import ApplicationServices
import CoreGraphics
import Foundation

private typealias AXGetWindowFunction = @convention(c) (
    AXUIElement, UnsafeMutablePointer<CGWindowID>
) -> AXError

private let axGetWindowFunction: AXGetWindowFunction? = {
    guard let handle = dlopen(nil, RTLD_NOW),
          let symbol = dlsym(handle, "_AXUIElementGetWindow")
    else { return nil }
    return unsafeBitCast(symbol, to: AXGetWindowFunction.self)
}()

/// The `CGWindowID` behind an Accessibility window element, when the private
/// (but long-stable) `_AXUIElementGetWindow` symbol is available.
func axWindowID(of element: AXUIElement) -> CGWindowID? {
    guard let axGetWindowFunction else { return nil }
    var identifier: CGWindowID = 0
    return axGetWindowFunction(element, &identifier) == .success ? identifier : nil
}

/// Checked downcast of a raw Accessibility attribute value.
///
/// Swift refuses `as?` for Core Foundation types, so verify the type id and
/// then reinterpret the pointer.
func axElement(_ value: CFTypeRef) -> AXUIElement? {
    guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return unsafeBitCast(value, to: AXUIElement.self)
}

func axValue(_ value: CFTypeRef) -> AXValue? {
    guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    return unsafeBitCast(value, to: AXValue.self)
}

/// Position and size of an AX element, in AX (top-left) coordinates.
func axFrame(of element: AXUIElement) -> CGRect? {
    var positionValue: CFTypeRef?
    var sizeValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        element, kAXPositionAttribute as CFString, &positionValue
    ) == .success,
        AXUIElementCopyAttributeValue(
            element, kAXSizeAttribute as CFString, &sizeValue
        ) == .success,
        let positionValue, let sizeValue,
        let position = axValue(positionValue),
        let sizeAX = axValue(sizeValue)
    else { return nil }

    var point = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(position, .cgPoint, &point),
          AXValueGetValue(sizeAX, .cgSize, &size)
    else { return nil }
    return CGRect(origin: point, size: size)
}

/// The focused (or main) window of an app element.
func axFocusedWindow(of app: AXUIElement) -> AXUIElement? {
    for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, attribute as CFString, &value) == .success,
           let value, let window = axElement(value) {
            return window
        }
    }
    return nil
}

/// AXFullScreen is documented but has no C constant on every SDK.
func axIsFullScreen(_ window: AXUIElement) -> Bool {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        window, "AXFullScreen" as CFString, &value
    ) == .success else { return false }
    return value as? Bool ?? false
}
