import Carbon.HIToolbox
import Foundation

/// A system-wide shortcut registered through Carbon, which works in any app and needs no permission.
@MainActor
final class HotKey {
    enum HotKeyError: Error, LocalizedError {
        case unavailable(OSStatus)

        var errorDescription: String? {
            switch self {
            case .unavailable(let status) where status == eventHotKeyExistsErr:
                "Another app already uses this shortcut."
            case .unavailable(let status):
                "macOS would not register this shortcut (error \(status))."
            }
        }
    }

    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(action: @escaping () -> Void) {
        self.action = action
    }

    /// Replaces the registered shortcut; `nil` removes it.
    func register(_ shortcut: Shortcut?) throws {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard let shortcut else { return }
        try installHandlerIfNeeded()

        let id = EventHotKeyID(signature: OSType(0x4652_5354), id: 1) // "FRST"
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &ref
        )
        guard status == noErr, let ref else { throw HotKeyError.unavailable(status) }
        hotKey = ref
    }

    private func installHandlerIfNeeded() throws {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
                // Carbon delivers application events on the main thread.
                MainActor.assumeIsolated { hotKey.action() }
                return noErr
            },
            1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        guard status == noErr else { throw HotKeyError.unavailable(status) }
    }
}
