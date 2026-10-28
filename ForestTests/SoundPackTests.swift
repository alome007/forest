import Foundation
import Testing

/// Requirements come from Mechvibes' own parsers (src/libs/soundpacks/config-v1.js and config-v2.js),
/// so that community packs load here exactly as they do there.
@Suite struct SoundPackConfigTests {
    private func parse(_ json: String) throws -> PackConfig {
        try PackConfig(data: Data(json.utf8))
    }

    @Test("v2 multi: {a-b} ranges expand into one sample per file, used as a random pool")
    func multiRangesExpand() throws {
        let config = try parse("""
        {"name": "Pandas", "key_define_type": "multi", "version": 2,
         "sound": "GENERIC_R{0-4}.mp3", "soundup": "release/GENERIC.mp3",
         "defines": {"57": "SPACE{1-2}.mp3", "57-up": "release/SPACE.mp3"}}
        """)

        #expect(config.name == "Pandas")
        #expect(config.sounds.defaultPress == (0...4).map { SampleRef(file: "GENERIC_R\($0).mp3") })
        #expect(config.sounds.defaultRelease == [SampleRef(file: "release/GENERIC.mp3")])
        #expect(config.sounds.press[57] == [SampleRef(file: "SPACE1.mp3"), SampleRef(file: "SPACE2.mp3")])
        #expect(config.sounds.release[57] == [SampleRef(file: "release/SPACE.mp3")])
    }

    @Test("v2 multi: keys without their own sound fall back to sound/soundup")
    func multiFallsBackToDefaults() throws {
        let config = try parse("""
        {"name": "P", "key_define_type": "multi", "version": 2,
         "sound": "press.wav", "soundup": "up.wav", "defines": {"57": "space.wav"}}
        """)

        #expect(config.sounds.samples(forKeyCode: 57, isDown: true) == [SampleRef(file: "space.wav")])
        #expect(config.sounds.samples(forKeyCode: 57, isDown: false) == [SampleRef(file: "up.wav")])
        #expect(config.sounds.samples(forKeyCode: 30, isDown: true) == [SampleRef(file: "press.wav")])
        #expect(config.sounds.samples(forKeyCode: nil, isDown: true) == [SampleRef(file: "press.wav")])
    }

    @Test("v1 multi: only defined keys play; `sound` is not a fallback")
    func v1MultiHasNoFallback() throws {
        let config = try parse("""
        {"name": "P", "key_define_type": "multi", "includes_numpad": false,
         "sound": "unused.wav", "defines": {"30": "a.wav", "31": null}}
        """)

        #expect(config.sounds.samples(forKeyCode: 30, isDown: true) == [SampleRef(file: "a.wav")])
        #expect(config.sounds.samples(forKeyCode: 31, isDown: true).isEmpty)
        #expect(config.sounds.samples(forKeyCode: 30, isDown: false).isEmpty)
    }

    @Test("single: defines are [startMs, durationMs] sprites into `sound`; null entries are skipped")
    func singleSprites() throws {
        let config = try parse("""
        {"name": "MX Blue", "key_define_type": "single", "includes_numpad": false,
         "sound": "sound.ogg", "defines": {"1": [1754, 184], "2": null, "57-up": [900, 50]}}
        """)

        #expect(config.sounds.press[1] == [SampleRef(file: "sound.ogg", segment: .init(startMs: 1754, durationMs: 184))])
        #expect(config.sounds.press[2] == nil)
        #expect(config.sounds.release[57] == [SampleRef(file: "sound.ogg", segment: .init(startMs: 900, durationMs: 50))])
        #expect(config.sounds.defaultPress.isEmpty)
    }

    @Test("missing required fields fail loudly instead of loading a silent pack")
    func missingFieldsThrow() {
        #expect(throws: PackConfigError.self) {
            try parse(#"{"key_define_type": "multi", "sound": "a.wav", "defines": {}}"#)
        }
        #expect(throws: PackConfigError.unsupportedDefineType("chord")) {
            try parse(#"{"name": "P", "key_define_type": "chord", "sound": "a.wav", "defines": {}}"#)
        }
    }

    @Test("malformed defines are rejected with the offending key")
    func malformedDefinesThrow() {
        #expect(throws: PackConfigError.invalidDefine(key: "abc")) {
            try parse(#"{"name": "P", "key_define_type": "multi", "sound": "a.wav", "defines": {"abc": "x.wav"}}"#)
        }
        #expect(throws: PackConfigError.invalidDefine(key: "1")) {
            try parse(#"{"name": "P", "key_define_type": "single", "sound": "a.wav", "defines": {"1": "x.wav"}}"#)
        }
        #expect(throws: PackConfigError.invalidRange("k{5-1}.wav")) {
            try parse(#"{"name": "P", "key_define_type": "multi", "sound": "k{5-1}.wav", "defines": {}, "version": 2}"#)
        }
    }

    @Test("Forest's optional metadata (subtitle, credits) is read when present")
    func forestMetadata() throws {
        let config = try parse("""
        {"name": "Walnut", "key_define_type": "multi", "version": 2, "sound": "p{1-2}.wav", "defines": {},
         "subtitle": "Deep tactile",
         "credits": [{"title": "Mechanical Keyboard Cherry MX Brown", "author": "majod",
                      "license": "CC0", "url": "https://freesound.org/s/400167/"}]}
        """)

        #expect(config.subtitle == "Deep tactile")
        #expect(config.credits.map(\.author) == ["majod"])
    }
}

@Suite struct BuiltInPackTests {
    @Test("every built-in pack parses, credits its recordings, and every file it names exists")
    func builtInPacksAreComplete() throws {
        let packs = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Packs")
        for kind in ["Keyboard", "Mouse"] {
            let order = try JSONDecoder().decode([String].self, from: Data(contentsOf: packs.appending(path: "\(kind)/index.json")))
            #expect(!order.isEmpty)
            for name in order {
                let folder = packs.appending(path: "\(kind)/\(name)")
                let config = try PackConfig(data: Data(contentsOf: folder.appending(path: "config.json")))
                let sounds = config.sounds
                let refs = Array(sounds.press.values.joined()) + Array(sounds.release.values.joined())
                    + sounds.defaultPress + sounds.defaultRelease
                #expect(!sounds.defaultPress.isEmpty, "\(name) has no default press sound")
                #expect(!config.credits.isEmpty, "\(name) credits no recording")
                for ref in refs {
                    #expect(FileManager.default.fileExists(atPath: folder.appending(path: ref.file).path), "\(name) is missing \(ref.file)")
                }
            }
        }
    }
}

@Suite struct KeyMapTests {
    @Test("macOS keycodes translate to the Mechvibes (libuiohook) codes packs are written against")
    func macToMechvibes() {
        #expect(KeyMap.mechvibesCode(forMacKeyCode: 0x31) == 57)   // Space
        #expect(KeyMap.mechvibesCode(forMacKeyCode: 0x24) == 28)   // Return
        #expect(KeyMap.mechvibesCode(forMacKeyCode: 0x33) == 14)   // Delete (backspace)
        #expect(KeyMap.mechvibesCode(forMacKeyCode: 0x00) == 30)   // A
        #expect(KeyMap.mechvibesCode(forMacKeyCode: 0x7E) == 57416) // Up arrow
    }

    @Test("stereo pan puts left-hand keys left and right-hand keys right")
    func panFollowsKeyboardPosition() {
        #expect(KeyMap.pan(forMacKeyCode: 0x00) < -0.3)  // A
        #expect(KeyMap.pan(forMacKeyCode: 0x25) > 0.3)   // L
        #expect(abs(KeyMap.pan(forMacKeyCode: 0x31)) < 0.15) // Space sits in the middle
        #expect(KeyMap.pan(forMacKeyCode: 0x7B) > 0.5)   // Left arrow is still on the right side of the board
    }
}
