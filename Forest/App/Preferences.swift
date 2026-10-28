import Carbon.HIToolbox
import Foundation
import Observation

/// A global keyboard shortcut: a macOS virtual keycode, Carbon modifier flags, and the key's printed label.
struct Shortcut: Codable, Equatable, Sendable {
    let keyCode: UInt32
    let carbonModifiers: UInt32
    let keyLabel: String

    static let defaultToggle = Shortcut(
        keyCode: UInt32(kVK_ANSI_E), carbonModifiers: UInt32(controlKey | optionKey), keyLabel: "E"
    )

    /// Modifier symbols in macOS's standard order followed by the key, such as ["⌃", "⌥", "E"].
    var symbols: [String] {
        let modifiers: [(Int, String)] = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return modifiers.filter { carbonModifiers & UInt32($0.0) != 0 }.map(\.1) + [keyLabel]
    }
}

/// An app in which Forest always stays silent.
struct MutedApp: Codable, Equatable, Identifiable, Sendable {
    let bundleID: String
    let name: String
    var id: String { bundleID }
}

/// The user's settings, saved to UserDefaults as soon as they change.
@MainActor @Observable
final class Preferences {
    var isEnabled: Bool { didSet { defaults.set(isEnabled, forKey: Key.isEnabled) } }
    var volume: Double { didSet { defaults.set(volume, forKey: Key.volume) } }
    var playsReleaseSounds: Bool { didSet { defaults.set(playsReleaseSounds, forKey: Key.playsReleaseSounds) } }
    var isStereo: Bool { didSet { defaults.set(isStereo, forKey: Key.isStereo) } }
    var keyboardPackID: String { didSet { defaults.set(keyboardPackID, forKey: Key.keyboardPackID) } }
    var mouseSoundsEnabled: Bool { didSet { defaults.set(mouseSoundsEnabled, forKey: Key.mouseSoundsEnabled) } }
    var mousePackID: String { didSet { defaults.set(mousePackID, forKey: Key.mousePackID) } }
    var muteWhileMicrophoneInUse: Bool {
        didSet { defaults.set(muteWhileMicrophoneInUse, forKey: Key.muteWhileMicrophoneInUse) }
    }
    var mutedApps: [MutedApp] { didSet { store(mutedApps, forKey: Key.mutedApps) } }
    var toggleShortcut: Shortcut? { didSet { store(toggleShortcut, forKey: Key.toggleShortcut) } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.isEnabled: true,
            Key.volume: 0.7,
            Key.playsReleaseSounds: true,
            Key.isStereo: false,
            Key.keyboardPackID: "Keyboard/hako-violet",
            Key.mouseSoundsEnabled: false,
            Key.mousePackID: "Mouse/office",
            Key.muteWhileMicrophoneInUse: true,
        ])
        isEnabled = defaults.bool(forKey: Key.isEnabled)
        volume = defaults.double(forKey: Key.volume)
        playsReleaseSounds = defaults.bool(forKey: Key.playsReleaseSounds)
        isStereo = defaults.bool(forKey: Key.isStereo)
        keyboardPackID = defaults.string(forKey: Key.keyboardPackID)!
        mouseSoundsEnabled = defaults.bool(forKey: Key.mouseSoundsEnabled)
        mousePackID = defaults.string(forKey: Key.mousePackID)!
        muteWhileMicrophoneInUse = defaults.bool(forKey: Key.muteWhileMicrophoneInUse)
        mutedApps = Self.load([MutedApp].self, from: defaults, forKey: Key.mutedApps) ?? []
        // A missing value means "never set" and gets the default; a cleared shortcut is stored as JSON null.
        toggleShortcut = defaults.object(forKey: Key.toggleShortcut) == nil
            ? .defaultToggle
            : Self.load(Shortcut?.self, from: defaults, forKey: Key.toggleShortcut) ?? nil
    }

    private func store<T: Encodable>(_ value: T, forKey key: String) {
        // Encoding these plain structs cannot fail; a failure here is a programming error.
        defaults.set(try! JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, from defaults: UserDefaults, forKey key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private enum Key {
        static let isEnabled = "isEnabled"
        static let volume = "volume"
        static let playsReleaseSounds = "playsReleaseSounds"
        static let isStereo = "isStereo"
        static let keyboardPackID = "keyboardPackID"
        static let mouseSoundsEnabled = "mouseSoundsEnabled"
        static let mousePackID = "mousePackID"
        static let muteWhileMicrophoneInUse = "muteWhileMicrophoneInUse"
        static let mutedApps = "mutedApps"
        static let toggleShortcut = "toggleShortcut"
    }
}
