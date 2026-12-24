import SwiftUI
import UIKit

/// What only the Brain needs: its cover sizes and ramps, deck heights and dates. Spacing, text
/// roles, rows, section headers and chips are the app's shared ones (`HXSpace`, `HXTextRole`,
/// `HXRow`, `HXSectionHeader`, `HXFilterChip` in `Config/`). Chrome stays neutral `hx*` plus the accent;
/// covers and graph headers take a hue from `coverPalette`, and module icons wear the
/// Brain's object paper, `HermexPaper.knowledge`.
enum BrainStyle {
    // MARK: Shapes (matched to `SectionCard`)

    /// Base side of a row's leading thumbnail; scale it with `@ScaledMetric`.
    static let thumbnailSize: CGFloat = 44
    /// Width over height for cover art on cards and grids.
    static let coverAspectRatio: CGFloat = 3 / 2
    /// Base side of a module icon tile (home rows); scale it with `@ScaledMetric`.
    static let iconSize: CGFloat = 32
    /// Base side of a search result's cover or avatar; scale it with `@ScaledMetric`.
    static let searchThumbnailSize: CGFloat = 28
    /// The smallest a deck gets on a short screen (landscape, the largest text).
    static let minimumDeckHeight: CGFloat = 240
    /// A person's timeline deck: shorter than the review, since most encounters are a few lines;
    /// longer ones scroll inside the card. Scale it with `@ScaledMetric`.
    static let timelineDeckHeight: CGFloat = 300
    /// Height kept free when a deck is cut to the reader's visible height, so its section header
    /// and the top of the next section still show around it.
    static let deckViewportMargin: CGFloat = 48

    static func cardShape() -> RoundedRectangle {
        RoundedRectangle(cornerRadius: HXRadius.lg, style: .continuous)
    }

    // MARK: Dates

    /// An ISO day, alone or leading a datetime ("2026-03-25", "2026-03-25T23:30:00Z").
    private static let isoDatePattern =
        #"^\d{4}-\d{2}-\d{2}([T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?)?$"#

    /// Parses only real `yyyy-MM-dd` days, in UTC so the day never shifts.
    private static let isoDay: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }()

    /// The one Brain date format: an ISO day or datetime as a medium date
    /// ("Mar 25, 2026"), taking the day as written. Anything else (an impossible
    /// date, a title such as "Oct 7, 2026", free text) passes through unchanged.
    static func displayDate(_ iso: String, locale: Locale = .current) -> String {
        let trimmed = iso.trimmingCharacters(in: .whitespaces)
        guard trimmed.range(of: isoDatePattern, options: .regularExpression) != nil,
              let date = isoDay.date(from: String(trimmed.prefix(10)))
        else { return iso }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.locale = locale
        style.calendar = Calendar(identifier: .gregorian)
        style.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return date.formatted(style)
    }

    // MARK: Cover palette

    /// The 8 cover ramps, as `(background, mid, strong)` in `0xRRGGBB`, light then dark. Covers
    /// sit on Brain items, so every ramp is the Brain's own paper (`.knowledge`, DESIGN.md
    /// principle 2), told apart by lightness and the motif rather than by other modules' hues.
    /// Light: the hue faint and stronger over white, then the light glow or ink. Dark: the hue
    /// faint and stronger over the navy canvas, then the dark glow or a lighter glow. Indices
    /// 0–5 are pinned to tags in `BrainCoverSpec.tagRamps`.
    typealias CoverRampValues = (light: (UInt32, UInt32, UInt32), dark: (UInt32, UInt32, UInt32))

    static let coverPaletteValues: [CoverRampValues] = {
        let v = HermexPaper.knowledge.values
        let white: UInt32 = 0xFFFFFF, canvas: UInt32 = 0x0D1117 // design-drift: allow (mix grounds: white, hxCanvas dark)
        // (background strength, mid strength, deep accent) per ramp.
        let steps: [(Double, Double, Bool)] = [
            (0.22, 0.55, false), (0.10, 0.40, false), (0.30, 0.68, true), (0.15, 0.48, true),
            (0.26, 0.60, false), (0.08, 0.34, true), (0.34, 0.75, false), (0.18, 0.52, true),
        ]
        return steps.map { step -> CoverRampValues in
            let (background, mid, deep) = step
            return (light: (HermexPaper.mix(v.hue, over: white, background), HermexPaper.mix(v.hue, over: white, mid),
                     deep ? v.ink : v.glowLight),
             dark: (HermexPaper.mix(v.hue, over: canvas, background * 0.7), HermexPaper.mix(v.hue, over: canvas, mid * 0.6),
                    deep ? HermexPaper.mix(white, over: v.glowDark, 0.3) : v.glowDark))
        }
    }()


    /// Built once: a fresh dynamic `UIColor` never equals another, so rebuilding per
    /// view would defeat SwiftUI's diffing (same reasoning as `HermexPalette.colors`).
    static let coverPalette: [BrainCoverRamp] = coverPaletteValues.map { values in
        BrainCoverRamp(
            background: dynamic(values.light.0, values.dark.0),
            mid: dynamic(values.light.1, values.dark.1),
            strong: dynamic(values.light.2, values.dark.2)
        )
    }

    /// The ramp at `index`, wrapping any out-of-range value.
    static func coverRamp(_ index: Int) -> BrainCoverRamp {
        let count = coverPalette.count
        return coverPalette[((index % count) + count) % count]
    }

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        let lightColor = HermexPalette.uiColor(light << 8 | 0xFF)
        let darkColor = HermexPalette.uiColor(dark << 8 | 0xFF)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
    }
}

/// One hue ramp: a light tint for the ground, a mid tone and a strong accent.
struct BrainCoverRamp: Equatable {
    let background: Color
    let mid: Color
    let strong: Color
}

extension View {
    /// The one Brain list look: plain, on `.hxCanvas`.
    func brainListStyle() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.hxCanvas.ignoresSafeArea())
    }

    /// A list row that sits on the canvas without a separator: chip bars, pickers,
    /// banners, card rows and inline states. `edgeToEdge` drops the row insets, for
    /// content that scrolls sideways and pads itself.
    @ViewBuilder
    func brainListClearRow(edgeToEdge: Bool = false) -> some View {
        let row = listRowBackground(Color.clear).listRowSeparator(.hidden)
        if edgeToEdge {
            row.listRowInsets(EdgeInsets())
        } else {
            row
        }
    }

}

/// One zoom source per destination on a screen (DESIGN.md § Motion). Rows claim the route they open in
/// reading order and the first claim wins, so two rows that open the same page (a person in two People
/// sections, a page that both links here and is linked from here) never share a source id. The later row
/// still opens the page; it just isn't where the page grows from.
struct BrainZoomClaims: Equatable {
    private struct Slot: Hashable {
        let section: String
        let row: Int
    }

    private var owners: [BrainRoute: Slot] = [:]

    /// Claims `route` for the row at `row` of `section`, unless an earlier row already holds it.
    mutating func claim(_ route: BrainRoute, section: String, row: Int = 0) {
        if owners[route] == nil { owners[route] = Slot(section: section, row: row) }
    }

    /// Whether that row is the one `route` zooms out of.
    func owns(_ route: BrainRoute, section: String, row: Int = 0) -> Bool {
        owners[route] == Slot(section: section, row: row)
    }

    /// Whether no row has claimed `route`.
    func isFree(_ route: BrainRoute) -> Bool { owners[route] == nil }

    /// The id a row that doesn't hold its page's claim registers its source under. No screen opens
    /// with it (no tag is a NUL), so nothing ever zooms out of it.
    fileprivate static let unclaimed = ShellPushDestination.brainRoute(.moduleTagged(.wiki, tag: "\u{0}"))
}

extension View {
    /// Marks a Brain row as where `route` opens from (`.zoomSource`) when `owns` is true: the one row
    /// on the screen holding its claim (`BrainZoomClaims`). A row passes its corner radius; a text link
    /// or a chip passes none. A row without the claim keeps the same modifier under an id nothing opens
    /// with, so a claim moving between rows changes a value and never rebuilds the row.
    func brainZoomSource(_ route: BrainRoute, owns: Bool = true, cornerRadius: CGFloat? = HXRadius.sm) -> some View {
        zoomSource(for: owns ? .brainRoute(route) : BrainZoomClaims.unclaimed, cornerRadius: cornerRadius)
    }
}

extension BrainModuleID {
    /// The paper a page of this kind wears inside the Brain (DESIGN.md § The object key):
    /// its source's Daily Brief paper. Chat citations stay `.knowledge`.
    var paper: HermexPaper {
        switch self {
        case .wiki: .knowledge
        case .people: .advisor
        case .journal, .articles, .highlights: .knowledge
        // Letters to his daughter wear the Daily Deck's Dad card paper.
        case .letters: .advisor
        // Photo stories live in the Brain, like the shelf's Memories.
        case .memories: .knowledge
        // The Us page and the retros wear the Daily Deck's Us card paper.
        case .us: .us
        // A topic gathers what he wrote and saved, all of it the Brain's.
        case .threads: .knowledge
        }
    }

    /// One page of this kind, for card and row labels ("Wiki", "Person").
    var kindName: String {
        switch self {
        case .wiki: "Wiki"
        case .people: "Person"
        case .journal: "Journal"
        case .articles: "Article"
        case .highlights: "Highlight"
        case .letters: "Letter"
        case .memories: "Memory"
        case .us: "Retro"
        case .threads: "Topic"
        }
    }

    /// The SF Symbol for the module's icon tile.
    var symbolName: String {
        switch self {
        case .people: "person.2"
        case .wiki: "books.vertical"
        case .articles: "newspaper"
        case .journal: "book.closed"
        case .highlights: "quote.opening"
        case .letters: "heart"
        case .memories: "photo"
        case .us: "heart.text.square"
        case .threads: "circle.grid.cross"
        }
    }
}

// MARK: - Shared views

/// A module's SF Symbol on a glow tile in its paper (each kind's `BrainModuleID.paper`),
/// or a neutral tile without one, for a row's leading slot. Decorative: the row's title
/// names the module.
struct BrainModuleIcon: View {
    let symbolName: String
    let paper: HermexPaper?
    @ScaledMetric(relativeTo: .body) private var side = BrainStyle.iconSize

    init(systemName: String, paper: HermexPaper? = nil) {
        self.symbolName = systemName
        self.paper = paper
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous)
        Image(systemName: symbolName)
            .font(AppFont.subheadline().weight(.semibold))
            .foregroundStyle(paper?.glow ?? Color.hxTextSecondary)
            .frame(width: side, height: side)
            .background(paper?.wash ?? Color.hxCanvas, in: shape)
            .overlay(shape.strokeBorder(paper?.edge ?? Color.hxSeparator, lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// A person's initials in a neutral circle, for a row's leading slot. Decorative:
/// the row's title carries the name.
struct BrainMonogram: View {
    let name: String
    var size: CGFloat = BrainStyle.thumbnailSize
    /// The initials' role font; larger avatars (the person card) pass a larger role.
    var font: Font = AppFont.caption()

    /// Up to two initials, from the first two words of `name`.
    static func initials(for name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace })
            .prefix(2)
            .compactMap(\.first)
            .map { String($0).uppercased() }
            .joined()
    }

    var body: some View {
        Text(verbatim: Self.initials(for: name))
            .font(font.weight(.semibold))
            .foregroundStyle(Color.hxTextSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: size, height: size)
            .background(Color.hxCanvas, in: Circle())
            .overlay { Circle().strokeBorder(Color.hxSeparator, lineWidth: 0.5) }
            .accessibilityHidden(true)
    }
}

/// The one Brain card: a cover on top, then the title and a meta line, on the
/// `SectionCard` corner and padding. Used by the cover grids. The `tile` style
/// (book grids) drops the visible meta line and tightens the padding; VoiceOver
/// still reads the meta.
struct BrainCard: View {
    enum Style { case standard, tile }

    let item: BrainItem
    private let style: Style
    /// Built once per card, never in `body`.
    private let cover: BrainCoverSpec
    private let metaParts: [String]
    private let meta: String

    init(item: BrainItem, style: Style = .standard) {
        self.item = item
        self.style = style
        self.cover = BrainCoverSpec.make(id: item.id, tag: item.tags.first)
        self.metaParts = Self.metaParts(for: item)
        self.meta = metaParts.joined(separator: " · ")
    }

    /// The lines under the title: subtitle (source, kind) and date, whichever are present.
    static func metaParts(for item: BrainItem, locale: Locale = .current) -> [String] {
        [item.subtitle, BrainStyle.displayDate(item.date, locale: locale)].filter { !$0.isEmpty }
    }

    var body: some View {
        let shape = BrainStyle.cardShape()
        let padding = style == .tile ? HXSpace.sm : HXSpace.cardInset
        VStack(alignment: .leading, spacing: 0) {
            // A clear box sized by the card's width carries the cover, so the cover
            // always spans the full card instead of fitting a narrower proposal.
            Color.clear
                .aspectRatio(BrainStyle.coverAspectRatio, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay { BrainCoverView(spec: cover).drawingGroup() }
                .clipped()
            VStack(alignment: .leading, spacing: HXSpace.xs) {
                Text(verbatim: item.title)
                    .hxText(.rowTitle)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if style == .standard {
                    // The source and the date each keep a line, so a date never breaks across two.
                    VStack(alignment: .leading, spacing: HXSpace.xxs) {
                        ForEach(metaParts, id: \.self) { part in
                            Text(verbatim: part).hxText(.meta).lineLimit(1)
                        }
                    }
                }
            }
            .padding(.horizontal, padding)
            .padding(.vertical, style == .tile ? HXSpace.sm : HXSpace.cardInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .hxClippedCard()
        .contentShape(shape)
        // One element reading the title and the meta, in both styles; the cover is decorative.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [item.title, meta].filter { !$0.isEmpty }.joined(separator: ", ")))
    }
}

// MARK: - Loading placeholders

/// A module list's first frame while it loads with no saved copy: redacted rows, cover cards or the
/// month's grid, in the shape of what's coming (DESIGN.md § Motion), never a spinner. Static: drawn
/// once, nothing animates. Pair it with `.hxLoadSwap` on the state switch so the list crossfades in
/// where its placeholder stood.
struct BrainListPlaceholder: View {
    let module: BrainModuleID
    /// Laid out as a row inside a `List` (under the chip bar) instead of filling the screen.
    var inline = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let titles = ["A page you saved", "Something you wrote down", "A longer note from last month",
                                 "Notes", "One more page in the list", "A short one", "Another page", "The last one"]

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: inline ? nil : .infinity, alignment: .top)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Loading \(module.defaultTitle)"))
    }

    @ViewBuilder
    private var content: some View {
        switch module {
        case .articles, .highlights: cards
        case .journal: month
        case .people, .wiki, .letters, .memories, .us, .threads: rows
        }
    }

    /// `HXRow`s with stand-in words, redacted, on the list's neutral card, leading as the module's
    /// rows do: a monogram for People, the module tile for Letters, nothing for the wiki.
    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.titles.enumerated()), id: \.offset) { index, title in
                if index > 0 { BrainHomeDivider() }
                HXRow(
                    leading: { leadingMark },
                    title: title,
                    subtitle: "Its first line, as the list shows it",
                    subtitleLineLimit: 1
                )
                .padding(.horizontal, HXSpace.cardInset)
                .padding(.vertical, HXSpace.sm)
            }
        }
        .redacted(reason: .placeholder)
        .hxCard()
        .padding(.horizontal, inline ? 0 : HXSpace.gutter)
    }

    @ViewBuilder
    private var leadingMark: some View {
        switch module {
        case .people:
            Circle()
                .fill(Color(.tertiarySystemFill))
                .frame(width: BrainStyle.thumbnailSize, height: BrainStyle.thumbnailSize)
        case .letters, .us:
            BrainModuleIcon(systemName: module.symbolName)
        default:
            EmptyView()
        }
    }

    /// Two rows of cover cards at the grid's columns.
    private var cards: some View {
        let columns = BrainListLayout.columnCount(2, dynamicType: dynamicTypeSize)
        return VStack(spacing: HXSpace.md) {
            ForEach(0..<2, id: \.self) { _ in
                HStack(alignment: .top, spacing: HXSpace.md) {
                    ForEach(0..<columns, id: \.self) { _ in card }
                }
            }
        }
        .padding(.horizontal, inline ? 0 : HXSpace.lg)
        .padding(.vertical, HXSpace.md / 2)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color(.tertiarySystemFill)
                .aspectRatio(BrainStyle.coverAspectRatio, contentMode: .fit)
            HXPlaceholderLines(trailingInsets: [0, 48])
                .padding(.horizontal, HXSpace.cardInset)
                .padding(.vertical, HXSpace.cardInset)
        }
        .frame(maxWidth: .infinity)
        .hxClippedCard()
    }

    /// This month's grid with no entries yet, redacted.
    private var month: some View {
        let today = BrainJournalCalendarLayout.todayKey(.now)
        return VStack(alignment: .leading, spacing: HXSpace.xl) {
            ForEach(BrainJournalCalendarLayout.months(oldest: today, newest: today)) { month in
                BrainJournalMonthView(month: month, entries: [:], todayKey: today, entryCount: nil)
            }
        }
        .redacted(reason: .placeholder)
        .padding(HXSpace.lg)
        .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
    }
}

/// A page's first frame while it loads with no saved copy: a title, a meta line and two paragraphs,
/// at the reader's gutter and width. Brain pages, highlight books and Prep gaps use it. Static, like
/// `HXPlaceholderLines`; pair it with `.hxLoadSwap`.
struct BrainPagePlaceholder: View {
    /// What VoiceOver hears: "Loading page", "Loading lesson".
    var label = "Loading page"
    @ScaledMetric(relativeTo: .title) private var titleHeight: CGFloat = 22
    @ScaledMetric(relativeTo: .caption) private var metaHeight: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.lg) {
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                Capsule()
                    .fill(Color(.tertiarySystemFill))
                    .frame(height: titleHeight)
                    .padding(.trailing, 72)
                Capsule()
                    .fill(Color(.tertiarySystemFill))
                    .frame(width: 140, height: metaHeight)
            }
            HXPlaceholderLines(trailingInsets: [0, 0, 24, 0, 120])
                .padding(.top, HXSpace.sm)
            HXPlaceholderLines(trailingInsets: [0, 16, 0, 88])
        }
        .padding(HXSpace.lg)
        .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
    }
}

#if DEBUG
#Preview("Rows, cards, chips") {
    let items = [
        BrainItem(module: .articles, id: "articles/one.md", title: "How to give feedback that lands",
                  subtitle: "Harvard Business Review", date: "2026-09-30", tags: ["communication"]),
        BrainItem(module: .wiki, id: "wiki/agents.md", title: "Agent loops", subtitle: "Concept",
                  date: "2026-08-12", tags: ["llm"])
    ]
    return ScrollView {
        VStack(alignment: .leading, spacing: HXSpace.lg) {
            HXSectionHeader(title: "Further reading", count: 12)
            ForEach(items) { item in
                HXRow(leading: {
                    BrainCoverView(spec: .make(id: item.id, tag: item.tags.first))
                        .frame(width: BrainStyle.thumbnailSize, height: BrainStyle.thumbnailSize)
                        .clipShape(RoundedRectangle(cornerRadius: HXRadius.xs, style: .continuous))
                }, title: item.title, subtitle: item.subtitle, trailing: "3")
            }
            HXRow(title: "Sam Rivera", subtitle: "Friend")
            HStack(spacing: HXSpace.sm) {
                HXFilterChip(tag: "career", selected: true)
                HXFilterChip(tag: "habits")
                HXFilterChip(tag: "llm")
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: HXSpace.md), GridItem(.flexible())],
                      spacing: HXSpace.md) {
                ForEach(items) { BrainCard(item: $0) }
            }
            Text(verbatim: "The obstacle is the way.")
                .hxText(.quote)
        }
        .padding(HXSpace.lg)
    }
    .background(Color.hxCanvas)
}
#endif
