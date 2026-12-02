import SwiftUI

/// Hearth's colours as the watch draws them: always on black, so only the dark ones.
enum WatchColor {
    static let pine = Color(red: 0x6F / 255, green: 0xC2 / 255, blue: 0xA8 / 255)
    /// Text and symbols drawn on pine.
    static let onPine = Color(red: 0x0E / 255, green: 0x12 / 255, blue: 0x11 / 255)
    static let card = Color(red: 0x1B / 255, green: 0x22 / 255, blue: 0x20 / 255)
    static let control = Color(red: 0x23 / 255, green: 0x2C / 255, blue: 0x29 / 255)
    static let ink = Color(red: 0xE9 / 255, green: 0xEE / 255, blue: 0xEA / 255)
    static let mute = Color(red: 0x8B / 255, green: 0x96 / 255, blue: 0x91 / 255)
    static let dangerFill = Color(red: 0xB5 / 255, green: 0x4E / 255, blue: 0x3A / 255)
    /// The orb's gradient, from its highlight through its body to its shaded edge.
    static let orb = [
        Color(red: 0x9F / 255, green: 0xE0 / 255, blue: 0xCB / 255),
        Color(red: 0x3E / 255, green: 0x8A / 255, blue: 0x75 / 255),
        Color(red: 0x1B / 255, green: 0x4A / 255, blue: 0x3D / 255)
    ]
}
