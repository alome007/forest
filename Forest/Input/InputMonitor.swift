import CoreGraphics
import Foundation

/// Watches key and mouse-button events system-wide through a listen-only event tap.
///
/// A listen-only tap can neither change nor block input, and Forest reads only the keycode: never the
/// character typed. macOS withholds key events entirely while an app holds Secure Input (password fields).
@MainActor
final class InputMonitor {
    enum Event: Equatable {
        case key(code: UInt16, isDown: Bool)
        case mouseDown
    }

    enum MonitorError: Error, LocalizedError {
        case tapUnavailable

        var errorDescription: String? {
            "macOS refused to deliver key events. Check that Forest is allowed under Input Monitoring."
        }
    }

    /// Whether the user has granted Input Monitoring.
    static var isPermitted: Bool { CGPreflightListenEventAccess() }

    /// Shows macOS's Input Monitoring prompt, or adds Forest to the list in System Settings.
    static func requestPermission() {
        CGRequestListenEventAccess()
    }

    var isRunning: Bool { tap != nil }

    private let onEvent: (Event) -> Void
    private var tap: CFMachPort?

    init(onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
    }

    /// Starts receiving events on the main run loop.
    func start() throws {
        guard tap == nil else { return }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: Self.callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            throw MonitorError.tapUnavailable
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        self.tap = tap
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        if let refcon {
            let monitor = Unmanaged<InputMonitor>.fromOpaque(refcon).takeUnretainedValue()
            let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let flags = event.flags
            // The tap's run loop source is on the main run loop, so this always runs on the main thread.
            MainActor.assumeIsolated {
                monitor.handle(type, code: code, isRepeat: isRepeat, flags: flags)
            }
        }
        return Unmanaged.passUnretained(event)
    }

    private func handle(_ type: CGEventType, code: UInt16, isRepeat: Bool, flags: CGEventFlags) {
        switch type {
        case .keyDown where !isRepeat:
            onEvent(.key(code: code, isDown: true))
        case .keyUp:
            onEvent(.key(code: code, isDown: false))
        case .flagsChanged:
            if code == Self.capsLock {
                // Caps Lock reports one flag toggle per press and no release.
                onEvent(.key(code: code, isDown: true))
            } else if let mask = Self.modifierMasks[code] {
                onEvent(.key(code: code, isDown: flags.rawValue & mask != 0))
            }
        case .leftMouseDown, .rightMouseDown:
            onEvent(.mouseDown)
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        default:
            break
        }
    }

    private static let capsLock: UInt16 = 0x39

    /// Modifiers arrive as flag changes. These device-specific bits (IOLLEvent.h) tell left from right,
    /// so releasing one Shift while holding the other still reads as a release.
    private static let modifierMasks: [UInt16: UInt64] = [
        0x3B: 0x0000_0001, 0x38: 0x0000_0002, 0x3C: 0x0000_0004, 0x37: 0x0000_0008,
        0x36: 0x0000_0010, 0x3A: 0x0000_0020, 0x3D: 0x0000_0040, 0x3E: 0x0000_2000,
        0x3F: CGEventFlags.maskSecondaryFn.rawValue,
    ]
}
