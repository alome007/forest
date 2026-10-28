import SwiftUI

/// Identifiers for Forest's windows, shared by the scenes that declare them and the buttons that open them.
enum WindowID {
    static let setup = "setup"
}

/// First-run sheet for the one permission Forest needs, in the style of macOS's own permission prompts.
struct SetupGuideView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow

    private static let inputMonitoringSettings =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text("Allow Forest to hear your keyboard")
                    .font(.title3.weight(.semibold))
                Text("Forest needs Input Monitoring to know when you press a key. It only learns which key, never what you type, and it can’t connect to the internet.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)

            if model.hasInputPermission {
                Label("Input Monitoring is on", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button("Done") { dismissWindow(id: WindowID.setup) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Open Privacy & Security") {
                    model.requestInputPermission()
                    NSWorkspace.shared.open(Self.inputMonitoringSettings)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                Text("Turn on Forest under Input Monitoring. It starts playing right away.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(width: 380)
        .onAppear { NSApp.activate() }
    }
}
