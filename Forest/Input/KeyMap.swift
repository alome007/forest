import Foundation

/// Translates macOS virtual keycodes into the codes Mechvibes packs are written against,
/// and places each key in the stereo field by where it sits on a Mac keyboard.
enum KeyMap {
    /// The Mechvibes (libuiohook) code for a macOS virtual keycode, or `nil` for keys Mechvibes doesn't know.
    static func mechvibesCode(forMacKeyCode code: UInt16) -> Int? {
        mechvibesCodes[code]
    }

    /// Stereo position from -1 (left) to 1 (right). Keys with no place on the layout, such as media keys, sit in the centre.
    static func pan(forMacKeyCode code: UInt16) -> Float {
        guard let x = keyCentres[code] else { return 0 }
        return Float(max(-1, min(1, x / layoutWidth * 2 - 1)))
    }

    private static let mechvibesCodes: [UInt16: Int] = [
        0x35: 1, 0x7A: 59, 0x78: 60, 0x63: 61, 0x76: 62, 0x60: 63, 0x61: 64, 0x62: 65, 0x64: 66, 0x65: 67,
        0x6D: 68, 0x67: 87, 0x6F: 88, 0x69: 91, 0x6B: 92, 0x71: 93,
        0x32: 41, 0x12: 2, 0x13: 3, 0x14: 4, 0x15: 5, 0x17: 6, 0x16: 7, 0x1A: 8, 0x1C: 9, 0x19: 10, 0x1D: 11,
        0x1B: 12, 0x18: 13, 0x33: 14,
        0x30: 15, 0x0C: 16, 0x0D: 17, 0x0E: 18, 0x0F: 19, 0x11: 20, 0x10: 21, 0x20: 22, 0x22: 23, 0x1F: 24,
        0x23: 25, 0x21: 26, 0x1E: 27, 0x2A: 43,
        0x39: 58, 0x00: 30, 0x01: 31, 0x02: 32, 0x03: 33, 0x05: 34, 0x04: 35, 0x26: 36, 0x28: 37, 0x25: 38,
        0x29: 39, 0x27: 40, 0x24: 28,
        0x38: 42, 0x06: 44, 0x07: 45, 0x08: 46, 0x09: 47, 0x0B: 48, 0x2D: 49, 0x2E: 50, 0x2B: 51, 0x2F: 52,
        0x2C: 53, 0x3C: 54,
        0x3B: 29, 0x3E: 3613, 0x3A: 56, 0x3D: 3640, 0x37: 3675, 0x36: 3676, 0x31: 57,
        // Mechvibes' darwin table reuses Insert's code (3666) for Fn; Help sits where Insert does.
        0x3F: 3666, 0x72: 3666,
        0x75: 3667, 0x73: 3655, 0x77: 3663, 0x74: 3657, 0x79: 3665,
        0x7E: 57416, 0x7B: 57419, 0x7C: 57421, 0x7D: 57424,
        0x47: 69, 0x4B: 3637, 0x43: 55, 0x4E: 74, 0x51: 3597, 0x45: 78, 0x4C: 3612, 0x41: 83,
        0x52: 82, 0x53: 79, 0x54: 80, 0x55: 81, 0x56: 75, 0x57: 76, 0x58: 77, 0x59: 71, 0x5B: 72, 0x5C: 73,
    ]

    /// A MacBook ANSI layout, 15 key-units wide: each row lists keycodes with their widths in units.
    private static let layoutWidth = 15.0
    private static let rows: [[(code: UInt16, width: Double)]] = [
        [(0x35, 1.5), (0x7A, 1.125), (0x78, 1.125), (0x63, 1.125), (0x76, 1.125), (0x60, 1.125), (0x61, 1.125),
         (0x62, 1.125), (0x64, 1.125), (0x65, 1.125), (0x6D, 1.125), (0x67, 1.125), (0x6F, 1.125)],
        [(0x32, 1), (0x12, 1), (0x13, 1), (0x14, 1), (0x15, 1), (0x17, 1), (0x16, 1), (0x1A, 1), (0x1C, 1),
         (0x19, 1), (0x1D, 1), (0x1B, 1), (0x18, 1), (0x33, 2)],
        [(0x30, 1.5), (0x0C, 1), (0x0D, 1), (0x0E, 1), (0x0F, 1), (0x11, 1), (0x10, 1), (0x20, 1), (0x22, 1),
         (0x1F, 1), (0x23, 1), (0x21, 1), (0x1E, 1), (0x2A, 1.5)],
        [(0x39, 1.75), (0x00, 1), (0x01, 1), (0x02, 1), (0x03, 1), (0x05, 1), (0x04, 1), (0x26, 1), (0x28, 1),
         (0x25, 1), (0x29, 1), (0x27, 1), (0x24, 2.25)],
        [(0x38, 2.25), (0x06, 1), (0x07, 1), (0x08, 1), (0x09, 1), (0x0B, 1), (0x2D, 1), (0x2E, 1), (0x2B, 1),
         (0x2F, 1), (0x2C, 1), (0x3C, 2.75)],
        [(0x3F, 1), (0x3B, 1), (0x3A, 1), (0x37, 1.25), (0x31, 5.5), (0x36, 1.25), (0x3D, 1), (0x7B, 1),
         (0x7E, 1), (0x7C, 1)],
    ]

    private static let keyCentres: [UInt16: Double] = {
        var centres: [UInt16: Double] = [:]
        for row in rows {
            var x = 0.0
            for key in row {
                centres[key.code] = x + key.width / 2
                x += key.width
            }
        }
        // Keys a MacBook doesn't have, placed where they sit on an extended keyboard.
        centres[0x7D] = centres[0x7E]           // Down arrow shares Up's column
        centres[0x3E] = 13.5                    // Right Control
        centres[0x0A] = 0.5                     // ISO § key, left of 1
        for code: UInt16 in [0x72, 0x73, 0x74, 0x75, 0x77, 0x79, 0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A] {
            centres[code] = 16                  // navigation cluster and F13–F20
        }
        for code: UInt16 in [0x41, 0x43, 0x45, 0x47, 0x4B, 0x4C, 0x4E, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57,
                             0x58, 0x59, 0x5B, 0x5C] {
            centres[code] = 18                  // numeric keypad
        }
        return centres
    }()
}
