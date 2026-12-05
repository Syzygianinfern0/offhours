import SwiftUI

/// Colors for the full-screen prompts. Pick one with "theme" in config.json.
struct Theme {
    var id: String
    var name: String
    var bgTop: Color
    var bgBottom: Color
    var glow: Color
    var card: Color
    var text: Color
    var accent: Color
    var onAccent: Color
    var warn: Color
    var titleDesign: Font.Design = .default

    nonisolated(unsafe) static var current = Theme.named("ember")

    static func named(_ id: String?) -> Theme { all.first { $0.id == id } ?? all.first { $0.id == "ember" }! }

    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    static let all: [Theme] = [
        Theme(id: "dusk", name: "Dusk",
              bgTop: hex(0x2A1B3D), bgBottom: hex(0x120C1C), glow: hex(0x6B3F69),
              card: hex(0x221830), text: hex(0xF6EDF2), accent: hex(0xF4A88A), onAccent: hex(0x2A1420),
              warn: hex(0xF2C14E)),
        Theme(id: "paper", name: "Paper",
              bgTop: hex(0xEFE8DC), bgBottom: hex(0xDCD3C3), glow: hex(0xFFFFFF),
              card: hex(0xFBF8F2), text: hex(0x2B2622), accent: hex(0xB5523B), onAccent: hex(0xFFF8F0),
              warn: hex(0x9A6B12), titleDesign: .serif),
        Theme(id: "forest", name: "Forest",
              bgTop: hex(0x14241C), bgBottom: hex(0x0A120E), glow: hex(0x2D4A3A),
              card: hex(0x18291F), text: hex(0xEDEBDD), accent: hex(0xB9D4A6), onAccent: hex(0x15241A),
              warn: hex(0xE0B062), titleDesign: .serif),
        Theme(id: "ember", name: "Ember",
              bgTop: hex(0x1F1915), bgBottom: hex(0x0E0B09), glow: hex(0x4A2E1A),
              card: hex(0x1C1714), text: hex(0xF3E9DF), accent: hex(0xF0A04B), onAccent: hex(0x241608),
              warn: hex(0xE5735A), titleDesign: .rounded),
        Theme(id: "tide", name: "Tide",
              bgTop: hex(0x0F2A3A), bgBottom: hex(0x081620), glow: hex(0x1F5B73),
              card: hex(0x10283A), text: hex(0xE8F1F5), accent: hex(0x7FD1D6), onAccent: hex(0x082028),
              warn: hex(0xF3B27A), titleDesign: .rounded),
    ]
}

/// Short alias used by the views.
var T: Theme { Theme.current }
