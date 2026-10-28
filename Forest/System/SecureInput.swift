import AppKit
import Carbon.HIToolbox
import IOKit

/// macOS Secure Input: while any app holds it, key events reach no one else, so Forest is silent.
///
/// Password fields turn it on briefly; an app that forgets to turn it off silences Forest everywhere.
enum SecureInput {
    enum State: Equatable {
        case off
        /// `appName` is nil when macOS doesn't say which app holds it.
        case on(appName: String?)
    }

    static var state: State {
        guard IsSecureEventInputEnabled() else { return .off }
        return .on(appName: owningPID.flatMap { NSRunningApplication(processIdentifier: $0)?.localizedName })
    }

    /// The WindowServer records the holder per login session in the I/O Registry, as `ioreg -l` shows.
    private static var owningPID: pid_t? {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        let property = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)
        guard let sessions = property?.takeRetainedValue() as? [[String: Any]] else { return nil }
        return sessions.lazy.compactMap { $0["kCGSSessionSecureInputPID"] as? Int }.first.map { pid_t($0) }
    }
}
