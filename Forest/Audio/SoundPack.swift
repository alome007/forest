import AVFoundation

/// Whether a pack sounds like a keyboard or a mouse; built-in packs live in `Packs/<kind>/`.
enum PackKind: String, Sendable {
    case keyboard = "Keyboard"
    case mouse = "Mouse"
}

/// A sound pack on disk and its parsed config. Audio is decoded only when the pack is chosen.
struct PackInfo: Identifiable, Equatable, Sendable {
    let id: String
    let folder: URL
    let config: PackConfig
    let isBuiltIn: Bool
}

/// A user pack that could not be loaded, shown in Settings so a broken pack is never silently skipped.
struct PackFailure: Identifiable, Equatable, Sendable {
    let folderName: String
    let reason: String
    var id: String { folderName }
}

/// Why a pack's audio could not be decoded.
enum SoundPackError: Error, LocalizedError {
    case missingFile(String)
    case fileOutsidePack(String)
    case segmentOutOfRange(String)
    case unreadableAudio(String, underlying: Error)

    var errorDescription: String? {
        switch self {
        case .missingFile(let file): "\"\(file)\" is missing from the pack."
        case .fileOutsidePack(let file): "\"\(file)\" points outside the pack's folder."
        case .segmentOutOfRange(let file): "A key's segment runs past the end of \"\(file)\"."
        case .unreadableAudio(let file, let underlying): "\"\(file)\" could not be read: \(underlying.localizedDescription)"
        }
    }
}

/// Finds the built-in packs and the packs the user has put in their own folder.
enum PackLibrary {
    /// Where users drop their own packs: one folder per pack, each with a Mechvibes `config.json`.
    ///
    /// The app is sandboxed, so this resolves inside its container in `~/Library/Containers`.
    static var userFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Packs", directoryHint: .isDirectory)
    }

    /// The packs shipped in the app bundle, in the order listed by `Packs/<kind>/index.json`.
    ///
    /// A broken built-in pack is a build defect, so this throws rather than skipping it.
    static func builtIn(_ kind: PackKind, in bundle: Bundle = .main) throws -> [PackInfo] {
        let root = try builtInRoot(in: bundle).appending(path: kind.rawValue, directoryHint: .isDirectory)
        let order = try JSONDecoder().decode([String].self, from: Data(contentsOf: root.appending(path: "index.json")))
        return try order.map { name in
            let folder = root.appending(path: name, directoryHint: .isDirectory)
            let config = try PackConfig(data: Data(contentsOf: folder.appending(path: "config.json")))
            return PackInfo(id: "\(kind.rawValue)/\(name)", folder: folder, config: config, isBuiltIn: true)
        }
    }

    /// Every folder in ``userFolder`` with a usable `config.json`, sorted by name, plus the ones that failed.
    static func userPacks() throws -> (packs: [PackInfo], failures: [PackFailure]) {
        try FileManager.default.createDirectory(at: userFolder, withIntermediateDirectories: true)
        let folders = try FileManager.default.contentsOfDirectory(
            at: userFolder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ).filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }

        var packs: [PackInfo] = []
        var failures: [PackFailure] = []
        for folder in folders {
            do {
                let config = try PackConfig(data: Data(contentsOf: folder.appending(path: "config.json")))
                packs.append(PackInfo(id: "user/\(folder.lastPathComponent)", folder: folder, config: config, isBuiltIn: false))
            } catch {
                failures.append(PackFailure(folderName: folder.lastPathComponent, reason: error.localizedDescription))
            }
        }
        packs.sort { $0.config.name.localizedStandardCompare($1.config.name) == .orderedAscending }
        return (packs, failures)
    }

    private static func builtInRoot(in bundle: Bundle) throws -> URL {
        guard let url = bundle.url(forResource: "Packs", withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "The app bundle has no Packs folder."])
        }
        return url
    }
}

/// A pack with every sample decoded into memory in the player's format, so a keystroke never touches the disk.
struct LoadedPack {
    let info: PackInfo
    let sounds: KeySounds<AVAudioPCMBuffer>

    init(_ info: PackInfo, format: AVAudioFormat) throws {
        self.info = info
        var decoded: [SampleRef: AVAudioPCMBuffer] = [:]
        sounds = try info.config.sounds.map { ref in
            if let buffer = decoded[ref] { return buffer }
            let buffer = try Self.decode(ref, in: info.folder, to: format)
            decoded[ref] = buffer
            return buffer
        }
    }

    private static func decode(_ ref: SampleRef, in folder: URL, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let url = folder.appending(path: ref.file).standardizedFileURL
        // Community packs are untrusted input: a name like "../../x" must not read outside the pack.
        guard url.path.hasPrefix(folder.standardizedFileURL.path + "/") else { throw SoundPackError.fileOutsidePack(ref.file) }
        guard FileManager.default.fileExists(atPath: url.path) else { throw SoundPackError.missingFile(ref.file) }

        do {
            let file = try AVAudioFile(forReading: url)
            let rate = file.processingFormat.sampleRate
            var start: AVAudioFramePosition = 0
            var count = AVAudioFrameCount(file.length)
            if let segment = ref.segment {
                start = AVAudioFramePosition(segment.startMs / 1000 * rate)
                count = AVAudioFrameCount(segment.durationMs / 1000 * rate)
                guard start + AVAudioFramePosition(count) <= file.length else { throw SoundPackError.segmentOutOfRange(ref.file) }
            }
            guard let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count) else {
                throw SoundPackError.segmentOutOfRange(ref.file)
            }
            file.framePosition = start
            try file.read(into: source, frameCount: count)
            return try convert(source, to: format)
        } catch let error as SoundPackError {
            throw error
        } catch {
            throw SoundPackError.unreadableAudio(ref.file, underlying: error)
        }
    }

    /// Resamples and mixes down to the player's mono format; the player pans each voice itself.
    private static func convert(_ source: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        if source.format == format { return source }
        guard let converter = AVAudioConverter(from: source.format, to: format) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "Unsupported audio format \(source.format)."])
        }
        converter.downmix = true
        let capacity = AVAudioFrameCount(Double(source.frameLength) * format.sampleRate / source.format.sampleRate) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var delivered = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
            if delivered {
                inputStatus.pointee = .endOfStream
                return nil
            }
            delivered = true
            inputStatus.pointee = .haveData
            return source
        }
        if status == .error {
            throw conversionError ?? CocoaError(.fileReadCorruptFile)
        }
        return output
    }
}
