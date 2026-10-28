import Foundation

/// One playable sound in a pack: a whole audio file, or a millisecond segment of one.
struct SampleRef: Hashable, Sendable {
    /// A slice of a longer recording, as Mechvibes "single" packs define them.
    struct Segment: Hashable, Sendable {
        let startMs: Double
        let durationMs: Double
    }

    let file: String
    var segment: Segment? = nil
}

/// The sounds a pack plays per key, for press and release; each pool is picked from at random.
struct KeySounds<Sample> {
    var press: [Int: [Sample]] = [:]
    var release: [Int: [Sample]] = [:]
    var defaultPress: [Sample] = []
    var defaultRelease: [Sample] = []

    /// The pool for a Mechvibes keycode, or the pack's default pool when the key has none of its own.
    ///
    /// `code` is `nil` for keys Mechvibes has no code for; those play the default pool.
    func samples(forKeyCode code: Int?, isDown: Bool) -> [Sample] {
        let pools = isDown ? press : release
        if let code, let pool = pools[code] { return pool }
        return isDown ? defaultPress : defaultRelease
    }

    /// Transforms every sample, keeping the key layout; used to turn file references into decoded audio.
    func map<T>(_ transform: (Sample) throws -> T) rethrows -> KeySounds<T> {
        KeySounds<T>(
            press: try press.mapValues { try $0.map(transform) },
            release: try release.mapValues { try $0.map(transform) },
            defaultPress: try defaultPress.map(transform),
            defaultRelease: try defaultRelease.map(transform)
        )
    }
}

extension KeySounds: Equatable where Sample: Equatable {}
extension KeySounds: Sendable where Sample: Sendable {}

/// Attribution for a recording a pack was cut from.
struct Credit: Decodable, Hashable, Sendable {
    let title: String
    let author: String
    let license: String
    let url: URL
}

/// Why a pack's `config.json` could not be used.
enum PackConfigError: Error, Equatable, LocalizedError {
    case malformedJSON(String)
    case missingField(String)
    case unsupportedDefineType(String)
    case invalidDefine(key: String)
    case invalidRange(String)

    var errorDescription: String? {
        switch self {
        case .malformedJSON(let detail): "config.json is not valid: \(detail)"
        case .missingField(let field): "config.json is missing \"\(field)\"."
        case .unsupportedDefineType(let type): "Unknown key_define_type \"\(type)\"; expected \"single\" or \"multi\"."
        case .invalidDefine(let key): "The sound defined for key \"\(key)\" is not valid."
        case .invalidRange(let file): "\"\(file)\" has an invalid {from-to} range."
        }
    }
}

/// A parsed Mechvibes `config.json`, version 1 or 2, plus Forest's optional display metadata.
///
/// Forest's built-in packs add `subtitle` and `credits`. Mechvibes ignores unknown fields,
/// so those packs remain valid Mechvibes packs and community packs load here unchanged.
struct PackConfig: Sendable, Equatable {
    let name: String
    let subtitle: String?
    let credits: [Credit]
    let sounds: KeySounds<SampleRef>

    init(data: Data) throws {
        let raw: RawConfig
        do {
            raw = try JSONDecoder().decode(RawConfig.self, from: data)
        } catch let DecodingError.keyNotFound(key, _) {
            throw PackConfigError.missingField(key.stringValue)
        } catch {
            throw PackConfigError.malformedJSON(String(describing: error))
        }

        name = raw.name
        subtitle = raw.subtitle
        credits = raw.credits ?? []

        var sounds = KeySounds<SampleRef>()
        switch raw.keyDefineType {
        case "single":
            for (key, define) in raw.defines {
                guard let define else { continue }
                guard case .numbers(let numbers) = define, numbers.count == 2 else {
                    throw PackConfigError.invalidDefine(key: key)
                }
                let sample = SampleRef(file: raw.sound, segment: .init(startMs: numbers[0], durationMs: numbers[1]))
                try Self.assign([sample], toKey: key, in: &sounds)
            }
        case "multi":
            for (key, define) in raw.defines {
                guard let define else { continue }
                guard case .file(let file) = define else { throw PackConfigError.invalidDefine(key: key) }
                try Self.assign(try Self.expand(file), toKey: key, in: &sounds)
            }
            // Mechvibes v1 multi packs carry `sound` but never play it; only v2 made it the fallback.
            if raw.version == 2 {
                sounds.defaultPress = try Self.expand(raw.sound)
                if let soundup = raw.soundup, !soundup.isEmpty {
                    sounds.defaultRelease = try Self.expand(soundup)
                }
            }
        default:
            throw PackConfigError.unsupportedDefineType(raw.keyDefineType)
        }
        self.sounds = sounds
    }

    /// Stores samples under a define key: "57" is the press of keycode 57, "57-up" its release.
    private static func assign(_ samples: [SampleRef], toKey key: String, in sounds: inout KeySounds<SampleRef>) throws {
        if key.hasSuffix("-up"), let code = Int(key.dropLast(3)) {
            sounds.release[code] = samples
        } else if let code = Int(key) {
            sounds.press[code] = samples
        } else {
            throw PackConfigError.invalidDefine(key: key)
        }
    }

    /// Expands Mechvibes' `name{1-5}.wav` pattern into one sample per number; other names pass through.
    ///
    /// Mechvibes picks one file from the range when the pack loads; Forest keeps them all and picks per
    /// press, so repeated keys don't sound identical.
    private static func expand(_ file: String) throws -> [SampleRef] {
        guard file.contains("{") else { return [SampleRef(file: file)] }
        guard let match = file.firstMatch(of: #/\{(\d+)-(\d+)\}/#),
              let low = Int(match.1), let high = Int(match.2), low <= high else {
            throw PackConfigError.invalidRange(file)
        }
        return (low...high).map { SampleRef(file: file.replacingCharacters(in: match.range, with: String($0))) }
    }
}

private struct RawConfig: Decodable {
    enum Define: Decodable {
        case file(String)
        case numbers([Double])
        case unsupported

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let file = try? container.decode(String.self) {
                self = .file(file)
            } else if let numbers = try? container.decode([Double].self) {
                self = .numbers(numbers)
            } else {
                self = .unsupported
            }
        }
    }

    let name: String
    let keyDefineType: String
    let sound: String
    let soundup: String?
    let version: Int?
    let defines: [String: Define?]
    let subtitle: String?
    let credits: [Credit]?

    enum CodingKeys: String, CodingKey {
        case name, sound, soundup, version, defines, subtitle, credits
        case keyDefineType = "key_define_type"
    }
}
