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
