import Carbon
import CoreGraphics
import Darwin

private typealias GetProcessFunction = @convention(c) (
    pid_t, UnsafeMutablePointer<ProcessSerialNumber>
) -> OSStatus

private typealias SetFrontProcessFunction = @convention(c) (
    UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32
) -> CGError

private typealias PostEventRecordFunction = @convention(c) (
    UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>
) -> CGError

private let focusFunctions: (
    getProcess: GetProcessFunction,
    setFrontProcess: SetFrontProcessFunction,
    postEvent: PostEventRecordFunction
)? = {
    guard let handle = dlopen(nil, RTLD_NOW),
          let getProcess = dlsym(handle, "GetProcessForPID"),
          let setFrontProcess = dlsym(handle, "_SLPSSetFrontProcessWithOptions"),
          let postEvent = dlsym(handle, "SLPSPostEventRecordTo")
    else { return nil }
    return (
        unsafeBitCast(getProcess, to: GetProcessFunction.self),
        unsafeBitCast(setFrontProcess, to: SetFrontProcessFunction.self),
        unsafeBitCast(postEvent, to: PostEventRecordFunction.self)
    )
}()

/// Uses the SkyLight focus sequence described in AutoRaise's FOCUS_FIRST mode.
/// https://github.com/sbmpost/AutoRaise/blob/master/AutoRaise.mm
func focusWindowWithoutRaising(
    pid: pid_t,
    windowID: CGWindowID,
    previousWindowID: CGWindowID?
) -> Bool {
    guard let focusFunctions, windowID != kCGNullWindowID else { return false }
    var process = ProcessSerialNumber()
    guard focusFunctions.getProcess(pid, &process) == noErr else { return false }

    // SkyLight uses a fixed-size event record with the window ID at offset 0x3c.
    var event = [UInt8](repeating: 0, count: 0xf8)
    event[0x04] = UInt8(event.count)

    if let previousWindowID {
        // For two windows of the same app, send the old window's deactivation
        // before activating the new one. Allow the app to handle the first event.
        event[0x08] = 0x0d
        event[0x8a] = 0x02
        writeWindowID(previousWindowID, to: &event)
        _ = focusFunctions.postEvent(&process, &event)
        usleep(10_000)
        event[0x8a] = 0x01
        writeWindowID(windowID, to: &event)
        _ = focusFunctions.postEvent(&process, &event)
        event[0x8a] = 0
    }

    let userGeneratedActivation: UInt32 = 0x200
    guard focusFunctions.setFrontProcess(&process, windowID, userGeneratedActivation) == .success else {
        return false
    }

    // Make the window key with a pair of window-targeted focus events.
    event[0x3a] = 0x10
    event.replaceSubrange(0x20..<0x30, with: repeatElement(0xff, count: 0x10))
    writeWindowID(windowID, to: &event)
    event[0x08] = 0x01
    let down = focusFunctions.postEvent(&process, &event)
    event[0x08] = 0x02
    let up = focusFunctions.postEvent(&process, &event)
    return down == .success && up == .success
}

private func writeWindowID(_ windowID: CGWindowID, to event: inout [UInt8]) {
    withUnsafeBytes(of: windowID) { bytes in
        event.replaceSubrange(0x3c..<0x40, with: bytes)
    }
}
