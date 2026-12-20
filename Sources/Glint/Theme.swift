import AppKit
import SwiftUI

extension NSColor {
    static func glint(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light, alpha: alpha)
        }
    }

    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        self.init(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

extension Color {
    static func glint(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(nsColor: .glint(light: light, dark: dark, alpha: alpha))
    }
}

enum Theme {
    static let front = Color.glint(light: 0x152130, dark: 0xF2F6FB)
    static let sub = Color.glint(light: 0x586778, dark: 0x9FB0C5)
    static let line = Color.glint(light: 0xDDE4EC, dark: 0x343E4D)
    static let sheet = Color.glint(light: 0xF8FAFD, dark: 0x1E2531, alpha: 0.96)
    static let card = Color.glint(light: 0xFFFFFF, dark: 0x27303F)
    static let soft = Color.glint(light: 0xE9EFF6, dark: 0x313B4B)
    static let face = Color.glint(light: 0xFFFFFF, dark: 0x4C5A6D)
    static let key = Color.glint(light: 0x00685C, dark: 0x5EEAD4)
    static let tint = Color.glint(light: 0xDCF2ED, dark: 0x153E3A)
    static let sys = Color.glint(light: 0xE11D48, dark: 0xFB7185)
    static let usr = Color.glint(light: 0x2563EB, dark: 0x60A5FA)
    static let warn = Color.glint(light: 0xD97706, dark: 0xFBBF24)
    static let ok = Color.glint(light: 0x059669, dark: 0x34D399)
    static let purple = Color.glint(light: 0x7C3AED, dark: 0xA78BFA)
    static let selected = Color.glint(light: 0xB3CBE0, dark: 0x3F516D, alpha: 0.85)
    static let chartBackground = Color.glint(light: 0xF2F6FA, dark: 0x1D2430)
    static let field = Color.glint(light: 0xF2F6FA, dark: 0x1E2634)

    static let nsFront = NSColor.glint(light: 0x152130, dark: 0xF2F6FB)
    static let nsSub = NSColor.glint(light: 0x586778, dark: 0x9FB0C5)
    static let nsLine = NSColor.glint(light: 0xDDE4EC, dark: 0x343E4D)
    static let nsSoft = NSColor.glint(light: 0x152130, dark: 0xFFFFFF, alpha: 0.05)
    static let nsSoftBorder = NSColor.glint(light: 0x152130, dark: 0xFFFFFF, alpha: 0.08)
    static let nsSelected = NSColor.glint(light: 0xB3CBE0, dark: 0x3F516D, alpha: 0.85)
    static let nsUsr = NSColor.glint(light: 0x2563EB, dark: 0x60A5FA)
    static let nsSys = NSColor.glint(light: 0xE11D48, dark: 0xFB7185)
    static let nsWarn = NSColor.glint(light: 0xD97706, dark: 0xFBBF24)
    static let nsPurple = NSColor.glint(light: 0x7C3AED, dark: 0xA78BFA)
    static let nsKey = NSColor.glint(light: 0x00685C, dark: 0x5EEAD4)
}
