// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// The design tokens of design/tokens.json (spec section 11) for SwiftUI. Colours that are not brand colours are
/// fixed pairs for light and dark; the brand colours come from the white-label configuration and are shifted until
/// text on them, and they as text, reach 4.5:1.
public enum Tokens {
    public enum Space {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 8
        public static let md: CGFloat = 12
        public static let lg: CGFloat = 16
        public static let xl: CGFloat = 20
        public static let xxl: CGFloat = 24
        public static let xxxl: CGFloat = 32
        public static let xxxxl: CGFloat = 40
    }

    public enum Radius {
        public static let sm: CGFloat = 6
        public static let md: CGFloat = 10
        public static let lg: CGFloat = 16
    }

    public enum Size {
        public static let touchTarget: CGFloat = 44
        public static let readingColumn: CGFloat = 720
        public static let thumbnail: CGFloat = 64
    }

    public enum Motion {
        public static let micro: Double = 0.15
        public static let screen: Double = 0.25
    }

    /// light / dark pairs of tokens.json color.light / color.dark
    public static let background = Color.dynamic(light: "#FFFFFF", dark: "#0E1116")
    public static let surface = Color.dynamic(light: "#F7F8FA", dark: "#161A21")
    public static let surfaceRaised = Color.dynamic(light: "#FFFFFF", dark: "#1E232C")
    public static let surfaceSunken = Color.dynamic(light: "#EEF0F4", dark: "#0A0C10")
    public static let border = Color.dynamic(light: "#D5D9E0", dark: "#323946")
    public static let textPrimary = Color.dynamic(light: "#14171C", dark: "#EEF1F6")
    public static let textSecondary = Color.dynamic(light: "#4A5361", dark: "#A9B2C1")
    public static let success = Color.dynamic(light: "#16794A", dark: "#5BD39A")
    public static let warning = Color.dynamic(light: "#9A5B00", dark: "#F2B84B")
    public static let danger = Color.dynamic(light: "#C0262D", dark: "#FF8A8F")
    public static let info = Color.dynamic(light: "#1F5FD6", dark: "#7EA8FF")
}

/// The brand of the running build, from AppConfig.
public struct Brand: Equatable, Sendable {
    /// The primary colour as configured, for large areas (headers, the app icon tint).
    public let primary: Color
    /// The primary colour made readable as text and icons on the background (4.5:1), light and dark.
    public let accent: Color
    /// Text on a filled primary area.
    public let onPrimary: Color
    public let secondary: Color

    public init(config: AppConfig) {
        let primary = HexColor(config.brand.primary) ?? HexColor("#F15A28")!
        let secondary = HexColor(config.brand.secondary) ?? HexColor("#1F5FD6")!
        self.primary = Color(hex: primary)
        let lightAccent = primary.adjusted(toContrast: 4.5, against: .white)
        let darkAccent = primary.adjusted(toContrast: 4.5, against: .darkBackground)
        self.accent = Color.dynamic(light: lightAccent.hexString, dark: darkAccent.hexString)
        let black = HexColor("#14171C")!
        self.onPrimary = primary.contrast(with: .white) >= primary.contrast(with: black) ? .white : Color(hex: black)
        self.secondary = Color.dynamic(light: secondary.adjusted(toContrast: 4.5, against: .white).hexString,
                                       dark: secondary.adjusted(toContrast: 4.5, against: .darkBackground).hexString)
    }
}

private struct BrandKey: EnvironmentKey {
    static let defaultValue = Brand(config: .exponential)
}

public extension EnvironmentValues {
    var brand: Brand {
        get { self[BrandKey.self] }
        set { self[BrandKey.self] = newValue }
    }
}

public extension Color {
    init(hex: HexColor) {
        self.init(.sRGB, red: hex.red, green: hex.green, blue: hex.blue, opacity: 1)
    }

    /// A colour with a light and a dark value, resolved by the system for the current appearance.
    static func dynamic(light: String, dark: String) -> Color {
        let l = HexColor(light) ?? .white
        let d = HexColor(dark) ?? .darkBackground
        #if canImport(UIKit)
        return Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? d : l
            return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
        })
        #elseif canImport(AppKit)
        return Color(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? d : l
            return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
        })
        #else
        return Color(hex: l)
        #endif
    }
}

/// Card surface of the design system: tonal surface, hairline border, radius md.
public struct CardBackground: ViewModifier {
    public func body(content: Content) -> some View {
        content
            .background(Tokens.surfaceRaised, in: RoundedRectangle(cornerRadius: Tokens.Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.md, style: .continuous).strokeBorder(Tokens.border.opacity(0.6), lineWidth: 0.5))
    }
}

public extension View {
    func cardBackground() -> some View { modifier(CardBackground()) }

    /// The reading column of spec section 11: at most 720 points wide, centred.
    func readingColumn() -> some View {
        frame(maxWidth: Tokens.Size.readingColumn).frame(maxWidth: .infinity)
    }
}
#endif
