import SwiftUI

@main
struct ForestApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
                .environment(model)
        } label: {
            Image(systemName: menuBarSymbol)
                .accessibilityLabel("Forest")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(model)
        }

        Window("Set Up Forest", id: WindowID.setup) {
            SetupGuideView()
                .environment(model)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultLaunchBehavior(InputMonitor.isPermitted ? .suppressed : .presented)
    }

    private var menuBarSymbol: String {
        switch model.status {
        case .playing: "keyboard.fill"
        case .needsPermission, .noPack: "keyboard.badge.ellipsis"
        case .off, .mutedForMicrophone, .mutedInApp: "keyboard"
        }
    }
}
