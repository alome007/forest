import Testing

/// Requirement: Forest goes quiet for calls and recordings, and for nothing else that holds the microphone open.
@MainActor @Suite struct MicrophoneMonitorTests {
    @Test("calls and recordings mute Forest", arguments: [
        "us.zoom.xos", "com.google.Chrome.helper", "com.apple.WebKit.GPU", "com.apple.QuickTimePlayerX",
    ])
    func appsCount(bundleID: String) {
        #expect(MicrophoneMonitor.isCallOrRecording(bundleID: bundleID))
    }

    @Test("the Siri listener, which can run all day, does not")
    func siriDoesNotCount() {
        #expect(!MicrophoneMonitor.isCallOrRecording(bundleID: "com.apple.CoreSpeech"))
    }

    @Test("processes that are not apps, such as the Android emulator, do not", arguments: ["", nil])
    func nonAppsDoNotCount(bundleID: String?) {
        #expect(!MicrophoneMonitor.isCallOrRecording(bundleID: bundleID))
    }
}
