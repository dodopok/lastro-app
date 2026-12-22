import SwiftUI
import UIKit

enum Tone {
    static let petrol = Color(hex: 0x0C3B3A)
    static let ink = Color(hex: 0x0A2625)
    static let ground = Color(hex: 0xF1F5F3)
    static let tile = Color(hex: 0xDEE7E4)
    /// Só para o que precisa da pessoa.
    static let orange = Color(hex: 0xFF7A3D)
    static let orangeSoft = Color(hex: 0xFFB48E)
    static let orangeText = Color(hex: 0xA33C08)
    /// Só para limite estourado e erro.
    static let red = Color(hex: 0xB3261E)
    static let redSoft = Color(hex: 0xF6DDD9)
    static let redInk = Color(hex: 0x5E120D)
    static let green = Color(hex: 0x0C5A56)
    static let muted = Color(hex: 0x4E6664)
    static let soft = Color(hex: 0x3F5755)
    static let onDark = Color(hex: 0xC5DAD6)
    static let darkTile = Color(hex: 0x1B4F4D)
    static let darkLine = Color(hex: 0x2B5B58)
    static let line = Color(hex: 0xDCE5E2)
    static let track = Color(hex: 0xD5E0DD)
    static let wave = Color(hex: 0x74B5AC)
    static let waveOff = Color(hex: 0x2A605D)
    static let field = Color(hex: 0x8FA5A1)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

extension Font {
    enum Heft { case medium, semibold, bold }

    /// Títulos e números grandes.
    static func display(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "RedHatDisplay-Bold" : "RedHatDisplay-ExtraBold", size: size, relativeTo: size >= 26 ? .largeTitle : .title3)
    }

    static func body(_ size: CGFloat = 16, _ heft: Heft = .medium) -> Font {
        let name = switch heft {
        case .medium: "RedHatText-Medium"
        case .semibold: "RedHatText-SemiBold"
        case .bold: "RedHatText-Bold"
        }
        return .custom(name, size: size, relativeTo: size < 15 ? .footnote : .body)
    }
}

@MainActor
enum Look {
    /// Títulos das telas com a letra do app.
    static func apply() {
        let bar = UINavigationBar.appearance()
        if let f = UIFont(name: "RedHatDisplay-ExtraBold", size: 32) { bar.largeTitleTextAttributes = [.font: f, .kern: -0.6] }
        if let f = UIFont(name: "RedHatDisplay-Bold", size: 17) { bar.titleTextAttributes = [.font: f] }
        if let f = UIFont(name: "RedHatText-SemiBold", size: 11) {
            UITabBarItem.appearance().setTitleTextAttributes([.font: f], for: .normal)
        }
    }
}

enum Motion {
    static let quick = Animation.snappy(duration: 0.25)
    static let number = Animation.snappy(duration: 0.4)
    static let card = Animation.spring(response: 0.42, dampingFraction: 0.82)
    static let grow = Animation.spring(response: 0.7, dampingFraction: 0.85)
}
