import SwiftData
import SwiftUI

/// Where the user is in today's review deck: which day's deck, which batch of ten, which page.
struct BrainReviewPosition: Codable, Equatable {
    var day: String
    var batch: Int
    var index: Int
}

/// Per-server review position in UserDefaults. Keys end in `|<server absoluteString>` like
/// `DailyDeckStore`; `remove(for:)` runs when a server is removed.
struct BrainReviewStore {
    var defaults: UserDefaults = .standard

    private func key(_ server: URL) -> String { "brainReview.position|\(server.absoluteString)" }

    func position(for server: URL) -> BrainReviewPosition? {
        guard let data = defaults.data(forKey: key(server)) else { return nil }
        return try? JSONDecoder().decode(BrainReviewPosition.self, from: data)
    }

    func save(_ position: BrainReviewPosition, for server: URL) {
        guard let data = try? JSONEncoder().encode(position) else { return }
        defaults.set(data, forKey: key(server))
    }

    func remove(for server: URL) {
        defaults.removeObject(forKey: key(server))
    }

    /// `2026-10-14` in the device's time zone: the review deck's day is the user's day.
    static func today() -> String { DailyDeckPaths.day(Date()) }
}

/// One page of the review pager: a bite, then a closing summary.
enum BrainReviewPage: Identifiable, Hashable {
    case bite(BrainBite)
    case summary

    var id: String {
        switch self {
        case .bite(let bite): bite.id
        case .summary: "summary"
        }
    }
}

// MARK: - Copy and papers

extension BrainBite {
    /// The Daily Deck kind a bite matches: reading for ideas and takeaways, quote and book for
    /// saved words. Only its symbol is used, marking the bite in the summary's list.
    var deckPalette: DeckPalette {
        switch kind {
        case .quote: .quote
        case .highlight: .book
        case .idea, .takeaway, .unknown: .reading
        }
    }

    /// Every bite wears the Brain's paper; the kicker and symbol name its kind.
    var paper: HermexPaper { .knowledge }

    /// Quotes and highlights are someone's saved words: they get the serif and the quote mark.
    var quotesSavedWords: Bool { kind == .quote || kind == .highlight }
}

/// The review deck's words for a bite. English-only (personal fork).
enum BrainBiteCopy {
    /// The line above the bite: "Key idea · 2 of 5", "Your takeaway", "Quote", "Highlight".
    static func kicker(_ bite: BrainBite) -> String {
        switch bite.kind {
        case .idea, .unknown:
            guard let index = bite.index, let count = bite.count else { return "Key idea" }
            return "Key idea · \(index) of \(count)"
        case .takeaway: return "Your takeaway"
        case .quote: return "Quote"
        case .highlight: return "Highlight"
        }
    }

    /// The open card's foot button, naming the page it opens.
    static func open(_ bite: BrainBite) -> String {
        switch bite.ref.module {
        case .articles: "Open the article"
        case .highlights where bite.ref.id.hasPrefix("book:"): "Open the book"
        default: "Open the note"
        }
    }

    /// The bite's kind in one word, for the summary's rows.
    static func kind(_ bite: BrainBite) -> String {
        switch bite.kind {
        case .idea, .unknown: "Idea"
        case .takeaway: "Takeaway"
        case .quote: "Quote"
        case .highlight: "Highlight"
        }
    }

    /// "The Bitter Lesson · Rich Sutton": the source and its byline, whichever exist.
    static func attribution(_ bite: BrainBite) -> String? {
        let parts = [bite.ref.title, bite.byline]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}


/// One bite's words, parsed from Markdown once per deck rather than per drag frame.
struct BrainBiteText {
    let lead: AttributedString
    let detail: AttributedString?
    let accessibilityLabel: String
    /// The bite's row on the summary card: its source, or its own words when the source has no title.
    let summaryTitle: String

    init(bite: BrainBite) {
        lead = BrainArticleDigestView.inlineMarkdown(bite.text)
        summaryTitle = bite.ref.title.isEmpty ? String(lead.characters) : bite.ref.title
        let detailText = bite.detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        detail = detailText.isEmpty ? nil : BrainArticleDigestView.inlineMarkdown(detailText)
        accessibilityLabel = [BrainBiteCopy.kicker(bite), String(lead.characters), BrainBiteCopy.attribution(bite), bite.detail]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ". ")
    }
}

// MARK: - Review screen

/// Today's review as its own screen, opened from the Brain home's Today list: the deck of
/// bites fills the screen, ending on the summary card. The position is saved per server and
/// day, so the home's row and this screen agree.
struct BrainReviewView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: BrainHomeViewModel
    /// Pushes a bite's page onto the shell's stack.
    private let push: (BrainRoute) -> Void

    init(server: URL, modelContext: ModelContext, onAPIError: @escaping (Error) -> Void,
         push: @escaping (BrainRoute) -> Void) {
        let client = APIClientBrainAdapter(apiClient: APIClient(baseURL: server))
        let cache = BrainCacheHandle(server: server, context: modelContext)
        _viewModel = State(initialValue: BrainHomeViewModel(client: client, cache: cache, onAPIError: onAPIError))
        self.push = push
    }

    var body: some View {
        content
            .hxLoadSwap(phase)
            .hxNavigationTitle("Review", subtitle: subtitle)
            .background(Color.hxCanvas.ignoresSafeArea())
            // The saved deck before the first frame, so the zoom into the review lands on its cards.
            .onAppear { viewModel.showSavedDeck() }
            .task { await viewModel.load() }
            .onChange(of: scenePhase) { _, phase in
                // Left open overnight, the deck moves on to the new day's ten.
                if phase == .active, viewModel.needsNewDay { Task { await viewModel.load() } }
            }
    }

    private var subtitle: String? {
        let bites = viewModel.home.bites.count
        guard bites > 0 else { return nil }
        return viewModel.reviewIndex >= bites ? "Done" : "\(viewModel.reviewIndex + 1) of \(bites)"
    }

    /// Which branch `content` shows, for `.hxLoadSwap`: the placeholder gives way to the deck (or to a
    /// failure, or an empty day) on one crossfade, and a refreshed deck never fades the screen.
    enum Phase: Hashable { case deck, loading, failed, empty }

    /// The deck stands on its own: it shows whatever the module list did, and until its fetch has
    /// answered an empty deck is still loading, not an empty day.
    static func phase(hasPages: Bool, deckSettled: Bool, modulesFailed: Bool, deckFailed: Bool) -> Phase {
        if hasPages { return .deck }
        guard deckSettled else { return .loading }
        return modulesFailed || deckFailed ? .failed : .empty
    }

    private var modulesFailure: String? {
        if case .failed(let message) = viewModel.state { return message }
        return nil
    }

    private var phase: Phase {
        Self.phase(hasPages: !viewModel.reviewPages.isEmpty, deckSettled: viewModel.deckSettled,
                   modulesFailed: modulesFailure != nil, deckFailed: viewModel.deckFailed)
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .deck:
            deck
                .padding(.horizontal, HXSpace.gutter)
                .padding(.vertical, HXSpace.md)
        case .loading:
            BrainReviewPlaceholder()
                .padding(.horizontal, HXSpace.gutter)
                .padding(.vertical, HXSpace.md)
        case .failed:
            HXFailedView(title: "Couldn't load the review",
                         message: modulesFailure ?? "Check your connection and try again.") {
                Task { await viewModel.load() }
            }
        case .empty:
            // The Brain's paper, so the symbol and the line wear its glow on the canvas.
            HXEmptyState(symbol: "rectangle.stack", title: "Nothing to review today",
                         message: "Bites come from articles and highlights you've saved.")
                .environment(\.hxPaper, BrainModuleID.wiki.paper)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var deck: some View {
        let bites = viewModel.home.bites
        // Built here, not in the card closure, which `CardStack` calls again on every drag frame.
        let titles = bites.prefix(BrainReviewSummaryCard.shown).map { viewModel.biteTexts[$0.id]?.summaryTitle ?? $0.ref.title }
        return CardStack(
            pages: viewModel.reviewPages,
            index: $viewModel.reviewIndex,
            tilt: { DeckStackView.tilt(ofID: $0.id) },
            // The summary is neutral and has no wake, so no light gathers on it.
            glow: { if case .bite(let bite) = $0 { bite.paper.glow } else { nil } },
            // A bite sits 12 points down in its seat (`BrainDeckCard`'s own padding).
            mark: { size in
                let mark = BrainDeckCard<EmptyView>.mark(in: size)
                return CGPoint(x: mark.x, y: mark.y + 12)
            }
        ) { page, contentOpacity in
            switch page {
            case .bite(let bite):
                BrainBiteCard(bite: bite, text: viewModel.biteTexts[bite.id] ?? BrainBiteText(bite: bite),
                              open: { push(Self.route(bite)) }, contentOpacity: contentOpacity,
                              isOnTop: viewModel.reviewPages.indices.contains(viewModel.reviewIndex)
                                  && viewModel.reviewPages[viewModel.reviewIndex].id == page.id)
            case .summary:
                BrainReviewSummaryCard(bites: bites, titles: titles, hasMore: viewModel.home.hasMore,
                                       failed: viewModel.dealMoreFailed,
                                       onMore: { await viewModel.dealMore() }, contentOpacity: contentOpacity)
            }
        } edge: { page in
            // Far down the stack only the card's paper shows, peeking out askew.
            let role = Self.cardRole(page)
            role.shape
                .fill(role.fill)
                .hxShadow(.stacked)
                .padding(.vertical, 12)
        }
    }

    private static func route(_ bite: BrainBite) -> BrainRoute {
        .bite(bite.ref.module, bite.ref.id, idea: bite.kind == .idea ? bite.index : nil)
    }

    private static func cardRole(_ page: BrainReviewPage) -> HXCardRole {
        switch page {
        case .bite(let bite): .glow(bite.paper)
        case .summary: .summary
        }
    }
}

/// The review's first frame on a day this device hasn't kept: one card in the bites' paper where the
/// deck's top card will land, a kicker and its words as static lines. Never animates (DESIGN.md §
/// Motion, Loading). Paired with `.hxLoadSwap`.
private struct BrainReviewPlaceholder: View {
    var body: some View {
        // Every bite wears the Brain's paper.
        let paper = BrainModuleID.wiki.paper
        VStack(alignment: .leading, spacing: HXSpace.xl) {
            HXPlaceholderLines(trailingInsets: [200], paper: paper)
            HXPlaceholderLines(trailingInsets: [0, 0, 56], paper: paper)
            HXPlaceholderLines(trailingInsets: [0, 24, 0, 120], paper: paper)
            Spacer(minLength: 0)
        }
        .padding(HXSpace.glowInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .hxCardSurface(.glow(paper))
        // The deck's own insets: a card's 12 pt above and below, and the stack's peek under it.
        .padding(.vertical, HXSpace.md)
        .padding(.bottom, HXSpace.lg)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Loading the review"))
    }
}

// MARK: - Deck card

/// A card of a Brain swipe deck, drawn like a Daily Deck reading card: a glow card in `paper`
/// (`xl` corners, the `paper` shadow) whose words scroll inside it with the shared
/// `moreBelowHint`. A tap opens the card to fill the screen (`opensAsFullCard`), where `open`
/// becomes the foot button ("Open the article"). The review's bites and a person's timeline use it.
struct BrainDeckCard<Content: View>: View {
    let paper: HermexPaper
    /// "Open the article": the open card's foot button, when the card has a page to open.
    let footer: String
    let open: (() -> Void)?
    let accessibilityLabel: String
    var accessibilityValue: String = ""
    /// One line pinned above the footer, outside the scrolling words (a same-day journal entry).
    var footnote: AttributedString?
    /// Cards under the top one show only their paper; their words fade in as they rise.
    var contentOpacity: Double = 1
    /// The card opened to fill the screen: its words without the card's own surface, and
    /// `open` as the foot button instead of the footer row.
    var isOpen = false
    /// In a stack: the card's id (its own stars) and whether it is the top card, so it wakes once
    /// as it comes on top (DESIGN.md § Light). Nil outside a stack.
    var stacked: (id: String, isOnTop: Bool)?
    @ViewBuilder let content: () -> Content

    /// Where the card's light gathers and leaves from: its top trailing corner.
    static func mark(in size: CGSize) -> CGPoint { CGPoint(x: size.width - 29, y: 29) }

    var body: some View {
        let words = VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.horizontal, 24)
                    .padding(.top, 28)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            // Short cards leave the drag to the screen's own scroll view.
            .scrollBounceBehavior(.basedOnSize)
            .moreBelowHint(fill: paper.card, mark: paper.glow)
            if let footnote {
                Text(footnote)
                    .font(AppFont.serif(style: .caption))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 22)
            }
        }
        .foregroundStyle(paper.glow)
        .opacity(contentOpacity)

        if isOpen {
            words
        } else {
            words
                .tint(.accentColor) // design-drift: allow links in a bite stay Nous blue, as on the open card
                .hxWake(stacked?.isOnTop ?? false, seed: stacked?.id ?? footer, from: Self.mark(in:), color: paper.glow) { _, isOnTop in isOnTop }
                .hxCardSurface(.glow(paper), clipsContent: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: accessibilityLabel))
                .accessibilityValue(Text(verbatim: accessibilityValue))
                // A tap opens the card itself; its foot button then opens the page.
                .opensAsFullCard(.glow(paper), seed: stacked?.id, action: open.map { HXCardAction(title: footer, perform: $0) }) {
                    BrainDeckCard(paper: paper, footer: footer, open: open, accessibilityLabel: accessibilityLabel,
                                  accessibilityValue: accessibilityValue, footnote: footnote, isOpen: true,
                                  content: content)
                }
                .padding(.vertical, 12)
        }
    }
}

// MARK: - Bite card

/// One bite of the review deck, drawn like a Daily Deck reading card (`DeckCardView.reading`):
/// a `BrainDeckCard` in the bite's paper with its kicker, the lead (serif for saved words), the
/// attribution in the glow, and the detail. Long text scrolls inside the card. A tap opens the
/// card full screen with the bite's page as its foot button; swiping pages the deck.
struct BrainBiteCard: View {
    let bite: BrainBite
    /// The bite's words, parsed once per deck (`BrainHomeViewModel.biteTexts`).
    let text: BrainBiteText
    let open: () -> Void
    /// Cards under the top one show only their paper; their words fade in as they rise.
    var contentOpacity: Double = 1
    /// The top card of the review stack.
    var isOnTop = false

    var body: some View {
        BrainDeckCard(paper: bite.paper, footer: BrainBiteCopy.open(bite), open: open,
                      accessibilityLabel: accessibilityLabel, contentOpacity: contentOpacity,
                      stacked: (bite.id, isOnTop)) {
            reading
        }
    }

    @ViewBuilder
    private var reading: some View {
        Text(verbatim: BrainBiteCopy.kicker(bite))
            .font(AppFont.footnote(weight: .semibold))
        if bite.quotesSavedWords {
            Image(systemName: "quote.opening")
                .font(AppFont.display(style: .largeTitle, weight: .semibold))
                .opacity(0.22)
                .padding(.top, 18)
                .accessibilityHidden(true)
        }
        Text(text.lead)
            .font(Self.leadFont(for: bite))
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, bite.quotesSavedWords ? 10 : 14)
        if let attribution = BrainBiteCopy.attribution(bite) {
            Text(verbatim: attribution)
                .font(AppFont.subheadline(weight: .medium))
                .padding(.top, 12)
        }
        if let detail = text.detail {
            Text(detail)
                .font(AppFont.body())
                .lineSpacing(4)
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 22)
        }
    }

    private var accessibilityLabel: String { text.accessibilityLabel }

    /// The Daily Deck's lead sizes (`DeckCardText.leadStyle`); the serif for saved words, the
    /// rounded display voice otherwise.
    static func leadFont(for bite: BrainBite) -> Font {
        let style = DeckCardText.leadStyle(length: bite.text.count, isQuote: bite.kind == .quote)
        return bite.quotesSavedWords ? AppFont.serif(style: style) : AppFont.display(style: style, weight: .semibold)
    }
}

// MARK: - Summary card

/// The deck's last page: a neutral card like the Brief opener, listing the batch's bites
/// (five, then "+ N more"), with "Ten more" when the server has another batch.
struct BrainReviewSummaryCard: View {
    let bites: [BrainBite]
    /// The listed bites' titles, in order, built once per deck (`BrainBiteText.summaryTitle`): the
    /// stack redraws this card on every drag frame.
    let titles: [String]
    let hasMore: Bool
    /// The last "Ten more" failed.
    var failed = false
    let onMore: () async -> Void
    var contentOpacity: Double = 1

    @State private var isDealing = false

    /// How many bites the card lists before "+ N more".
    static let shown = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "That's today's ten")
                        .font(AppFont.display(style: .title2, weight: .semibold))
                        .foregroundStyle(Color.hxTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: "New bites tomorrow morning.")
                        .font(AppFont.subheadline())
                        .foregroundStyle(Color.hxTextSecondary)
                        .padding(.top, 4)
                    VStack(spacing: 0) {
                        ForEach(Array(zip(bites, titles)), id: \.0.id) { bite, title in
                            let paper = bite.paper
                            // A Brief opener row, with the kind in its glow.
                            DeckAheadRow(symbol: bite.deckPalette.symbol, ink: paper.glow, wash: paper.wash,
                                         title: title, kind: BrainBiteCopy.kind(bite), kindColor: paper.glow)
                        }
                        if bites.count > Self.shown {
                            Text(verbatim: "+ \(bites.count - Self.shown) more")
                                .font(AppFont.subheadline())
                                .foregroundStyle(Color.hxTextSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 7)
                        }
                    }
                    .padding(.top, 16)
                }
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            if hasMore, failed, !isDealing {
                HXFailedView(title: "Couldn't get ten more", style: .inline, retry: dealMore)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
            } else if hasMore {
                Button(action: dealMore) {
                    // The style draws a neutral capsule on the app's surface; the label takes
                    // Nous blue while enabled, since this is a control (DESIGN.md principle 5);
                    // during a fetch the label takes the style's disabled foreground (a label color
                    // would otherwise override it).
                    Text(verbatim: "Ten more").foregroundStyle(isDealing ? Color.hxTextSecondary : Color.accentColor)
                }
                .buttonStyle(.chatDecision(.secondary))
                .disabled(isDealing)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .opacity(contentOpacity)
        .hxCardSurface(.summary, clipsContent: true)
        .padding(.vertical, 12)
    }

    private func dealMore() {
        guard !isDealing else { return }
        isDealing = true
        Task {
            await onMore()
            isDealing = false
        }
    }
}
