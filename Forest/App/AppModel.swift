import AppKit
import AVFoundation
import Observation
import ServiceManagement

/// Turns input events into sounds, applying the user's preferences and the auto-mute rules,
/// and owns every system service Forest uses.
@MainActor @Observable
final class AppModel {
    /// What Forest is doing right now, as the menu's status line shows it.
    enum Status: Equatable {
        case playing(packName: String)
        case off
        case needsPermission
        case mutedForMicrophone
        case mutedInApp(String)
        case noPack
    }

    /// Something that went wrong and that the user should see, keyed by where it happened.
    enum IssueSource: Hashable {
        case audio, packs, keyboardPack, mousePack, shortcut, launchAtLogin, microphone, mutedApps, permission
    }

    let preferences: Preferences
    private(set) var keyboardPacks: [PackInfo] = []
    private(set) var mousePacks: [PackInfo] = []
    private(set) var packFailures: [PackFailure] = []
    private(set) var hasInputPermission = InputMonitor.isPermitted
    private(set) var isMicrophoneInUse = false
    private(set) var frontmostApp: (bundleID: String, name: String)?
    private(set) var launchesAtLogin = SMAppService.mainApp.status == .enabled
    private(set) var issues: [IssueSource: String] = [:]

    @ObservationIgnored private let player = SoundPlayer()
    @ObservationIgnored private var keyboardPack: LoadedPack?
    @ObservationIgnored private var mousePack: LoadedPack?
    @ObservationIgnored private var input: InputMonitor!
    @ObservationIgnored private var microphone: MicrophoneMonitor!
    @ObservationIgnored private var hotKey: HotKey!
    @ObservationIgnored private var permissionTimer: Timer?
    @ObservationIgnored private var previewTask: Task<Void, Never>?

    init(preferences: Preferences = Preferences()) {
        self.preferences = preferences
        input = InputMonitor { [weak self] in self?.handle($0) }
        microphone = MicrophoneMonitor { [weak self] in self?.isMicrophoneInUse = $0 }
        hotKey = HotKey { [weak self] in self?.preferences.isEnabled.toggle() }

        reloadPacks()
        startInput()
        report(.microphone) { try microphone.start() }
        report(.shortcut) { try hotKey.register(preferences.toggleShortcut) }
        observeFrontmostApp()
    }

    var status: Status {
        if !preferences.isEnabled { return .off }
        if !hasInputPermission { return .needsPermission }
        if preferences.muteWhileMicrophoneInUse && isMicrophoneInUse { return .mutedForMicrophone }
        if let app = frontmostApp, preferences.mutedApps.contains(where: { $0.bundleID == app.bundleID }) {
            return .mutedInApp(app.name)
        }
        guard let pack = keyboardPacks.first(where: { $0.id == preferences.keyboardPackID }) else { return .noPack }
        return .playing(packName: pack.config.name)
    }

    var selectedKeyboardPack: PackInfo? { keyboardPacks.first { $0.id == preferences.keyboardPackID } }
    var selectedMousePack: PackInfo? { mousePacks.first { $0.id == preferences.mousePackID } }

    // MARK: - Actions

    /// Switches to a keyboard pack and plays a short phrase so the user hears it.
    func selectKeyboardPack(_ pack: PackInfo) {
        preferences.keyboardPackID = pack.id
        loadSelectedPacks()
        previewKeyboardPack()
    }

    /// Switches to a mouse pack, turns mouse sounds on, and plays one click.
    func selectMousePack(_ pack: PackInfo) {
        preferences.mousePackID = pack.id
        preferences.mouseSoundsEnabled = true
        loadSelectedPacks()
        previewMousePack()
    }

    /// Plays a few keystrokes of the current keyboard pack, whether or not Forest is on.
    func previewKeyboardPack() {
        if let keyboardPack { preview(keyboardPack) }
    }

    /// Plays one click of the current mouse pack, whether or not mouse sounds are on.
    func previewMousePack() {
        if let sample = mousePack?.sounds.defaultPress.randomElement() { play(sample, pan: 0) }
    }

    /// Rescans the built-in packs and the user's pack folder.
    func reloadPacks() {
        report(.packs) {
            keyboardPacks = try PackLibrary.builtIn(.keyboard)
            mousePacks = try PackLibrary.builtIn(.mouse)
            let user = try PackLibrary.userPacks()
            keyboardPacks += user.packs
            packFailures = user.failures
        }
        loadSelectedPacks()
    }

    func setToggleShortcut(_ shortcut: Shortcut?) {
        preferences.toggleShortcut = shortcut
        report(.shortcut) { try hotKey.register(shortcut) }
    }

    func setLaunchesAtLogin(_ enabled: Bool) {
        report(.launchAtLogin) {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    func addMutedApp(at url: URL) {
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else {
            issues[.mutedApps] = "\(url.lastPathComponent) is not an app Forest can recognise."
            return
        }
        guard !preferences.mutedApps.contains(where: { $0.bundleID == bundleID }) else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacing(".app", with: "")
        preferences.mutedApps.append(MutedApp(bundleID: bundleID, name: name))
        issues[.mutedApps] = nil
    }

    func removeMutedApp(_ app: MutedApp) {
        preferences.mutedApps.removeAll { $0.bundleID == app.bundleID }
    }

    func requestInputPermission() {
        InputMonitor.requestPermission()
    }

    // MARK: - Playback

    private func handle(_ event: InputMonitor.Event) {
        guard case .playing = status else { return }
        switch event {
        case .key(let code, let isDown):
            guard isDown || preferences.playsReleaseSounds, let keyboardPack else { return }
            let pool = keyboardPack.sounds.samples(forKeyCode: KeyMap.mechvibesCode(forMacKeyCode: code), isDown: isDown)
            // A pack may define no sound for a key, or no release sounds at all; that key is then silent.
            guard let sample = pool.randomElement() else { return }
            play(sample, pan: preferences.isStereo ? KeyMap.pan(forMacKeyCode: code) : 0)
        case .mouseDown:
            guard preferences.mouseSoundsEnabled, let sample = mousePack?.sounds.defaultPress.randomElement() else { return }
            play(sample, pan: 0)
        }
    }

    private func play(_ sample: AVAudioPCMBuffer, pan: Float) {
        do {
            try player.play(sample, pan: pan, volume: Float(preferences.volume))
            if issues[.audio] != nil { issues[.audio] = nil }
        } catch {
            issues[.audio] = "Forest can't play sound: \(error.localizedDescription)"
        }
    }

    /// A few keystrokes, ending on the space bar, played whether or not Forest is on.
    private func preview(_ pack: LoadedPack) {
        let phrase: [(code: Int?, isDown: Bool, delayMs: Int)] = [
            (nil, true, 0), (nil, false, 95), (nil, true, 70), (nil, false, 90), (57, true, 120), (57, false, 130),
        ]
        previewTask?.cancel()
        previewTask = Task {
            for step in phrase {
                try? await Task.sleep(for: .milliseconds(step.delayMs))
                guard !Task.isCancelled else { return }
                if let sample = pack.sounds.samples(forKeyCode: step.code, isDown: step.isDown).randomElement() {
                    play(sample, pan: 0)
                }
            }
        }
    }

    private func loadSelectedPacks() {
        keyboardPack = load(preferences.keyboardPackID, from: keyboardPacks, issue: .keyboardPack, current: keyboardPack)
        mousePack = load(preferences.mousePackID, from: mousePacks, issue: .mousePack, current: mousePack)
    }

    private func load(_ id: String, from packs: [PackInfo], issue: IssueSource, current: LoadedPack?) -> LoadedPack? {
        guard let info = packs.first(where: { $0.id == id }) else {
            issues[issue] = "The selected sound pack is no longer available. Choose another one."
            return nil
        }
        if let current, current.info == info { return current }
        do {
            let pack = try LoadedPack(info, format: SoundPlayer.format)
            issues[issue] = nil
            return pack
        } catch {
            issues[issue] = "\(info.config.name) could not be loaded: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - System

    /// Starts the event tap now if Input Monitoring is granted, otherwise as soon as it is.
    private func startInput() {
        hasInputPermission = InputMonitor.isPermitted
        guard hasInputPermission else {
            guard permissionTimer == nil else { return }
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, InputMonitor.isPermitted else { return }
                    self.permissionTimer?.invalidate()
                    self.permissionTimer = nil
                    self.startInput()
                }
            }
            return
        }
        report(.permission) { try input.start() }
    }

    private func observeFrontmostApp() {
        let update: @MainActor (NSRunningApplication?) -> Void = { [weak self] app in
            guard let app, let bundleID = app.bundleIdentifier else { return }
            self?.frontmostApp = (bundleID, app.localizedName ?? bundleID)
        }
        update(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { update(app) }
        }
    }

    /// Runs a throwing operation and records its error for the UI, clearing the issue when it succeeds.
    private func report(_ source: IssueSource, _ operation: () throws -> Void) {
        do {
            try operation()
            issues[source] = nil
        } catch {
            issues[source] = error.localizedDescription
        }
    }
}
