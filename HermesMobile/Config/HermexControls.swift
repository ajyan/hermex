import SwiftUI

// The app's shared controls and spacing (DESIGN.md § Space, § Controls). A screen never builds
// its own button capsule or press feedback; it picks one of these.

/// The one spacing scale (DESIGN.md § Space). New and touched code uses these; a literal is for
/// a measured optical fix only.
enum HXSpace {
    /// A title and the line under it.
    static let xxs: CGFloat = 2
    /// An icon and its label, chips in a row.
    static let xs: CGFloat = 4
    /// Lines in a block, controls side by side.
    static let sm: CGFloat = 8
    /// Rows in a card, a kicker and its headline.
    static let md: CGFloat = 12
    /// The screen gutter, between blocks, a neutral card's inset.
    static let lg: CGFloat = 16
    /// A glow card's inset, between sections.
    static let xl: CGFloat = 24
    /// Above the first block of a quiet screen.
    static let xxl: CGFloat = 32

    /// The side margin of every screen.
    static let gutter = lg
    /// A neutral card's inset.
    static let cardInset = lg
    /// A glow card's inset.
    static let glowInset = xl
    /// A row with an icon tile or two lines.
    static let row: CGFloat = 52
    /// A one-line row, and the smallest touch target.
    static let rowCompact: CGFloat = 44
}

// MARK: - Press

/// Press feedback for anything tappable that is not a button capsule: rows, cards, chips and
/// icon buttons (DESIGN.md § Controls). Use it as `.buttonStyle(.hxPress(.row))`; it replaces
/// `.buttonStyle(.plain)`, which gives the finger nothing back.
struct HXPressStyle: ButtonStyle {
    enum Variant {
        case icon
        case compactControl
        case capsule
        case card
        case thumbnail
        /// A row in a list or card: it dims and does not move, so its neighbors stay still.
        case row

        var pressedScale: CGFloat {
            switch self {
            case .icon:
                0.945
            case .compactControl:
                1
            case .capsule:
                0.975
            case .card:
                0.985
            case .thumbnail:
                0.98
            case .row:
                1
            }
        }

        var pressedOpacity: Double {
            switch self {
            case .icon, .compactControl:
                0.94
            case .capsule, .card, .thumbnail:
                0.96
            case .row:
                0.55
            }
        }

        var duration: TimeInterval {
            switch self {
            case .icon, .compactControl, .row:
                0.16
            case .capsule, .card, .thumbnail:
                0.20
            }
        }

        var scaleAnchor: UnitPoint {
            switch self {
            case .compactControl:
                .leading
            case .icon, .capsule, .card, .thumbnail, .row:
                .center
            }
        }
    }

    struct Shadow {
        let color: Color
        let opacity: Double
        let radius: CGFloat
        let x: CGFloat
        let y: CGFloat
        let pressedOpacity: Double
        let pressedRadius: CGFloat
        let pressedY: CGFloat

        init(
            color: Color,
            opacity: Double,
            radius: CGFloat,
            x: CGFloat = 0,
            y: CGFloat,
            pressedOpacity: Double,
            pressedRadius: CGFloat,
            pressedY: CGFloat
        ) {
            self.color = color
            self.opacity = opacity
            self.radius = radius
            self.x = x
            self.y = y
            self.pressedOpacity = pressedOpacity
            self.pressedRadius = pressedRadius
            self.pressedY = pressedY
        }
    }

    let variant: Variant
    var shadow: Shadow?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = isEnabled && configuration.isPressed
        let shadow = shadow ?? Shadow(
            color: .clear,
            opacity: 0,
            radius: 0,
            y: 0,
            pressedOpacity: 0,
            pressedRadius: 0,
            pressedY: 0
        )

        configuration.label
            .scaleEffect(reduceMotion ? 1 : (isPressed ? variant.pressedScale : 1), anchor: variant.scaleAnchor)
            .opacity(isEnabled ? (isPressed ? variant.pressedOpacity : 1) : 0.62)
            .shadow(
                color: shadow.color.opacity(isPressed ? shadow.pressedOpacity : shadow.opacity),
                radius: isPressed ? shadow.pressedRadius : shadow.radius,
                x: shadow.x,
                y: isPressed ? shadow.pressedY : shadow.y
            )
            .animation(animation, value: isPressed)
    }

    private var animation: Animation? {
        HXMotion.press(duration: variant.duration, reduceMotion: reduceMotion)
    }
}

extension ButtonStyle where Self == HXPressStyle {
    static func hxPress(_ variant: HXPressStyle.Variant, shadow: HXPressStyle.Shadow? = nil) -> HXPressStyle {
        HXPressStyle(variant: variant, shadow: shadow)
    }
}

// MARK: - Buttons

/// The app's button capsule (DESIGN.md § Controls): `.hxPrimary`, `.hxSecondary` and
/// `.hxDestructive`, each `(.large)` for the one main action of a card or screen. It reads the
/// paper it sits on from `\.hxPaper`, so a primary on a glow card fills with the card's glow.
struct HXButtonStyle: ButtonStyle {
    enum Emphasis {
        case primary
        case secondary
        case destructive
    }

    /// `large` is the one main action of a card or screen.
    enum Size {
        case regular
        case large

        var minHeight: CGFloat { self == .large ? 50 : 40 }
    }

    let emphasis: Emphasis
    var size: Size = .regular

    /// A primary's fill and text (DESIGN.md § Buttons): the object's `glow` and `onGlow` on a
    /// paper, Nous blue on the app's own surfaces.
    static func primaryColors(on paper: HermexPaper?) -> (fill: Color, text: Color) {
        guard let paper else { return (.accentColor, .hxOnAccent) }
        return (paper.glow, paper.onGlow)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    /// On a glow surface, primary fills with the paper's hue and secondary washes in it.
    @Environment(\.hxPaper) private var paper

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = isEnabled && configuration.isPressed

        configuration.label
            .font(size == .large ? AppFont.body(weight: .semibold) : AppFont.callout(weight: .semibold))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, size == .large ? HXSpace.lg : HXSpace.md)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: size.minHeight)
            .background(backgroundColor(isPressed: isPressed), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(borderColor, lineWidth: 1)
            )
            .scaleEffect(reduceMotion ? 1 : (isPressed ? 0.975 : 1))
            .opacity(isEnabled ? (isPressed ? 0.96 : 1) : 0.62)
            .animation(animation, value: isPressed)
    }

    private var foregroundColor: Color {
        // Disabled on a paper takes the card's secondary ink, never hxTextSecondary on a card.
        guard isEnabled else {
            return paper?.secondaryInk ?? Color.hxTextSecondary
        }

        switch emphasis {
        case .primary:
            return Self.primaryColors(on: paper).text
        case .secondary:
            if let paper { return paper.glow }
            return .primary
        case .destructive:
            return .hxDanger
        }
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        guard isEnabled else {
            if let paper { return paper.wash }
            return colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
        }

        switch emphasis {
        case .primary:
            return Self.primaryColors(on: paper).fill
        case .secondary:
            if let paper { return paper.wash.opacity(isPressed ? 1 : 0.8) }
            return colorScheme == .dark ? Color.white.opacity(isPressed ? 0.12 : 0.08) : Color.black.opacity(isPressed ? 0.07 : 0.045)
        case .destructive:
            return Color.hxDanger.opacity(isPressed ? 0.16 : 0.10)
        }
    }

    private var borderColor: Color {
        switch emphasis {
        case .primary:
            return .clear
        case .secondary:
            if let paper { return paper.edge }
            return Color.hxSeparator.opacity(colorScheme == .dark ? 0.36 : 0.24)
        case .destructive:
            return Color.hxDanger.opacity(colorScheme == .dark ? 0.36 : 0.26)
        }
    }

    private var animation: Animation? {
        HXMotion.press(duration: 0.18, reduceMotion: reduceMotion)
    }
}

extension ButtonStyle where Self == HXButtonStyle {
    static var hxPrimary: HXButtonStyle { HXButtonStyle(emphasis: .primary) }
    static var hxSecondary: HXButtonStyle { HXButtonStyle(emphasis: .secondary) }
    static var hxDestructive: HXButtonStyle { HXButtonStyle(emphasis: .destructive) }

    static func hxPrimary(_ size: HXButtonStyle.Size) -> HXButtonStyle {
        HXButtonStyle(emphasis: .primary, size: size)
    }

    static func hxSecondary(_ size: HXButtonStyle.Size) -> HXButtonStyle {
        HXButtonStyle(emphasis: .secondary, size: size)
    }
}

// MARK: - Working

/// Atlas at work (DESIGN.md § States, Working): a dot in the control color with one soft ring
/// that leaves it every 1.6 s, for as long as a turn has produced no words. The ring is a
/// repeating Core Animation, so nothing around it redraws. Reduce Motion holds it still.
struct HXWorkingMark: View {
    var size: CGFloat = 8

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: size, height: size)
            .background {
                Circle()
                    .fill(Color.accentColor)
                    .scaleEffect(isPulsing ? 2.6 : 1)
                    .opacity(isPulsing ? 0 : 0.45)
                    .animation(HXMotion.breathe(reduceMotion: reduceMotion), value: isPulsing)
            }
            .frame(width: size * 2.6, height: size * 2.6)
            .onAppear { isPulsing = !reduceMotion }
            .accessibilityHidden(true)
    }
}

// MARK: - Empty

/// A screen or section with nothing in it yet (DESIGN.md § States, Empty): a symbol in the
/// place's glow, one line saying what would be here, and the one action that fills it. On a
/// glow or wash card it takes the card's paper from `\.hxPaper`.
struct HXEmptyState<Action: View>: View {
    var symbol: String?
    let title: String
    var message: String?
    @ViewBuilder var action: () -> Action

    @Environment(\.hxPaper) private var paper

    var body: some View {
        VStack(spacing: HXSpace.md) {
            if let symbol {
                Image(systemName: symbol)
                    .font(AppFont.title2(weight: .medium))
                    .foregroundStyle(paper?.glow ?? Color.hxTextSecondary)
                    .accessibilityHidden(true)
            }
            VStack(spacing: HXSpace.xs) {
                Text(verbatim: title)
                    .font(AppFont.display(style: .title3, weight: .semibold))
                    .foregroundStyle(paper?.glow ?? Color.hxTextPrimary)
                if let message {
                    Text(verbatim: message)
                        .font(AppFont.subheadline())
                        .foregroundStyle(.hxSecondary)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            action()
        }
        .padding(.horizontal, HXSpace.xl)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

extension HXEmptyState where Action == EmptyView {
    init(symbol: String? = nil, title: String, message: String? = nil) {
        self.init(symbol: symbol, title: title, message: message) { EmptyView() }
    }
}

/// A new chat before its first message: a greeting for the time of day in the display voice.
struct ChatGreeting: View {
    var now: Date = .now

    var body: some View {
        HXEmptyState(title: Self.title(at: now), message: "Ask anything, or call to talk it through.")
            .frame(maxHeight: .infinity)
    }

    static func title(at date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }
}

// MARK: - Search

/// The app's one search field (DESIGN.md § Controls): a magnifier, the words, and a clear
/// button once there are some, on `hxSurface` with `sm` corners. The caller adds its margins.
struct HXSearchField: View {
    let prompt: String
    @Binding var text: String
    var submitLabel: SubmitLabel = .search
    /// The caller's focus, when it needs to raise or drop the keyboard itself.
    var focus: FocusState<Bool>.Binding?
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: HXSpace.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.hxSecondary)
                .accessibilityHidden(true)

            field
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(submitLabel)
                .onSubmit(onSubmit)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.hxSecondary)
                        .frame(minWidth: HXSpace.rowCompact, minHeight: HXSpace.rowCompact)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hxPress(.icon))
                .accessibilityLabel(Text(verbatim: "Clear search"))
            }
        }
        .padding(.leading, HXSpace.md)
        .padding(.trailing, text.isEmpty ? HXSpace.md : 0)
        .frame(minHeight: 40)
        .background(Color.hxSurface, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
    }

    @ViewBuilder
    private var field: some View {
        if let focus {
            TextField(prompt, text: $text).focused(focus)
        } else {
            TextField(prompt, text: $text)
        }
    }
}
