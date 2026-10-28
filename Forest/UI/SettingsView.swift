import SwiftUI
import UniformTypeIdentifiers

/// Forest's Settings window: a tab per area, each a grouped form in the style of System Settings.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Sounds", systemImage: "speaker.wave.2") { SoundSettings() }
            Tab("Auto-Mute", systemImage: "mic.slash") { AutoMuteSettings() }
            Tab("Packs", systemImage: "shippingbox") { PackSettings() }
        }
        .frame(width: 500)
    }
}

/// Settings tabs share one look: a grouped form sized to its content, so the window fits each tab.
private struct SettingsForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A problem reported by the model, shown as a red line inside the section it belongs to.
private struct IssueText: View {
    @Environment(AppModel.self) private var model
    let source: AppModel.IssueSource

    var body: some View {
        if let message = model.issues[source] {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
    }
}

// MARK: - General

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var preferences = model.preferences
        SettingsForm {
            Section {
                Toggle("Play typing sounds", isOn: $preferences.isEnabled)
                LabeledContent {
                    ShortcutRecorder(shortcut: preferences.toggleShortcut) { model.setToggleShortcut($0) }
                } label: {
                    Text("Keyboard shortcut")
                    Text("Turns sounds on and off from any app.")
                }
                IssueText(source: .shortcut)
                Toggle("Open at login", isOn: Binding(get: { model.launchesAtLogin }, set: { model.setLaunchesAtLogin($0) }))
                IssueText(source: .launchAtLogin)
            }

            Section {
                LabeledContent {
                    if model.hasInputPermission {
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Allow…") {
                            openWindow(id: WindowID.setup)
                            NSApp.activate()
                        }
                    }
                } label: {
                    Text("Input Monitoring")
                    Text("Lets Forest know which key you pressed. It never sees what you type.")
                }
                IssueText(source: .permission)
            } header: {
                Text("Privacy")
            } footer: {
                Text("Forest can’t connect to the internet. macOS blocks it, so nothing you type can leave your Mac.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Sounds

struct SoundSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var preferences = model.preferences
        SettingsForm {
            Section {
                LabeledContent("Volume") {
                    HStack(spacing: 8) {
                        Image(systemName: "speaker.fill")
                        Slider(value: $preferences.volume, in: 0...1)
                            .accessibilityLabel("Volume")
                        Image(systemName: "speaker.wave.3.fill")
                    }
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
                    .frame(width: 220)
                }
                Toggle(isOn: $preferences.playsReleaseSounds) {
                    Text("Play a sound when keys are released")
                    Text("A softer sound, like a real switch springing back.")
                }
                Toggle(isOn: $preferences.isStereo) {
                    Text("Stereo")
                    Text("Keys on the left play from the left speaker, keys on the right from the right. Best with headphones.")
                }
                IssueText(source: .audio)
            }

            Section {
                SoundPicker(
                    title: "Keyboard sound", packs: model.keyboardPacks, selection: model.selectedKeyboardPack,
                    select: model.selectKeyboardPack, play: model.previewKeyboardPack
                )
                IssueText(source: .keyboardPack)
            }

            Section {
                Toggle(isOn: $preferences.mouseSoundsEnabled) {
                    Text("Play a sound when clicking")
                    Text("For the left and right mouse buttons.")
                }
                SoundPicker(
                    title: "Click sound", packs: model.mousePacks, selection: model.selectedMousePack,
                    select: model.selectMousePack, play: model.previewMousePack
                )
                .disabled(!preferences.mouseSoundsEnabled)
                IssueText(source: .mousePack)
            }
        }
    }
}

/// A sound chooser like the "Alert sound" pop-up in System Settings: choosing plays the sound,
/// and the play button plays it again.
private struct SoundPicker: View {
    let title: String
    let packs: [PackInfo]
    let selection: PackInfo?
    let select: (PackInfo) -> Void
    let play: () -> Void

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                Picker(title, selection: Binding(
                    get: { selection?.id ?? "" },
                    set: { id in if let pack = packs.first(where: { $0.id == id }) { select(pack) } }
                )) {
                    ForEach(packs.filter(\.isBuiltIn)) { Text($0.config.name).tag($0.id) }
                    if packs.contains(where: { !$0.isBuiltIn }) {
                        Divider()
                        ForEach(packs.filter { !$0.isBuiltIn }) { Text($0.config.name).tag($0.id) }
                    }
                }
                .labelsHidden()
                .fixedSize()
                Button("Play \(selection?.config.name ?? "sound")", systemImage: "play.fill", action: play)
                    .labelStyle(.iconOnly)
                    .help("Play")
            }
        } label: {
            Text(title)
            if let subtitle = selection?.config.subtitle {
                Text(subtitle)
            }
        }
    }
}

// MARK: - Auto-Mute

struct AutoMuteSettings: View {
    @Environment(AppModel.self) private var model
    @State private var selectedApp: MutedApp.ID?

    var body: some View {
        @Bindable var preferences = model.preferences
        SettingsForm {
            Section {
                Toggle(isOn: $preferences.muteWhileMicrophoneInUse) {
                    Text("Mute while the microphone is in use")
                    Text("Keeps calls and recordings free of typing sounds. Forest only checks whether a microphone is on; it never listens.")
                }
                IssueText(source: .microphone)
            }

            Section {
                if preferences.mutedApps.isEmpty {
                    Text("No apps")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                ForEach(preferences.mutedApps) { app in
                    AppRow(app: app, isSelected: selectedApp == app.id)
                        .onTapGesture { selectedApp = app.id }
                }
                HStack(spacing: 2) {
                    Button("Add App", systemImage: "plus", action: chooseApp)
                        .frame(width: 22, height: 18)
                    Button("Remove App", systemImage: "minus") {
                        if let app = preferences.mutedApps.first(where: { $0.id == selectedApp }) {
                            model.removeMutedApp(app)
                            selectedApp = nil
                        }
                    }
                    .frame(width: 22, height: 18)
                    .disabled(selectedApp == nil)
                    Spacer()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                IssueText(source: .mutedApps)
            } header: {
                Text("Always mute in these apps")
            } footer: {
                Text("Forest stays quiet while one of these apps is in front.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = "Mute"
        if panel.runModal() == .OK, let url = panel.url {
            model.addMutedApp(at: url)
        }
    }
}

/// A muted app with its icon, highlighted when selected for removal.
private struct AppRow: View {
    let app: MutedApp
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 20, height: 20)
            Text(app.name)
            Spacer()
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(isSelected ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.clear))
        )
        .contentShape(Rectangle())
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var icon: NSImage {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else {
            return NSWorkspace.shared.icon(for: .application)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

// MARK: - Packs

struct PackSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let userPacks = model.keyboardPacks.filter { !$0.isBuiltIn }
        SettingsForm {
            Section {
                if userPacks.isEmpty && model.packFailures.isEmpty {
                    Text("No sound packs yet")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                ForEach(userPacks) { pack in
                    LabeledContent(pack.config.name, value: pack.folder.lastPathComponent)
                }
                ForEach(model.packFailures) { failure in
                    LabeledContent {
                        Text(failure.reason)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.trailing)
                    } label: {
                        Label(failure.folderName, systemImage: "exclamationmark.triangle.fill")
                    }
                }
                IssueText(source: .packs)
                HStack {
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.open(PackLibrary.userFolder) }
                    Button("Reload") { model.reloadPacks() }
                }
            } header: {
                Text("Your sound packs")
            } footer: {
                Text("Forest plays Mechvibes sound packs. Put each pack’s folder, with its config.json, in your sound packs folder, then click Reload.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                // A fixed-height box keeps the tab short however many recordings there are.
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(recordings.enumerated()), id: \.element.credit.url) { index, recording in
                            if index > 0 { Divider() }
                            CreditRow(credit: recording.credit, packNames: recording.packNames)
                        }
                    }
                }
                .frame(height: 220)
            } header: {
                Text("Sound credits")
            } footer: {
                Text("All recordings come from freesound.org.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// One recording in the credits: the packs cut from it, its title and author, and a link to its licence page.
    private struct CreditRow: View {
        let credit: Credit
        let packNames: [String]

        var body: some View {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(packNames.formatted(.list(type: .and)))
                    Text("“\(credit.title)” by \(credit.author)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Link(destination: credit.url) {
                    HStack(spacing: 4) {
                        Text(credit.license)
                        Image(systemName: "arrow.up.right.square")
                    }
                }
                .help(credit.url.absoluteString)
            }
            .padding(.vertical, 7)
            // Leaves room for the overlay scroller so it never covers the licence link.
            .padding(.trailing, 10)
            .accessibilityElement(children: .combine)
        }
    }

    /// Each source recording once, with every built-in pack cut from it; some recordings feed two packs.
    private var recordings: [(credit: Credit, packNames: [String])] {
        var order: [Credit] = []
        var packNames: [Credit: [String]] = [:]
        for pack in (model.keyboardPacks + model.mousePacks) where pack.isBuiltIn {
            for credit in pack.config.credits {
                if packNames[credit] == nil { order.append(credit) }
                packNames[credit, default: []].append(pack.config.name)
            }
        }
        return order.map { ($0, packNames[$0, default: []]) }
    }
}
