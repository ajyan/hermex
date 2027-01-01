import SwiftUI

/// The app's corner radii (DESIGN.md § Shape), always drawn `.continuous`.
enum HXRadius {
    /// Inline code, thumbnails, small tiles.
    static let xs: CGFloat = 6
    /// Rows, attachment tiles, tool-log rows, buttons.
    static let sm: CGFloat = 10
    /// Object cards, inset blocks, choice buttons.
    static let md: CGFloat = 14
    /// Section cards, action cards, the expanded composer.
    static let lg: CGFloat = 18
    /// Hero papers: Daily Brief cards and the Goal hero.
    static let xl: CGFloat = 28
}

/// The 0.5 pt hairline between rows inside a card: `hxSeparator`, or the paper's `edge` on a colored one.
struct HXRowDivider: View {
    @Environment(\.hxPaper) private var paper

    var body: some View {
        Rectangle()
            .fill(paper?.edge ?? Color.hxSeparator)
            .frame(height: 0.5)
            .accessibilityHidden(true)
    }
}

/// The app's shadows (DESIGN.md § Elevation). Everything inline in chat is flat.
enum HXShadow {
    /// A lifted hero paper; `stacked` is a card waiting behind the top one.
    case paper, stacked
    /// The composer and floating glass controls.
    case float
    /// A card floating over a dimmed screen (the approval overlay).
    case modal
}

extension EnvironmentValues {
    /// The paper a glow surface is drawn in, so controls inside it (decision buttons, submit)
    /// take its hue instead of black or the accent. `nil` on the app's own surfaces.
    @Entry var hxPaper: HermexPaper?
    /// True inside a card opened full screen (`opensAsFullCard`), whose cover sits over the
    /// navigation stack: content there must not push a screen.
    @Entry var hxIsOpenCard = false
}

/// Supporting text (DESIGN.md § Papers, `secondaryInk`): the paper's secondary ink inside a glow
/// or wash card, `hxTextSecondary` everywhere else. Use `.foregroundStyle(.hxSecondary)` for every
/// caption, meta line, or detail so the same view reads right on a card and on the canvas.
struct HXSecondaryStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.hxPaper?.secondaryInk ?? .hxTextSecondary
    }
}

extension ShapeStyle where Self == HXSecondaryStyle {
    static var hxSecondary: HXSecondaryStyle { HXSecondaryStyle() }
}

extension View {
    func hxShadow(_ shadow: HXShadow) -> some View {
        modifier(HXShadowModifier(shadow: shadow))
    }

    /// Draws the content as a glow object (DESIGN.md § Components): the paper's wash and edge in
    /// a `radius` rounded rect, its hue as the tint, and the paper in `\.hxPaper` for the
    /// controls inside. Text keeps the canvas colors; titles opt into `paper.glow`.
    /// `opaque` lays the wash over `hxSurface`, for cards that float over transcript text.
    func glowSurface(_ paper: HermexPaper, cornerRadius radius: CGFloat, opaque: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return tint(paper.glow)
            .background(paper.wash, in: shape)
            .background(opaque ? Color.hxSurface : Color.clear, in: shape)
            .overlay(shape.strokeBorder(paper.edge, lineWidth: 0.5))
            .environment(\.hxPaper, paper)
    }
}

private struct HXShadowModifier: ViewModifier {
    let shadow: HXShadow
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        switch shadow {
        case .paper:
            content.shadow(color: .black.opacity(0.08), radius: 14, y: 6)
        case .stacked:
            content.shadow(color: .black.opacity(0.06), radius: 10, y: 4)
        case .float:
            content.shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.12), radius: 14, y: 6)
        case .modal:
            content.shadow(color: .black.opacity(0.22), radius: 18, y: 12)
        }
    }
}

/// The object key (DESIGN.md § The object key): which paper each kind of thing wears in chat
/// and the drawer. A color means a kind, so two things share a paper only when they are the
/// same kind of thing.
extension HermexPaper {
    /// An approval, clarification, or anything else waiting on the user.
    static let request = HermexPaper.opener
    /// A Brain or wiki page.
    static let knowledge = HermexPaper.wiki
    /// A file read, written, listed, or searched (grep, find).
    static let file = HermexPaper.notes
    /// Memory and skills: what Atlas knows about itself.
    static let recall = HermexPaper.advisor
    /// Shell, code, and everything without a kind of its own.
    static let tool = HermexPaper.plain
    /// Money: net worth, accounts, the market card and spending. Gold, so the Brain is the only green.
    static let money = HermexPaper.past
    /// The in-app feedback inbox and its drawer row.
    static let feedback = HermexPaper.notes
    /// Meals: the Daily Brief's dinner and week-of-dinners cards.
    static let meal = HermexPaper.reading
    /// Body: workouts, lifts, and Hulcher's notes and proposals (the reviews' Body value card wears the
    /// review's paper, like every value card). Cyan,
    /// since a teal read as Brain's mint beside it in the drawer.
    static let training = HermexPaper.video
    /// Goals: the drawer row. Each goal wears its own `GoalPaper`; the row takes Book highlight's
    /// pink, the one hue free in the drawer (a Book card never sits beside it).
    static let goals = HermexPaper.book
    /// Interview prep, everywhere: its drawer row, its Brain home row, and every Prep card and screen.
    /// Orchid, its own kind: never the Brain's mint or the Mandarin card's coral.
    static let prep = HermexPaper.orchid
    /// The Brief's Tell a story card, speaking practice: violet, kin to Lessons and Feedback (things he learns from).
    static let story = HermexPaper.notes
    /// Us: the Brief's daily card about Alex and the two of them, and Brain › Us (the Us page, the retros).
    /// Rose, its own kind: never Letters' advisor blue or Looking back's dusk.
    static let us = HermexPaper.rose

    static func forTool(_ kind: ToolCallSummaryFormatter.Kind) -> HermexPaper {
        // Every tool step is Atlas's own machinery, so all wear one paper; the chip's symbol and label say what ran.
        .tool
    }
}

/// A section's title above its rows or card (DESIGN.md § Components): the rounded display
/// voice in sentence case, like the Brief opener's "Today · 8 cards". Never uppercase.
struct HXSectionHeader: View {
    let title: String
    /// How many things the section holds, beside the title.
    var count: Int?
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: HXSpace.sm) {
            Text(verbatim: title)
                .font(AppFont.display(style: .subheadline, weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
            if let count {
                Text(verbatim: "\(count)")
                    .font(AppFont.footnote())
                    .foregroundStyle(Color.hxTextSecondary)
                    .monospacedDigit()
            }
            Spacer(minLength: HXSpace.sm)
            if let trailing, !trailing.isEmpty {
                Text(verbatim: trailing)
                    .font(AppFont.caption())
                    .foregroundStyle(Color.hxTextSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// The neutral card (DESIGN.md § Components): `hxSurface` with an `hxSeparator` hairline,
    /// `lg` corners by default. Settings sections, list groups, and the Brief opener use it.
    func hxCard(cornerRadius radius: CGFloat = HXRadius.lg) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color.hxSurface, in: shape)
            .overlay(shape.strokeBorder(Color.hxSeparator, lineWidth: 0.5))
    }

    /// The neutral card clipped to its shape, for content that runs to the edge (a cover).
    func hxClippedCard(cornerRadius radius: CGFloat = HXRadius.lg) -> some View {
        clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous)).hxCard(cornerRadius: radius)
    }
}

/// A `List` on the app's canvas. A row that sets no background of its own gets `rows`: `hxSurface` in a
/// grouped list, `hxCanvas` for `.listStyle(.plain)`. The system's row colors are black and gray in dark,
/// which show as a second canvas next to the navy one.
struct HXList<Content: View>: View {
    private let rows: Color
    private let content: Content

    init(rows: Color = .hxSurface, @ViewBuilder content: () -> Content) {
        self.rows = rows
        self.content = content()
    }

    var body: some View {
        List { Group { content }.listRowBackground(rows) }
            .scrollContentBackground(.hidden)
            .background(Color.hxCanvas.ignoresSafeArea())
    }
}

/// A `Form` on the app's canvas with `hxSurface` rows, for the same reason as `HXList`.
struct HXForm<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        Form { Group { content }.listRowBackground(Color.hxSurface) }
            .scrollContentBackground(.hidden)
            .background(Color.hxCanvas.ignoresSafeArea())
    }
}

/// Where a `List` row sits in its section's card, which decides the corners and lines it draws.
struct HXListCardPosition: Equatable {
    var isFirst = true
    var isLast = true

    /// A row that is a card by itself.
    static let only = HXListCardPosition()

    init(isFirst: Bool = true, isLast: Bool = true) {
        self.isFirst = isFirst
        self.isLast = isLast
    }

    /// The place of the row at `index` of `count`; `hasMore` when other rows follow these in the card.
    init(_ index: Int, of count: Int, hasMore: Bool = false) {
        self.init(isFirst: index == 0, isLast: index == count - 1 && !hasMore)
    }
}

/// One row's slice of a neutral card: rounded and edged at the card's ends, open where rows meet.
private struct HXListCardBackground: View {
    let position: HXListCardPosition

    var body: some View {
        let top = position.isFirst ? HXRadius.lg : 0
        let bottom = position.isLast ? HXRadius.lg : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                           bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
        shape.fill(Color.hxSurface)
            .overlay {
                // The stroke runs past an open end and is clipped there, so only the card's outside is drawn.
                shape.strokeBorder(Color.hxSeparator, lineWidth: 0.5)
                    .padding(.top, position.isFirst ? 0 : -1)
                    .padding(.bottom, position.isLast ? 0 : -1)
            }
            .clipped()
            .padding(.horizontal, HXSpace.gutter)
    }
}

extension View {
    /// A row of a plain `List` drawn as part of its section's neutral card (`.hxCard`), for long lists that
    /// need `List`'s laziness and swipes. Pair it with `.listStyle(.plain)` and `.hxListSectionHeader()`.
    func hxListCardRow(_ position: HXListCardPosition) -> some View {
        let inset = HXSpace.gutter + HXSpace.cardInset
        return alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            .listRowInsets(EdgeInsets(top: HXSpace.xs, leading: inset, bottom: HXSpace.xs, trailing: inset))
            .listRowBackground(HXListCardBackground(position: position))
            .listRowSeparatorTint(Color.hxSeparator)
            .listRowSeparator(.hidden, edges: .top)
            .listRowSeparator(position.isLast ? .hidden : .visible, edges: .bottom)
    }

    /// A `List` section's `HXSectionHeader`, starting at the card's edge like every other header. `gutter` is
    /// zero in an inset-grouped list, which already insets its sections.
    func hxListSectionHeader(gutter: CGFloat = HXSpace.gutter) -> some View {
        textCase(nil)
            // An inset-grouped section above may end in a footer, which leaves no gap of its own.
            .padding(.top, gutter == 0 ? HXSpace.sm : 0)
            .padding(.bottom, HXSpace.sm)
            .listRowInsets(EdgeInsets(top: 0, leading: gutter, bottom: 0, trailing: gutter))
    }
}

/// What a card is, which decides its fill, edge, corners, and shadow (DESIGN.md § Components, Card).
enum HXCardRole {
    /// One kind of thing (a Brief card, a review bite, the Goal hero, Catch up): the paper's
    /// opaque `card` fill and `edge`, `xl` corners, the `paper` shadow.
    case glow(HermexPaper)
    /// Grouped content on any screen: `hxSurface`, an `hxSeparator` edge, `lg` corners, flat.
    case neutral
    /// A card that sits among glow cards but summarizes them (the Brief opener, the review
    /// summary): neutral, at `xl` with the `paper` shadow.
    case summary
    /// A glow object floating over other content (Prep's run and home cards): the paper's wash
    /// over `hxSurface` through `glowSurface`, so its tint and `\.hxPaper` reach the controls inside.
    case wash(HermexPaper)

    var radius: CGFloat {
        if case .neutral = self { return HXRadius.lg }
        return HXRadius.xl
    }

    var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }

    /// The bare fill, for a card far down a stack that shows only its paper.
    var fill: Color {
        switch self {
        case .glow(let paper): paper.card
        case .neutral, .summary: .hxSurface
        case .wash(let paper): paper.wash
        }
    }

    /// The headline's color: the hue on a colored card, primary text on a neutral one.
    var titleColor: Color {
        switch self {
        case .glow(let paper), .wash(let paper): paper.glow
        case .neutral, .summary: .hxTextPrimary
        }
    }
}

extension View {
    /// Draws the content as a card of `role`. `clipsContent` cuts the content to the card's
    /// corners, for cards whose words scroll inside them (deck cards).
    func hxCardSurface(_ role: HXCardRole, clipsContent: Bool = false) -> some View {
        modifier(HXCardSurface(role: role, clipsContent: clipsContent))
    }
}

private struct HXCardSurface: ViewModifier {
    let role: HXCardRole
    let clipsContent: Bool

    func body(content: Content) -> some View {
        let shape = role.shape
        let clipped = Group {
            if clipsContent { content.clipShape(shape) } else { content }
        }
        switch role {
        case .glow(let paper):
            // The paper's hue is the tint and `\.hxPaper` (DESIGN.md principle 5), so controls and
            // `.hxSecondary` text inside take the card's color without being told.
            clipped
                .tint(paper.glow)
                .environment(\.hxPaper, paper)
                .background(paper.card, in: shape)
                .overlay(shape.strokeBorder(paper.edge, lineWidth: 0.5))
                .hxShadow(.paper)
        case .neutral:
            clipped.hxCard(cornerRadius: role.radius)
        case .summary:
            clipped.hxCard(cornerRadius: role.radius).hxShadow(.paper)
        case .wash(let paper):
            clipped.glowSurface(paper, cornerRadius: role.radius, opaque: true).hxShadow(.paper)
        }
    }
}

/// The one card (DESIGN.md § Components, Card): an optional kicker, a headline in the rounded
/// display voice (in the hue on a colored card), the body, and an optional footer, stacked
/// with `spacing` and padded on a `hxCardSurface`. Text keeps the colors its caller gives it;
/// only the headline takes the role's color. Cards whose words scroll inside them (deck cards)
/// use `hxCardSurface` directly.
struct HXCard<Kicker: View, Content: View, Footer: View>: View {
    let role: HXCardRole
    var title: String?
    var titleStyle: Font.TextStyle
    var spacing: CGFloat
    let kicker: Kicker
    let content: Content
    let footer: Footer

    /// The padding inside every card.
    static var padding: CGFloat { 16 }

    init(_ role: HXCardRole, title: String? = nil, titleStyle: Font.TextStyle = .headline, spacing: CGFloat = 8,
         @ViewBuilder kicker: () -> Kicker, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.role = role
        self.title = title
        self.titleStyle = titleStyle
        self.spacing = spacing
        self.kicker = kicker()
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            kicker
            if let title {
                Text(verbatim: title)
                    .font(AppFont.display(style: titleStyle, weight: .semibold))
                    .foregroundStyle(role.titleColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            content
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Self.padding)
        .hxCardSurface(role)
    }
}

extension HXCard where Kicker == EmptyView, Footer == EmptyView {
    init(_ role: HXCardRole, title: String? = nil, titleStyle: Font.TextStyle = .headline, spacing: CGFloat = 8,
         @ViewBuilder content: () -> Content) {
        self.init(role, title: title, titleStyle: titleStyle, spacing: spacing,
                  kicker: { EmptyView() }, content: content, footer: { EmptyView() })
    }
}

/// The "Needs you" slot on a module home (DESIGN.md § Module home): one thing waiting on him, as a
/// request card under the screen's Now card. `kicker` names who asks when it isn't Atlas
/// ("Needs you · Hulcher"). Its buttons take the request paper through `\.hxPaper`.
struct HXNeedsYouCard<Content: View>: View {
    var kicker = "Needs you"
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        HXCard(.wash(.request), title: title, spacing: 8) {
            Text(verbatim: kicker)
                .font(AppFont.caption(weight: .semibold))
                .foregroundStyle(HermexPaper.request.glow)
        } content: {
            content
        } footer: {
            EmptyView()
        }
        .environment(\.hxPaper, .request)
    }
}

/// The one header title (DESIGN.md § Header): centered, the rounded display voice, an optional
/// subtitle under it. Sits in the toolbar's principal slot, between the leading glass circle
/// and the trailing glass capsule.
struct HXNavigationTitle: View {
    let title: String
    var subtitle: String?
    /// A screen with a ground of its own passes its text color.
    var color = Color.hxTextPrimary

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 1) {
            Text(verbatim: title)
                .font(AppFont.display(style: .headline, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
            if let subtitle, !dynamicTypeSize.isAccessibilitySize {
                Text(verbatim: subtitle)
                    .font(AppFont.caption2())
                    .foregroundStyle(Color.hxTextSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .contentTransition(.numericText())
                    // The roll needs a transaction to play in.
                    .animation(HXMotion.quickState(reduceMotion: reduceMotion), value: subtitle)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [title, subtitle].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityAddTraits(.isHeader)
    }
}

extension ToolbarContent {
    /// A bar button on a ground of its own, without the system's glass under it.
    @ToolbarContentBuilder
    func hxWithoutGlass() -> some ToolbarContent {
        if #available(iOS 26.0, *) { sharedBackgroundVisibility(.hidden) } else { self }
    }
}

extension View {
    /// The shared header: an inline navigation title (it still names the back button) drawn as
    /// `HXNavigationTitle`.
    func hxNavigationTitle(_ title: String, subtitle: String? = nil, color: Color = .hxTextPrimary) -> some View {
        navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HXNavigationTitle(title: title, subtitle: subtitle, color: color)
                }
            }
    }

    /// A Done button above the keyboard for every text field on the screen. Apply it once per
    /// navigation destination: a multi-line field's Return adds a line, so this is its way out.
    /// A sheet with its own Done (the writing sheet) hides this one while it is up
    /// (`hxOwnsKeyboardDone()`), so the keyboard never shows two.
    func hxKeyboardDoneButton() -> some View {
        modifier(HXKeyboardDoneButton())
    }

    /// Marks a sheet that carries its own Done beside the keyboard, so the screen under it
    /// drops its keyboard Done while the sheet is up.
    func hxOwnsKeyboardDone() -> some View {
        onAppear { HXKeyboardDoneGate.shared.owners += 1 }
            .onDisappear { HXKeyboardDoneGate.shared.owners = max(0, HXKeyboardDoneGate.shared.owners - 1) }
    }

    /// Keeps an editor sheet from losing work. With unsaved changes a swipe down
    /// is blocked, and Cancel sets `isConfirmingDiscard` to ask before
    /// `onDiscard` closes the sheet.
    func hxDiscardChangesGuard(
        hasChanges: Bool,
        isConfirmingDiscard: Binding<Bool>,
        onDiscard: @escaping () -> Void
    ) -> some View {
        interactiveDismissDisabled(hasChanges)
            .confirmationDialog("Discard changes?", isPresented: isConfirmingDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive, action: onDiscard)
                Button("Keep editing", role: .cancel) {}
            }
    }
}

/// How many sheets with their own Done are up (`hxOwnsKeyboardDone()`).
@MainActor
@Observable
final class HXKeyboardDoneGate {
    static let shared = HXKeyboardDoneGate()
    var owners = 0
}

private struct HXKeyboardDoneButton: ViewModifier {
    func body(content: Content) -> some View {
        let isHidden = HXKeyboardDoneGate.shared.owners > 0
        content.toolbar {
            if !isHidden {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button { HXKeyboard.dismiss() } label: { Text(verbatim: "Done") }
                }
            }
        }
    }
}

/// Saved notes and course text carry *emphasis* and **bold**; show it rather than the asterisks.
/// Line breaks are kept; text that doesn't parse shows as written.
func inlineMarkdown(_ text: String) -> AttributedString {
    (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
        ?? AttributedString(text)
}

enum HXKeyboard {
    /// Closes the keyboard, whichever field holds it.
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// A capsule naming one thing in its paper's glow: symbol, label, and an optional trailing
/// mark. Tool calls, run counts, Brain citations, and source badges are all this chip.
struct HXChip<Trailing: View>: View {
    let paper: HermexPaper
    var symbol: String?
    let label: String
    /// Lines the label may wrap to before it truncates. One line truncates in the middle; more
    /// wrap at word boundaries, for chips that hold a phrase.
    var lines = 1
    /// On a card of another paper: the wash is laid over `hxSurface`, so the two hues don't mix (DESIGN.md § Surfaces).
    var isOnAnotherPaper = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(AppFont.caption2(weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(verbatim: label)
                .font(AppFont.caption(weight: .medium))
                .lineLimit(lines)
                .truncationMode(lines == 1 ? .middle : .tail)
                .multilineTextAlignment(.leading)
            trailing()
        }
        .foregroundStyle(paper.glow)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(paper.wash, in: Capsule())
        .background(isOnAnotherPaper ? Color.hxSurface : Color.clear, in: Capsule())
        .overlay(Capsule().strokeBorder(paper.edge, lineWidth: 0.5))
    }
}

extension HXChip where Trailing == EmptyView {
    init(paper: HermexPaper, symbol: String? = nil, label: String, lines: Int = 1, isOnAnotherPaper: Bool = false) {
        self.init(paper: paper, symbol: symbol, label: label, lines: lines, isOnAnotherPaper: isOnAnotherPaper) { EmptyView() }
    }
}

/// What couldn't load, why, and Try again. `.screen` fills a screen whose content never loaded;
/// `.inline` is one row inside a screen that still shows what it has (a section that failed, or a
/// refresh that failed over older data).
struct HXFailedView: View {
    enum Style { case screen, inline }

    static let retryLabel = "Try again"

    let title: String
    var message: String?
    var style: Style = .screen
    let retry: () -> Void

    var body: some View {
        switch style {
        case .screen:
            ContentUnavailableView {
                Label { Text(verbatim: title) } icon: { Image(systemName: "exclamationmark.triangle") }
            } description: {
                if let message { Text(verbatim: message) }
            } actions: {
                Button(action: retry) { Text(verbatim: Self.retryLabel) }
            }
        case .inline:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.hxWarning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(Color.hxTextPrimary)
                    if let message {
                        Text(verbatim: message)
                            .font(AppFont.caption())
                            // The paper's secondary ink on a card, hxTextSecondary on neutral ground.
                            .foregroundStyle(.hxSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(action: retry) {
                    Text(verbatim: Self.retryLabel)
                        .font(AppFont.footnote(weight: .semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text(verbatim: "\(Self.retryLabel): \(title)"))
            }
            .font(AppFont.footnote())
        }
    }
}

/// Chips left to right, wrapping onto new rows. A chip wider than the row (large text) is
/// offered the row's width so it truncates instead of running off the edge.
struct FlowRow: Layout {
    var spacing: CGFloat
    /// The gap between rows when it differs from the one between chips: zero for chips that carry their own
    /// 44 pt touch height, whose margins already part the rows.
    var rowSpacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = Self.size(of: view, maxWidth: width)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + (rowSpacing ?? spacing); rowHeight = 0 }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = Self.size(of: view, maxWidth: bounds.width)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + (rowSpacing ?? spacing); rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }

    private static func size(of view: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        guard ideal.width > maxWidth else { return ideal }
        return view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }
}

// MARK: - Open card

/// The button an open card pins at its foot, naming where it leads ("Open the article").
struct HXCardAction {
    let title: String
    let perform: () -> Void
}

extension View {
    /// Makes a card open into itself (DESIGN.md § Components, Open card): a tap zooms the card
    /// to fill the screen in its role's fill, showing `full`, under a close button and `title`,
    /// with `action` pinned at the foot. Controls inside the card keep their taps, and a touch
    /// that moves (a swipe) never opens it. The action runs once the card has closed. A row that
    /// opens this way passes `press` (`.row`), so it answers the finger like any other row; a card
    /// in a swipe stack passes none, since the hand is already moving it.
    /// `seed` names the card's own stars for the light it opens with (DESIGN.md § Light), so the
    /// open card keeps the sky it has in its stack.
    func opensAsFullCard<Full: View>(
        _ role: HXCardRole,
        title: String? = nil,
        seed: String? = nil,
        press: HXPressStyle.Variant? = nil,
        action: HXCardAction? = nil,
        @ViewBuilder full: @escaping () -> Full
    ) -> some View {
        modifier(OpensAsFullCard(role: role, title: title, seed: seed, press: press, action: action, full: full))
    }
}

private struct OpensAsFullCard<Full: View>: ViewModifier {
    let role: HXCardRole
    let title: String?
    let seed: String?
    let press: HXPressStyle.Variant?
    let action: HXCardAction?
    let full: () -> Full

    @Namespace private var zoom
    @State private var isOpen = false
    /// The foot button's action, run after the cover is gone so a push lands on the stack.
    @State private var pending: HXCardAction?
    /// Where the card was touched to open it, on the screen: the open card's light leaves from here.
    @State private var touch: CGPoint?

    private static var sourceID: String { "card" }

    func body(content: Content) -> some View {
        // Read here, not only in the cover's closure, so the cover is built with this tap's point.
        let touched = touch
        tappable(content)
            .accessibilityAction(named: Text(verbatim: "Open Card")) {
                touch = nil
                isOpen = true
            }
            .fullScreenCover(isPresented: $isOpen, onDismiss: runPending) {
                // The open card closes itself through `dismiss`, so closing never depends on this
                // card's state surviving while the cover is up.
                HXFullCard(role: role, title: title, seed: seed ?? title ?? "card", touch: touched, action: action.map { action in
                    HXCardAction(title: action.title) { pending = action }
                }, content: full)
                .navigationTransition(.zoom(sourceID: Self.sourceID, in: zoom))
            }
    }

    /// The card as its own zoom source, opening on a tap (whose point the open card's light leaves
    /// from); with `press`, as a button in that press style.
    @ViewBuilder
    private func tappable(_ content: Content) -> some View {
        let source = content
            .matchedTransitionSource(id: Self.sourceID, in: zoom) { source in
                // A row fills its card edge to edge: the card's corners would cut into its icon.
                source.clipShape(RoundedRectangle(cornerRadius: press == nil ? role.radius : 0, style: .continuous))
            }
            .contentShape(role.shape)
        if let press {
            // A button gives no point, so a row's open card lights from its middle.
            Button {
                touch = nil
                isOpen = true
            } label: { source }
                .buttonStyle(.hxPress(press))
        } else {
            source.onTapGesture(coordinateSpace: .global) { location in
                touch = location
                isOpen = true
            }
        }
    }

    private func runPending() {
        guard let action = pending else { return }
        pending = nil
        action.perform()
    }
}

/// A card opened to fill the screen: its role's fill edge to edge, a glass close button and the
/// title above the content, and the primary action at the foot. Swiping down also closes it.
/// As it opens, one shell of light leaves the point that was touched (DESIGN.md § Light).
private struct HXFullCard<Content: View>: View {
    let role: HXCardRole
    let title: String?
    /// Names the card's own stars.
    let seed: String
    /// Where the card was touched to open it, on the screen; nil when it opened another way.
    let touch: CGPoint?
    /// Sets up what runs once the card has closed; the foot button then closes it.
    let action: HXCardAction?
    @ViewBuilder let content: () -> Content

    @Environment(\.dismiss) private var dismiss
    @State private var hasOpened = false
    @State private var contentHasFoot = false

    var body: some View {
        content()
            .onPreferenceChange(HXCardHasFootKey.self) { contentHasFoot = $0 }
            .environment(\.hxIsOpenCard, true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let action { foot(action) }
            }
            .foregroundStyle(role.titleColor)
            .background {
                // Edge to edge, so the screen's points are the light's own.
                Color.clear
                    .hxWake(hasOpened, seed: seed,
                            from: { touch ?? CGPoint(x: $0.width / 2, y: $0.height / 3) }, color: role.titleColor)
                    .background(role.fill)
                    .ignoresSafeArea()
            }
            .onAppear { hasOpened = true }
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(AppFont.body(weight: .semibold))
                    .frame(width: 44, height: 44)
                    .adaptiveGlass(.regular, in: Circle())
                    // The whole circle and a margin around it take the tap, not just the glyph.
                    .padding(6)
                    .contentShape(Circle())
            }
            .buttonStyle(.hxPress(.icon))
            .padding(-6)
            .accessibilityLabel(Text(verbatim: "Close"))
            Spacer(minLength: 0)
        }
        .overlay {
            if let title {
                Text(verbatim: title)
                    .font(AppFont.display(style: .subheadline, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 56)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    /// The card's link to its module, at the foot like every card's main action (DESIGN.md § Surfaces).
    /// Under a card that has a main action of its own it is the quieter button and shares that foot.
    private func foot(_ action: HXCardAction) -> some View {
        VStack(spacing: 0) {
            if !contentHasFoot { HXRowDivider() }
            Button {
                action.perform()
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: action.title)
                    Image(systemName: "chevron.forward").accessibilityHidden(true)
                }
            }
            .buttonStyle(HXButtonStyle(emphasis: contentHasFoot ? .secondary : .primary, size: .large))
            .padding(.horizontal, HXSpace.glowInset)
            .padding(.top, contentHasFoot ? 0 : HXSpace.md)
            .padding(.bottom, HXSpace.sm)
        }
        .environment(\.hxPaper, paper)
        // The card's own fill behind the button, so the words scroll under it, not around it.
        .background(role.fill.ignoresSafeArea(edges: .bottom))
    }

    /// The paper the foot's button wears; a neutral card's is Nous blue.
    private var paper: HermexPaper? {
        switch role {
        case .glow(let paper), .wash(let paper): paper
        case .neutral, .summary: nil
        }
    }
}

/// True when the words in an open card pin a main action of their own to its foot.
struct HXCardHasFootKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

// MARK: Placeholders

/// Static lines standing in for text that hasn't loaded (DESIGN.md § Motion, Loading). Drawn once,
/// never animated: a shimmer would repaint every frame and imply progress it can't measure. On a
/// glow or wash card the lines wear the paper's wash; on neutral ground they use a system fill.
struct HXPlaceholderLines: View {
    /// How far each line stops short of the trailing edge, top to bottom.
    var trailingInsets: [CGFloat] = [0, 28, 120]
    var paper: HermexPaper?
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(trailingInsets.enumerated()), id: \.offset) { _, inset in
                Capsule()
                    .fill(paper?.wash ?? Color(.tertiarySystemFill))
                    .frame(height: height)
                    .padding(.trailing, inset)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A module home's first frame while it loads (DESIGN.md § Module home): the Now card, a section
/// header, and a neutral card of rows, at the homes' 16 pt gutter and spacing, so the real home
/// lands where its placeholder stood. Pair it with `.hxLoadSwap` on the screen's state switch.
/// `paper` is nil when the home has no single paper (Goals, Brain, Status).
struct HXModuleHomePlaceholder: View {
    let name: String
    var paper: HermexPaper?
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 44

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HXCard(paper.map(HXCardRole.glow) ?? .neutral, spacing: 12) {
                    Capsule()
                        .fill(paper?.wash ?? Color(.tertiarySystemFill))
                        .frame(width: 96, height: 10)
                } content: {
                    HXPlaceholderLines(paper: paper)
                } footer: {
                    EmptyView()
                }
                Capsule()
                    .fill(Color(.tertiarySystemFill))
                    .frame(width: 120, height: 12)
                    .padding(.top, 4)
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        if index > 0 { Divider() }
                        HXPlaceholderLines(trailingInsets: [CGFloat(40 + index * 36)])
                            .frame(minHeight: rowHeight)
                            .padding(.horizontal, 16)
                    }
                }
                .hxCard()
            }
            .padding(16)
            .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
        }
        .scrollDisabled(true)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Loading \(name)"))
    }
}
