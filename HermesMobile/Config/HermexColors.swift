import SwiftUI
import UIKit

/// The semantic color tokens, valued from the Hermes desktop "Nous blue" theme.
/// Views use the `.hx*` styles (`.foregroundStyle(.hxWarning)`); the accent stays
/// `Color.accentColor` / `.tint`, which read `AccentColor` in the asset catalog.
/// Shared with the Live Activity widget, which uses `HermexPalette.dark` directly.
enum HermexToken: CaseIterable {
    case canvas, surface, textPrimary, textSecondary, separator, userBubble
    case codeBackground, inlineCodeBackground, success, warning, danger
    /// Text and symbols drawn on an accent fill.
    case onAccent
}

/// Token values as `0xRRGGBBAA`.
enum HermexPalette {
    static let light: [HermexToken: UInt32] = [
        .canvas: 0xF8FAFFFF, .surface: 0xFFFFFFFF,
        .textPrimary: 0x17171AFF, .textSecondary: 0x666678FF,
        .separator: 0xD0D7DEFF, .userBubble: 0xDAE7FDFF,
        .codeBackground: 0xF6F8FAFF, .inlineCodeBackground: 0x1414140D,
        .success: 0x1F8A65FF, .warning: 0x9A6700FF, .danger: 0xCF222EFF,
        .onAccent: 0xFFFFFFFF
    ]

    static let dark: [HermexToken: UInt32] = [
        .canvas: 0x0D1117FF, .surface: 0x161B22FF,
        .textPrimary: 0xE6EDF3FF, .textSecondary: 0x7D8590FF,
        .separator: 0x30363DFF, .userBubble: 0x17243AFF,
        .codeBackground: 0x010409FF, .inlineCodeBackground: 0xFFFFFF12,
        .success: 0x55A583FF, .warning: 0xD29922FF, .danger: 0xF85149FF,
        .onAccent: 0x161616FF
    ]

    /// Light values under Increase Contrast, where the base value misses WCAG AA on
    /// grouped backgrounds and tinted status capsules.
    static let increasedContrastLight: [HermexToken: UInt32] = [
        .success: 0x176E50FF, .warning: 0x7D5400FF
    ]

    /// Dark-appearance accent, for surfaces outside the app's asset catalog (the Live Activity).
    static let accentDark: UInt32 = 0x4A84FEFF

    static func uiColor(_ rgba: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((rgba >> 24) & 0xFF) / 255,
            green: CGFloat((rgba >> 16) & 0xFF) / 255,
            blue: CGFloat((rgba >> 8) & 0xFF) / 255,
            alpha: CGFloat(rgba & 0xFF) / 255
        )
    }
}

extension Color {
    /// Each token's color is built once: SwiftUI compares colors when diffing views, and a
    /// fresh dynamic `UIColor` never equals another, so rebuilding would redraw every pass.
    init(hermexToken token: HermexToken) {
        self = HermexPalette.colors[token] ?? .clear
    }
}

extension HermexPalette {
    static let colors: [HermexToken: Color] = Dictionary(uniqueKeysWithValues: HermexToken.allCases.map { token in
        let light = uiColor(light[token] ?? 0)
        let dark = uiColor(dark[token] ?? 0)
        let lightHighContrast = increasedContrastLight[token].map(uiColor) ?? light
        return (token, Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark { return dark }
            return traits.accessibilityContrast == .high ? lightHighContrast : light
        }))
    })
}

extension ShapeStyle where Self == Color {
    static var hxCanvas: Color { Color(hermexToken: .canvas) }
    static var hxSurface: Color { Color(hermexToken: .surface) }
    static var hxTextPrimary: Color { Color(hermexToken: .textPrimary) }
    static var hxTextSecondary: Color { Color(hermexToken: .textSecondary) }
    static var hxSeparator: Color { Color(hermexToken: .separator) }
    static var hxUserBubble: Color { Color(hermexToken: .userBubble) }
    static var hxCodeBackground: Color { Color(hermexToken: .codeBackground) }
    static var hxInlineCodeBackground: Color { Color(hermexToken: .inlineCodeBackground) }
    static var hxSuccess: Color { Color(hermexToken: .success) }
    static var hxWarning: Color { Color(hermexToken: .warning) }
    static var hxDanger: Color { Color(hermexToken: .danger) }
    static var hxOnAccent: Color { Color(hermexToken: .onAccent) }
}

/// A paper: one hue that marks a kind of object across the app (DESIGN.md § Color), rendered
/// as a **glow** that adapts to the appearance: a deep hue in light, a bright hue in dark.
/// - Small objects (chips, request cards, drawer icons) use `wash` behind `glow` text, with an
///   `edge` hairline.
/// - Whole cards (Brief, Goal hero) use `card`, the same hue at medium strength made opaque, so
///   stacked cards never show through each other.
/// `paper` and `ink` are the original light index-card values, kept as the hue's source and
/// for surfaces that must stay light (widgets). Glow text clears 4.5:1 on wash and card.
/// Colors are built once each, since SwiftUI compares colors when diffing.
struct HermexPaper: Equatable {
    let paper: Color
    let ink: Color
    /// Text and symbols on the canvas in this paper's hue.
    let glow: Color
    /// The faint fill behind glow text: the hue at 16% over the canvas.
    let wash: Color
    /// A whole card's fill, opaque: the hue at 20% over `hxCanvas`. In dark mode a warm hue
    /// (amber, orange, gold, sand) goes 12% over `hxSurface` instead, since warm over navy reads
    /// as muddy brown.
    let card: Color
    /// A hairline in the hue, so a wash keeps its edge on a light canvas.
    let edge: Color
    /// Text on a solid `glow` fill (a request's primary button).
    let onGlow: Color
    /// Supporting text on a `card` or `wash`, never `hxTextSecondary`: the ink at 80% in light,
    /// the glow at 80% in dark, since the light ink would vanish on a dark card.
    let secondaryInk: Color
    /// The raw values, for surfaces that derive their own ramps (Brain covers).
    let values: (paper: UInt32, ink: UInt32, glowLight: UInt32, glowDark: UInt32, hue: UInt32)

    private init(paper: UInt32, ink: UInt32, glowLight: UInt32, glowDark: UInt32, hue: UInt32, warm: Bool = false) {
        func color(_ rgb: UInt32, alpha: UInt32 = 0xFF) -> UIColor { HermexPalette.uiColor(rgb << 8 | alpha) }
        func dynamic(light: UIColor, dark: UIColor) -> Color {
            Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
        }
        self.paper = Color(uiColor: color(paper))
        self.ink = Color(uiColor: color(ink))
        glow = dynamic(light: color(glowLight), dark: color(glowDark))
        wash = Color(uiColor: color(hue, alpha: 0x29))
        let darkCard = Self.mix(hue, over: 0x161B22, warm ? 0.12 : 0.14)
        card = dynamic(light: color(Self.mix(hue, over: 0xF8FAFF, 0.2)), dark: color(darkCard))
        edge = dynamic(light: color(glowLight, alpha: 0x4D), dark: color(glowDark, alpha: 0x47))
        onGlow = dynamic(light: color(0xFFFFFF), dark: color(ink))
        secondaryInk = dynamic(light: color(ink, alpha: 0xCC), dark: color(glowDark, alpha: 0xCC))
        values = (paper, ink, glowLight, glowDark, hue)
    }

    static func == (lhs: HermexPaper, rhs: HermexPaper) -> Bool { lhs.values.paper == rhs.values.paper }

    /// `top` at `alpha` over `bottom`, both `0xRRGGBB`.
    static func mix(_ top: UInt32, over bottom: UInt32, _ alpha: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { result, shift in
            let t = Double((top >> UInt32(shift)) & 0xFF), b = Double((bottom >> UInt32(shift)) & 0xFF)
            return result | UInt32((t * alpha + b * (1 - alpha)).rounded()) << UInt32(shift)
        }
    }

    static let opener = HermexPaper(paper: 0xFFF1DC, ink: 0x3A2410, glowLight: 0x8A5200, glowDark: 0xF6C77E, hue: 0xF2B45A, warm: true)
    static let quote = HermexPaper(paper: 0xD9E8FF, ink: 0x0E3264, glowLight: 0x1D4FB8, glowDark: 0x8DB4FF, hue: 0x6E9BFF)
    static let book = HermexPaper(paper: 0xFFDCE6, ink: 0x6B1534, glowLight: 0xA8335E, glowDark: 0xF59AB8, hue: 0xF27BA0)
    static let wiki = HermexPaper(paper: 0xD3F2E2, ink: 0x0E4A33, glowLight: 0x137049, glowDark: 0x5FD3A0, hue: 0x3FBF8A)
    static let reading = HermexPaper(paper: 0xFFE4D1, ink: 0x5A2A0C, glowLight: 0x9A4410, glowDark: 0xF5A37A, hue: 0xF08A55, warm: true)
    static let notes = HermexPaper(paper: 0xE6DCFF, ink: 0x33197A, glowLight: 0x5B3FC4, glowDark: 0xB39DFF, hue: 0x9B7BFF)
    static let video = HermexPaper(paper: 0xD2F0F4, ink: 0x0B4650, glowLight: 0x0E6D7A, glowDark: 0x5CCFE0, hue: 0x3BB8C9)
    static let past = HermexPaper(paper: 0xFFEFC2, ink: 0x4E3A00, glowLight: 0x7A5C00, glowDark: 0xE8C55A, hue: 0xD9AE2E, warm: true)
    static let advisor = HermexPaper(paper: 0xE4EEF6, ink: 0x14324A, glowLight: 0x2E5878, glowDark: 0x9DBEDD, hue: 0x7FA6C9)
    static let plain = HermexPaper(paper: 0xF4F0E8, ink: 0x2A2A28, glowLight: 0x5E5646, glowDark: 0xD6CDBB, hue: 0xA09680, warm: true)
    static let mandarin = HermexPaper(paper: 0xFFDDD6, ink: 0x5E1A0E, glowLight: 0xB03A22, glowDark: 0xFF9C85, hue: 0xF2694B)
    static let ledger = HermexPaper(paper: 0xEEF3D6, ink: 0x2F3A0A, glowLight: 0x4F6300, glowDark: 0xC2DA6E, hue: 0x9DB83A)
    /// A week: the weekly review's cards, the week page, and the year's tiles. A dusky plum, kept
    /// clear of `book`'s rose.
    static let dusk = HermexPaper(paper: 0xF3E4EE, ink: 0x4A1F3D, glowLight: 0x8C3D74, glowDark: 0xE7A3CF, hue: 0xC0679F)
    /// Meals: the week's dinners and last night's. A sage green, kept clear of `wiki`'s mint and
    /// `ledger`'s olive.
    static let kitchen = HermexPaper(paper: 0xE3EEDB, ink: 0x22381A, glowLight: 0x46682F, glowDark: 0xB2D49A, hue: 0x7FA866)
    /// Interview prep: its drawer and Brain home rows and every Prep card. An orchid purple, in the gap
    /// between `notes`' violet and `dusk`'s plum, so practice never reads as the Brain's `wiki` mint.
    static let orchid = HermexPaper(paper: 0xF3DDFB, ink: 0x45105A, glowLight: 0x8A2BB0, glowDark: 0xDDA2F2, hue: 0xB65BD9)

    /// Us: the Brief's daily card about Alex and the two of them, and Brain › Us. A warm rose-red, in the
    /// gap between `book`'s pink and `mandarin`'s coral, so it never reads as a goal or as practice.
    static let rose = HermexPaper(paper: 0xFFDADD, ink: 0x5C1420, glowLight: 0xB0203A, glowDark: 0xFF8A96, hue: 0xE8505A)

    static let all: [HermexPaper] = [.opener, .quote, .book, .wiki, .reading, .notes, .video, .past, .advisor, .plain, .mandarin, .ledger, .dusk, .kitchen, .orchid, .rose]
}

/// Spending's category colors on Money's charts: the share ring, the legend and row dots, the
/// biggest charges and every transaction. Data colors, not objects, so they sit apart from the
/// papers and never use blue (a slice must not read as a control). Each category keeps its color
/// in every month and view; the six named ones are checked for colorblind separation in light
/// and dark, in this order around the ring, and everything else is gray.
enum HermexSeries {
    /// The ring's fixed order, `rest` last.
    static let order = ["home", "food", "shopping", "transport", "subscriptions", "health", "rest"]

    private static let values: [String: (light: UInt32, dark: UInt32)] = [
        "home": (0xEB6834, 0xD95926),
        "food": (0x1BAF7A, 0x199E70),
        "shopping": (0xEDA100, 0xC98500),
        "transport": (0xE87BA4, 0xD55181),
        "subscriptions": (0x008300, 0x008300),
        "health": (0x6250D6, 0x9085E9),
        "rest": (0x8B919C, 0x6E7681),
    ]

    private static let colors: [String: Color] = values.mapValues { pair in
        let light = HermexPalette.uiColor(pair.light << 8 | 0xFF), dark = HermexPalette.uiColor(pair.dark << 8 | 0xFF)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    /// The series a spending group draws in: its own, or `rest`.
    static func key(for group: String?) -> String {
        group.flatMap { values[$0] == nil ? nil : $0 } ?? "rest"
    }

    static func color(for group: String?) -> Color { colors[key(for: group)]! }
}
