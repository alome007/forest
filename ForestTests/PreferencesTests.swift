import Foundation
import Testing

/// Requirement: every setting survives a relaunch, and a cleared shortcut stays cleared rather than
/// coming back as the default.
@MainActor @Suite struct PreferencesTests {
    private func freshDefaults() -> UserDefaults {
        let name = "ForestTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("first launch uses the documented defaults")
    func defaultsOnFirstLaunch() {
        let preferences = Preferences(defaults: freshDefaults())
        #expect(preferences.isEnabled)
        #expect(preferences.playsReleaseSounds)
        #expect(!preferences.mouseSoundsEnabled)
        #expect(preferences.keyboardPackID == "Keyboard/hako-violet")
        #expect(preferences.toggleShortcut == .defaultToggle)
    }

    @Test("changes are saved and read back by the next launch")
    func changesPersist() {
        let defaults = freshDefaults()
        let preferences = Preferences(defaults: defaults)
        preferences.volume = 0.3
        preferences.isStereo = true
        preferences.keyboardPackID = "Keyboard/mx-red"
        preferences.mutedApps = [MutedApp(bundleID: "us.zoom.xos", name: "zoom.us")]

        let relaunched = Preferences(defaults: defaults)
        #expect(relaunched.volume == 0.3)
        #expect(relaunched.isStereo)
        #expect(relaunched.keyboardPackID == "Keyboard/mx-red")
        #expect(relaunched.mutedApps.map(\.bundleID) == ["us.zoom.xos"])
    }

    @Test("a cleared shortcut stays cleared after relaunch")
    func clearedShortcutPersists() {
        let defaults = freshDefaults()
        Preferences(defaults: defaults).toggleShortcut = nil
        #expect(Preferences(defaults: defaults).toggleShortcut == nil)
    }
}
