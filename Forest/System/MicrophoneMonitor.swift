import CoreAudio
import Foundation

/// Reports whether another app is on a call or recording.
///
/// It asks Core Audio which processes are running audio input; it never opens a microphone itself.
@MainActor
final class MicrophoneMonitor {
    enum MonitorError: Error, LocalizedError {
        case coreAudio(OSStatus)

        var errorDescription: String? {
            switch self {
            case .coreAudio(let status): "Forest can't check whether the microphone is in use (Core Audio error \(status))."
            }
        }
    }

    /// The "Hey Siri" listener. It can hold the microphone open all day without anyone being on a call.
    private static let siriListener = "com.apple.CoreSpeech"

    private(set) var isInUse = false
    private let onChange: (Bool) -> Void
    private var watched: Set<AudioObjectID> = []

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
    }

    func start() throws {
        var address = Self.address(kAudioHardwarePropertyProcessObjectList)
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        guard status == noErr else { throw MonitorError.coreAudio(status) }
        refresh()
    }

    /// Whether a process with the microphone open is an app the user would want typing sounds kept out of.
    ///
    /// Processes without a bundle identifier are not apps. The Android emulator is one, and it keeps the
    /// microphone open for as long as it runs.
    static func isCallOrRecording(bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return bundleID != siriListener
    }

    private func refresh() {
        let processes = Self.processObjects()
        // Each process reports separately when its input starts or stops.
        for process in processes where !watched.contains(process) {
            var address = Self.address(kAudioProcessPropertyIsRunningInput)
            AudioObjectAddPropertyListenerBlock(process, &address, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        watched = Set(processes)

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let inUse = processes.contains { process in
            Self.value(kAudioProcessPropertyIsRunningInput, of: process, as: UInt32.self) == 1
                && Self.value(kAudioProcessPropertyPID, of: process, as: pid_t.self) != ownPID
                && Self.isCallOrRecording(bundleID: Self.bundleID(of: process))
        }
        if inUse != isInUse {
            isInUse = inUse
            onChange(inUse)
        }
    }

    private static func processObjects() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return objects
    }

    private static func bundleID(of process: AudioObjectID) -> String? {
        value(kAudioProcessPropertyBundleID, of: process, as: Unmanaged<CFString>.self)?.takeRetainedValue() as String?
    }

    private static func value<T>(_ selector: AudioObjectPropertySelector, of object: AudioObjectID, as _: T.Type) -> T? {
        var address = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { pointer.deallocate() }
        // A process can exit between listing and reading; it then simply isn't recording.
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer) == noErr else { return nil }
        return pointer.pointee
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
    }
}
