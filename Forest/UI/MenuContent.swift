import SwiftUI

/// The panel that drops down from the menu bar icon, laid out like macOS's Sound and Wi-Fi menus.
struct MenuContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var secureInput = SecureInput.State.off

    /// Above this many packs the list scrolls instead of growing the panel past the screen.
    private let maxVisiblePacks = 10

    var body: some View {
        @Bindable var preferences = model.preferences
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Forest")
                    .font(.headline)
                Spacer()
                Toggle("Play sounds", isOn: $preferences.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            .padding(.horizontal, MenuMetrics.rowInset)
            .padding(.vertical, 4)

            statusRows

            MenuDivider()
            MenuSectionHeader("Volume")
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill")
                Slider(value: $preferences.volume, in: 0...1)
                    .controlSize(.small)
                    .accessibilityLabel("Volume")
                Image(systemName: "speaker.wave.3.fill")
            }
            .foregroundStyle(.secondary)
            .imageScale(.small)
            .padding(.horizontal, MenuMetrics.rowInset)
            .padding(.vertical, 4)

            MenuDivider()
            MenuSectionHeader("Keyboard")
            keyboardRows

            MenuDivider()
            MenuSectionHeader(title: "Mouse Clicks") {
                Toggle("Mouse click sounds", isOn: $preferences.mouseSoundsEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
            if preferences.mouseSoundsEnabled {
                ForEach(model.mousePacks) { pack in
                    MenuRow(
                        symbol: "computermouse.fill", title: pack.config.name, detail: pack.config.subtitle,
                        isSelected: pack.id == preferences.mousePackID
                    ) { model.selectMousePack(pack) }
                }
            }

            MenuDivider()
            MenuItemButton("Forest Settings…") {
                NSApp.activate()
                openSettings()
            }
            .keyboardShortcut(",")
            MenuItemButton("Quit Forest") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 6)
        .frame(width: 300)
        .task {
            // Secure Input has no change notification, so check it while the panel is open.
            while !Task.isCancelled {
                secureInput = SecureInput.state
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder
    private var keyboardRows: some View {
        let rows = ForEach(model.keyboardPacks) { pack in
            MenuRow(
                symbol: "keyboard.fill", title: pack.config.name, detail: pack.config.subtitle,
                isSelected: pack.id == model.preferences.keyboardPackID
            ) { model.selectKeyboardPack(pack) }
        }
        if model.keyboardPacks.count > maxVisiblePacks {
            ScrollView { VStack(spacing: 0) { rows } }
                .frame(height: CGFloat(maxVisiblePacks) * (MenuMetrics.badgeSize + 6))
        } else {
            rows
        }
    }

    /// Why Forest is quiet, when it's on but not playing, and anything that went wrong.
    @ViewBuilder
    private var statusRows: some View {
        switch model.status {
        case .needsPermission:
            MenuRow(symbol: "hand.raised.fill", title: "Allow Input Monitoring…") {
                openWindow(id: WindowID.setup)
                NSApp.activate()
            }
        case .mutedForMicrophone:
            MenuRow(symbol: "mic.fill", title: "Muted while the microphone is on")
        case .mutedInApp(let app):
            MenuRow(symbol: "speaker.slash.fill", title: "Muted in \(app)")
        case .playing, .off, .noPack:
            EmptyView()
        }
        if case .on(let appName) = secureInput, model.preferences.isEnabled {
            MenuRow(symbol: "lock.fill", title: "Silent while \(appName ?? "an app") uses Secure Input")
        }
        ForEach([AppModel.IssueSource.audio, .keyboardPack, .mousePack, .permission], id: \.self) { source in
            if let issue = model.issues[source] {
                MenuRow(symbol: "exclamationmark.triangle.fill", title: issue, symbolColor: .orange)
            }
        }
    }
}
