import SwiftUI
import UIKit

/// The three looks you can pick in Settings.
enum AppStyle: String, CaseIterable, Identifiable {
    case clean, classic, colourful
    var id: String { rawValue }
    var title: String {
        switch self {
        case .clean: return "Clean"
        case .classic: return "Classic"
        case .colourful: return "Colourful"
        }
    }
}

/// Light, dark, or follow the iPhone.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Text size for reading stories.
enum ReadingSize: Int, CaseIterable, Identifiable {
    case small, normal, large, larger, huge
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .small: return "Small"
        case .normal: return "Normal"
        case .large: return "Large"
        case .larger: return "Larger"
        case .huge: return "Huge"
        }
    }
    var dynamicType: DynamicTypeSize {
        switch self {
        case .small: return .medium
        case .normal: return .large
        case .large: return .xLarge
        case .larger: return .xxLarge
        case .huge: return .xxxLarge
        }
    }
}

/// All the colours and fonts for one style. Every colour has a light and a dark version.
struct Palette {
    var background: Color
    var card: Color
    var cardBorder: Color
    var softFill: Color
    var ink: Color
    var muted: Color
    var accent: Color
    var blueWord: Color
    var yellow: Color
    var yellowBar: Color
    var titleDesign: Font.Design
    var readingDesign: Font.Design
    var corner: CGFloat
    var guardian: Color
    var bbc: Color

    func color(for source: String) -> Color {
        switch source {
        case "guardian": return guardian
        case "bbc": return bbc
        default: return accent
        }
    }

    var logo: Font { .system(.largeTitle, design: titleDesign).weight(.bold) }
    var heroTitle: Font { .system(.title, design: titleDesign).weight(.bold) }
    var cardTitle: Font { .system(.title3, design: titleDesign).weight(.semibold) }
    var storyTitle: Font { .system(.title, design: titleDesign).weight(.bold) }
    var reading: Font { .system(.body, design: readingDesign) }
    var label: Font { .caption.weight(.semibold) }

    static func forStyle(_ style: AppStyle) -> Palette {
        switch style {
        case .clean:
            return Palette(
                background: Color(light: 0xF4F4F6, dark: 0x0E0E10),
                card: Color(light: 0xFFFFFF, dark: 0x1C1C1F),
                cardBorder: Color(light: 0xE6E6EA, dark: 0x2A2A2E),
                softFill: Color(light: 0xF0F0F3, dark: 0x26262A),
                ink: Color(light: 0x16161A, dark: 0xF2F2F5),
                muted: Color(light: 0x6B6B73, dark: 0x9C9CA6),
                accent: Color(light: 0xF26B3A, dark: 0xFF8F5E),
                blueWord: Color(light: 0x1E5EFF, dark: 0x7FA6FF),
                yellow: Color(light: 0xFFE27A, dark: 0x8A6D00),
                yellowBar: Color(light: 0xF5C400, dark: 0xE0B400),
                titleDesign: .serif, readingDesign: .serif, corner: 20,
                guardian: Color(light: 0x0B4D8C, dark: 0x6FA8E8),
                bbc: Color(light: 0xB80000, dark: 0xFF6B6B))
        case .classic:
            return Palette(
                background: Color(light: 0xF6F1E7, dark: 0x14120F),
                card: Color(light: 0xFFFDF8, dark: 0x1F1C18),
                cardBorder: Color(light: 0xDDD3C0, dark: 0x3A342B),
                softFill: Color(light: 0xEEE6D6, dark: 0x2A251F),
                ink: Color(light: 0x1B1916, dark: 0xEEE8DC),
                muted: Color(light: 0x6E665A, dark: 0xA39A8B),
                accent: Color(light: 0x8B1E1E, dark: 0xE07A6B),
                blueWord: Color(light: 0x1C3F94, dark: 0x8FA9E8),
                yellow: Color(light: 0xF6E3A1, dark: 0x6E5A16),
                yellowBar: Color(light: 0xC9A227, dark: 0xD9B44A),
                titleDesign: .serif, readingDesign: .serif, corner: 6,
                guardian: Color(light: 0x0B4D8C, dark: 0x8FB4E0),
                bbc: Color(light: 0x8B1E1E, dark: 0xE07A6B))
        case .colourful:
            return Palette(
                background: Color(light: 0xFFF4EC, dark: 0x140F1A),
                card: Color(light: 0xFFFFFF, dark: 0x221A2B),
                cardBorder: Color(light: 0xFFD9C2, dark: 0x3A2D47),
                softFill: Color(light: 0xFFE9DC, dark: 0x2E2338),
                ink: Color(light: 0x1E1530, dark: 0xF5F0FF),
                muted: Color(light: 0x6D5F86, dark: 0xB3A6CC),
                accent: Color(light: 0xFF4F7B, dark: 0xFF7A9C),
                blueWord: Color(light: 0x2F6BFF, dark: 0x86A8FF),
                yellow: Color(light: 0xFFE066, dark: 0x8C6F00),
                yellowBar: Color(light: 0xFFB800, dark: 0xFFC933),
                titleDesign: .rounded, readingDesign: .default, corner: 24,
                guardian: Color(light: 0x6A3DF5, dark: 0xA88BFF),
                bbc: Color(light: 0xFF5A36, dark: 0xFF8A6B))
        }
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.forStyle(.clean)
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

extension Color {
    /// A colour that switches between two hex values for light and dark mode.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
