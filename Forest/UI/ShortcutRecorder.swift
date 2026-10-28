import Carbon.HIToolbox
import SwiftUI

/// A shortcut field like the ones in System Settings' Keyboard Shortcuts: click it, then press a new combination.
struct ShortcutRecorder: View {
    let shortcut: Shortcut?
    let onChange: (Shortcut?) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?
    @State private var needsModifier = false

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .foregroundStyle(shortcut == nil || isRecording ? .secondary : .primary)
                .frame(maxWidth: .infinity)
            if shortcut != nil && !isRecording {
                Button("Clear Shortcut", systemImage: "xmark.circle.fill") { onChange(nil) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(width: 140, height: 22)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(isRecording ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isRecording ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { isRecording ? stopRecording() : startRecording() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Keyboard shortcut")
        .accessibilityValue(shortcut.map { $0.symbols.joined() } ?? "None")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isRecording ? stopRecording() : startRecording() }
        .help(needsModifier ? "Include ⌘ or ⌃ so the shortcut doesn’t fire while you type." : "Click to record a new shortcut. Press Esc to cancel.")
        .onDisappear(perform: stopRecording)
    }

    private var label: String {
        if isRecording { return needsModifier ? "Add ⌘ or ⌃" : "Type Shortcut" }
        return shortcut.map { $0.symbols.joined() } ?? "Record Shortcut"
    }

    private func startRecording() {
        isRecording = true
        needsModifier = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
            } else if let shortcut = Shortcut(event: event) {
                onChange(shortcut)
                stopRecording()
            } else {
                needsModifier = true
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        needsModifier = false
    }
}

extension Shortcut {
    /// A shortcut from a key press, or `nil` without ⌘ or ⌃: a global shortcut made only of ⌥ or ⇧
    /// would fire while typing ordinary text.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) || flags.contains(.control) else { return nil }
        var modifiers = 0
        if flags.contains(.command) { modifiers |= cmdKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        let label = Self.specialKeyLabels[Int(event.keyCode)]
            ?? event.charactersIgnoringModifiers?.uppercased()
            ?? "Key \(event.keyCode)"
        self.init(keyCode: UInt32(event.keyCode), carbonModifiers: UInt32(modifiers), keyLabel: label)
    }

    private static let specialKeyLabels: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
}
