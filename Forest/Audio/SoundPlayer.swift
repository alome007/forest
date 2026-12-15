import AVFoundation

/// Plays decoded samples with low latency. Keystrokes overlap, so each one gets its own voice and pan position.
@MainActor
final class SoundPlayer {
    /// Every pack is decoded to this format once, so playback never converts.
    static let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!

    private let engine = AVAudioEngine()
    private let voices: [AVAudioPlayerNode]
    private var nextVoice = 0
    private var idleTimer: Timer?

    init(voiceCount: Int = 16) {
        voices = (0..<voiceCount).map { _ in AVAudioPlayerNode() }
        for voice in voices {
            engine.attach(voice)
            engine.connect(voice, to: engine.mainMixerNode, format: Self.format)
        }
        engine.prepare()
    }

    /// Plays one sample now. `pan` runs from -1 (left) to 1 (right); `volume` from 0 to 1.
    func play(_ buffer: AVAudioPCMBuffer, pan: Float, volume: Float) throws {
        // The engine may also have been stopped by macOS when the output device changed; starting it again
        // picks up the new device. Voices still claim to be playing after that but make no sound, so they
        // have to be stopped for the check below to start them again.
        if !engine.isRunning {
            voices.forEach { $0.stop() }
            try engine.start()
        }
        let voice = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count
        voice.pan = pan
        voice.volume = volume
        voice.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !voice.isPlaying {
            voice.play()
        }
        scheduleIdlePause()
    }

    /// Releases the audio hardware after a quiet spell, so an idle Forest costs no CPU or battery.
    private func scheduleIdlePause() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.pause() }
        }
    }
}
