import Charts
import MessageUI
import SwiftUI

/// One card of the Daily Deck stack, a glow card in its kind's paper (`DeckPalette`). A card
/// leads with its takeaway in large rounded type (serif when it quotes your saved words) and
/// scrolls into the rest: context, the question, and your reflection. Writing happens in `ReflectionSheet`, so a card never holds a text
/// field and long text never fights the swipe. Pulling up past a card's end opens feedback on it.
struct DeckPageView: View {
    let page: DeckPage
    let viewModel: DailyDeckViewModel
    let file: () -> Void
    /// Opens Send feedback for this page; nil where the server takes no feedback.
    var feedback: (() -> Void)?
    /// Cards under the top one show only their paper; their words fade in as they rise.
    var contentOpacity: Double = 1
    /// The card opened to fill the screen: its words without the card's own surface.
    var isOpen = false

    @Environment(\.openBrainRoute) private var openBrainRoute
    @Environment(\.openShellScreen) private var openShellScreen
    @Environment(DailyAskModel.self) private var askModel: DailyAskModel?
    /// The Sleep screen, opened from the sleep card's foot button.
    @State private var showsSleep = false

    /// Where a card's light gathers and leaves from, in a card of `size`: its top trailing
    /// corner, on the corner mark of a card that wears one.
    static func mark(in size: CGSize) -> CGPoint { CGPoint(x: size.width - 29, y: 29) }

    var body: some View {
        let palette = DeckPalette.of(page, inV2Weekly: viewModel.isSealedWeekly)
        // A swipe changes only `contentOpacity`, so the words compare equal and don't redraw each frame.
        let words = DeckPageWords(page: page, palette: palette, viewModel: viewModel, file: file,
                                  feedback: feedback, isOpen: isOpen)
            .equatable()
            .opacity(contentOpacity)
        if isOpen {
            words
        } else {
            words
                // The card wakes once as it comes on top: the page turned to it, or the fan picked it.
                .hxWake(viewModel.currentPage?.id == page.id, seed: page.id, from: Self.mark(in:), color: palette.cardRole.titleColor) { _, isOnTop in isOnTop }
                .hxCardSurface(palette.cardRole, clipsContent: true)
                .opensAsFullCard(palette.cardRole, title: palette.name, seed: page.id, action: sourceAction) {
                    // No swipe-up feedback here: its sheet belongs to the deck under the open card.
                    DeckPageView(page: page, viewModel: viewModel, file: file, isOpen: true)
                        .onAppear { viewModel.screenAppeared() }
                        .onDisappear { viewModel.screenDisappeared() }
                }
                .padding(.vertical, 12)
                .sheet(isPresented: $showsSleep) {
                    let deck = viewModel
                    SleepView(viewModel: SleepViewModel(today: SleepNight.dayFormatter.date(from: deck.date) ?? .now) {
                        try await deck.sleepHistory()
                    })
                }
        }
    }

    /// The open card's foot button: the module a card is about ("Open the goal", "Open Meals", "Open Body",
    /// "Open Sleep"), "Open the page" when its source is a Brain page, and "Open Prep" on today's Ask once it
    /// is acted on.
    private var sourceAction: HXCardAction? {
        guard case .card(let card) = page else { return nil }
        if card.type == .sleep {
            return HXCardAction(title: "Open Sleep") { [viewModel] in
                viewModel.opened("module", on: card.id)
                showsSleep = true
            }
        }
        if let module = card.moduleDestination, openShellScreen.isAvailable {
            return HXCardAction(title: module.title) { [viewModel, openShellScreen] in
                viewModel.opened("module", on: card.id)
                openShellScreen(module.screen)
            }
        }
        guard openBrainRoute.isAvailable else { return nil }
        let (open, deck) = (openBrainRoute, viewModel)
        if card.type == .ask, let askModel, askModel.isLive(for: viewModel.date),
           case .loaded(let ask) = askModel.state, let outcome = ask.outcome, DailyAskBody.opensPrep(outcome) {
            return HXCardAction(title: "Open Prep") { open(.prep(.home)) }
        }
        guard let route = card.sourceRoute else { return nil }
        return HXCardAction(title: DeckCard.openTitle(for: route)) {
            deck.opened("source", on: card.id)
            open(route)
        }
    }
}

/// A page's words without its surface. Equal while the page, its palette and the deck are, whatever
/// closures it was handed: the stack rebuilds those on every frame of a swipe. What the words read
/// from the deck redraws them through observation, as before.
private struct DeckPageWords: View, Equatable {
    let page: DeckPage
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel
    let file: () -> Void
    let feedback: (() -> Void)?
    let isOpen: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.page == rhs.page && lhs.palette == rhs.palette && lhs.viewModel === rhs.viewModel
            && lhs.isOpen == rhs.isOpen && (lhs.feedback == nil) == (rhs.feedback == nil)
    }

    var body: some View {
        switch page {
        case .card(let card):
            DeckCardView(card: card, palette: palette, viewModel: viewModel, file: file, feedback: feedback, isOpen: isOpen)
        case .followUps(let cards):
            FollowUpsPage(cards: cards, viewModel: viewModel, feedback: feedback)
        }
    }
}

/// A single card: lead, attribution, detail, question, reflection.
struct DeckCardView: View {
    let card: DeckCard
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel
    let file: () -> Void
    let feedback: (() -> Void)?
    /// Opened to fill the screen, over the deck: a button that turns the deck's page is left out.
    var isOpen = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Today's morning deck only: earlier cards to rate, offered on the closing card.
    @Environment(LabelQueueViewModel.self) private var labelQueue: LabelQueueViewModel?
    /// The goal card's model, whose landed check-ins the close's tracker answers with a haptic.
    @Environment(GoalsHomeViewModel.self) private var goalCheckIns: GoalsHomeViewModel?
    @Environment(\.openBrainRoute) private var openBrainRoute
    @Environment(\.hxIsOpenCard) private var isOpenCard
    @Environment(\.deckSwipeGuard) private var swipeGuard
    /// What the open writing sheet writes (the answer's text, or the story card's written telling);
    /// nil while it is closed. The sheet is built from this value itself, never from a copy of it
    /// captured before the tap.
    @State private var writing: ReflectionTarget?
    /// The sleep card's numbers, shown before rating when asked for.
    @State private var showsNumbers = false
    /// The Sleep screen, opened from the sleep card's numbers.
    @State private var showsSleepHistory = false
    /// The card's diagram, while its sheet is open.
    @State private var openDiagram: BriefDiagramIndex.Entry?
    /// The week's divider: his intention shown in full.
    @State private var showsFullIntention = false
    /// The week's divider: a new question was asked on this screen, so the "Why?" note shows.
    @State private var hasAskedNewQuestion = false
    @State private var endInView = false
    /// The card's main invitation ("Write a reflection"), pinned to the card's foot until he has written.
    @State private var footInvitation: String?
    /// A card's own main action ("Record", "Keep this one"), pinned to the foot the same way.
    @State private var footAction: DeckFootAction?
    /// A lesson card's step, which its foot button walks.
    @State private var lessonStep = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var chipRowGap: CGFloat { dynamicTypeSize.chipRowGap }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch card.type {
                case .headline: opener
                case .section: section
                case .front: frontDivider
                case .close: close
                case .sleep: sleep
                case .goal: goal
                case .changes: DeckChangesCard(card: card, palette: palette, viewModel: viewModel)
                case .ask: ask
                case .search:
                    DeckSearchCard(card: card, palette: palette, deckDate: viewModel.date)
                    DeckFootnote(card: card, palette: palette)
                case .lesson:
                    if let lesson = card.lesson {
                        DeckLessonCard(card: card, lesson: lesson, palette: palette,
                                       isCurrent: isOpen || viewModel.currentCardID == card.id, step: $lessonStep)
                    } else { reading }
                case .dinner: dinner
                case .habits: habits
                case .decision:
                    FollowUpRow(card: card, viewModel: viewModel, palette: palette, isPage: true)
                    // The week's question closes the Reflect chapter; other follow-ups carry no chapter.
                    if card.chapter != nil { DeckFootnote(card: card, palette: palette) }
                case .cover: WeekCoverCard(card: card, palette: palette, viewModel: viewModel)
                case .lastIntention: WeekLastIntentionCard(card: card, palette: palette, viewModel: viewModel)
                case .value where card.month != nil: MonthValueCard(card: card, palette: palette, viewModel: viewModel)
                case .value: WeekValueCard(card: card, palette: palette, viewModel: viewModel)
                case .intention: WeekIntentionCard(card: card, palette: palette, viewModel: viewModel)
                case .keepsakes: WeekKeepsakesCard(card: card, palette: palette, viewModel: viewModel)
                case .training: WeekTrainingCard(card: card, palette: palette, model: viewModel.training)
                case .weekMoney: WeekMoneyCard(card: card, palette: palette, viewModel: viewModel)
                case .monthCover: MonthCoverCard(card: card, palette: palette, viewModel: viewModel)
                case .monthWeeks: MonthWeeksCard(card: card, palette: palette, viewModel: viewModel)
                case .monthDots: MonthDotsCard(card: card, palette: palette, viewModel: viewModel)
                case .monthInsight: MonthInsightCard(card: card, palette: palette, viewModel: viewModel)
                case .monthSleep: MonthSleepCard(card: card, palette: palette, viewModel: viewModel)
                case .monthQuestion: MonthQuestionCard(card: card, palette: palette, viewModel: viewModel)
                case .weekHeld: WeekHeldCard(card: card, palette: palette, viewModel: viewModel)
                case .weekPlan: WeekPlanCard(card: card, palette: palette, viewModel: viewModel)
                case .weekLetter: WeekLetterCard(card: card, palette: palette, viewModel: viewModel)
                case .weekValues: WeekValuesCard(card: card, palette: palette, viewModel: viewModel)
                default:
                    if card.isStoryPick {
                        DeckStoryPickCard(card: card, palette: palette, viewModel: viewModel) { openWriting() }
                    } else if card.isStory {
                        DeckStoryCard(card: card, palette: palette, viewModel: viewModel, isOpen: isOpen) { target in
                            openWriting(target)
                        }
                    } else if let look = card.look {
                        DeckLookCard(card: card, look: look, palette: palette, viewModel: viewModel) { openWriting($0) }
                    } else if card.isIdea { idea } else if isJobCard { jobReading } else { reading }
                }
                // Reaching the end of the card counts toward the style learner's usage (`DeckSignals`). A short card's
                // end is in view while it is still the next card under the stack, so it's checked again on arrival.
                Color.clear.frame(height: 1)
                    .onScrollVisibilityChange(threshold: 0.9) { visible in
                        endInView = visible
                        if visible { viewModel.reachedEnd(card.id) }
                    }
                    .onChange(of: viewModel.currentCardID) { _, id in
                        if endInView, id == card.id { viewModel.reachedEnd(card.id) }
                    }
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, HXSpace.glowInset)
            .padding(.top, 28)
            .padding(.bottom, HXSpace.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onPreferenceChange(DeckFootInvitationKey.self) { invitation in
                withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { footInvitation = invitation }
            }
            .onPreferenceChange(DeckFootActionKey.self) { action in
                withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { footAction = action }
            }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .moreBelowHint(fill: palette.paper, mark: palette.ink)
        .swipeUpForFeedback(mark: palette.ink, action: feedback)
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .preference(key: HXCardHasFootKey.self, value: hasFoot)
        .overlay(alignment: .topTrailing) {
            // A card that names its kind in its first line doesn't wear the corner mark too.
            if !showsKindLabel {
                Image(systemName: palette.symbol)
                    .font(AppFont.body(weight: .medium))
                    .foregroundStyle(palette.ink.opacity(0.35))
                    .padding(18)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(palette.ink)
        .tint(palette.ink)
        // A glow card's choices wear its paper; a neutral card's stay Nous blue.
        .environment(\.hxPaper, palette.isNeutralCard ? nil : palette.colors)
        .sheet(item: $writing) { target in
            ReflectionSheet(card: card, palette: palette, viewModel: viewModel, target: target)
        }
        .sheet(isPresented: $showsSleepHistory) {
            let deck = viewModel
            SleepView(viewModel: SleepViewModel(today: SleepNight.dayFormatter.date(from: deck.date) ?? .now) {
                try await deck.sleepHistory()
            })
        }
        .sheet(item: $openDiagram) { entry in
            DiagramSheet(title: entry.title ?? "Diagram", paper: palette.isNeutralCard ? nil : palette.colors) { [viewModel] in try await viewModel.diagramFragment(entry) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: palette.name))
    }

    // MARK: Reading cards

    @ViewBuilder
    private var reading: some View {
        let text = DeckCardText(card)
        if card.itemKind == "quote" {
            Image(systemName: "quote.opening")
                .font(AppFont.display(style: .largeTitle, weight: .semibold))
                .foregroundStyle(palette.ink.opacity(0.22))
                .padding(.bottom, 10)
                .accessibilityHidden(true)
        }
        if card.isLetter, let countdown = card.lines.first {
            // The countdown to her birth, then her age; the date it counts from underneath.
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: countdown)
                    .font(AppFont.display(style: .title3, weight: .semibold))
                ForEach(card.lines.dropFirst(), id: \.self) { line in
                    Text(verbatim: line).font(AppFont.footnote(weight: .medium))
                }
            }
            .padding(.trailing, 30)
            .padding(.bottom, 18)
            .accessibilityElement(children: .combine)
        }
        if card.isMandarin {
            DeckMandarinCard(card: card, palette: palette, asked: viewModel.question(for: card),
                             practice: viewModel.mandarinPractice(for: card),
                             answered: viewModel.answer(for: card)?.text, onAnswer: answerMandarin)
        }
        // A question that leads is the one on screen: Regenerate or his own replaces it here too.
        if !card.isMandarin, let lead = text.leadIsQuestion ? viewModel.question(for: card) : text.lead {
            Text(card.markdown(lead))
                .font(DeckCardText.leadFont(for: card, lead: lead))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 30)
                .textSelection(.enabled)
        }
        if let attribution = text.attribution {
            Text(verbatim: attribution)
                .font(AppFont.subheadline(weight: .medium))
                .foregroundStyle(palette.ink)
                .padding(.top, 12)
        }
        diagramButtons
        if !card.isMandarin, let detail = text.detail {
            Text(card.markdown(detail))
                .font(AppFont.body())
                .lineSpacing(4)
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 22)
                .textSelection(.enabled)
        }
        if let piece = card.piece {
            PieceArgument(piece: piece, palette: palette).padding(.top, 22)
        }
        if !card.points.isEmpty {
            MoodChart(points: card.points, palette: palette).padding(.top, 22)
        }
        if !card.meters.isEmpty {
            GoalMeters(meters: card.meters, palette: palette).padding(.top, 22)
        }
        if !card.entries.isEmpty {
            RecapList(entries: card.entries, palette: palette).padding(.top, 22)
        }
        if !card.isMandarin, !text.leadIsQuestion, let question = viewModel.question(for: card) {
            Text(verbatim: question)
                .font(AppFont.display(style: .title3, weight: .semibold))
                .foregroundStyle(palette.headline(for: question))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 28)
                .id(question)
                .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
        }
        if let traits = card.selfRatings {
            selfRatings(traits).padding(.top, 18)
        } else if card.takesText, !card.isMandarin {
            reflection(DeckCopy.invitation(for: card), pinned: true)
                .padding(.top, 16)
        }
        DeckFootnote(card: card, palette: palette)
    }

    /// Secondary buttons in the card's paper, so "Write a reflection" stays the one filled button: a Piece
    /// card's map first, then a diagram of its topic when there is one.
    private var diagramButtons: some View {
        ForEach(Array(viewModel.diagrams(for: card).enumerated()), id: \.element.id) { index, diagram in
            Button {
                viewModel.opened(diagram.isMap ? "map" : "diagram", on: card.id)
                openDiagram = diagram
            } label: { OpenDiagramLabel(paper: palette.colors, isMap: diagram.isMap) }
            .buttonStyle(.chatTactile(.capsule))
            .padding(.top, index == 0 ? 18 : 10)
            .accessibilityLabel(Text(verbatim: diagram.isMap ? "Open the map" : "Open the diagram: \(diagram.title ?? "interactive")"))
            .accessibilityHint(Text(verbatim: diagram.isMap ? "Opens the piece's parts and argument, step by step"
                                    : "Opens an interactive diagram"))
        }
    }

    // MARK: Idea cards

    /// An idea card, in the one order every idea card has: its kind line (saying "summary" when it was written
    /// without the source's text), the idea as a sentence, the source's lines in the serif, the take, what he
    /// wrote that it links to, the diagram, one question and the answer box. Next is pinned to the foot (`foot`).
    @ViewBuilder
    private var idea: some View {
        let idea = DeckIdea(card, palette: palette)
        DeckKindLabel(symbol: palette.symbol, text: idea.kindLine, ink: palette.secondaryInk)
        if let sentence = idea.sentence {
            Text(card.markdown(sentence))
                .font(AppFont.display(style: .title2, weight: .bold))
                .foregroundStyle(palette.headline(for: sentence))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.md)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
        }
        DeckIdeaBody(idea: idea, palette: palette, markdown: card.markdown)
        diagramButtons
        if let question = viewModel.question(for: card) {
            Text(verbatim: question)
                .font(AppFont.display(style: .headline, weight: .semibold))
                .foregroundStyle(palette.headline(for: question))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 24)
                .id(question)
                .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
        }
        // The words land when the sheet closes, as on every writing card, and light up what they connect to.
        let written = viewModel.shownText(for: card)
        Button { openWriting(.answer) } label: {
            DeckAnswerBoxLabel(text: written, prompt: "Your take", palette: palette)
        }
        .buttonStyle(.chatTactile(.card))
        .padding(.top, 12)
        .accessibilityLabel(Text(verbatim: written.flatMap { $0.isEmpty ? nil : "Your take: \($0). Edit" } ?? "Write your take"))
        if let found = viewModel.connections[card.id], openBrainRoute.isAvailable, !isOpenCard {
            connections(found).padding(.top, HXSpace.md)
        }
    }

    /// Turns to the next card; nil when it's open by itself or the last one. The card waiting under the stack has
    /// it too, so its foot doesn't arrive as the page turns, but only the card on top acts on it.
    private var nextCard: (() -> Void)? {
        guard !isOpen, let last = viewModel.visiblePages.last, last.id != card.id else { return nil }
        return {
            guard viewModel.currentCardID == card.id, viewModel.index < viewModel.visiblePages.count - 1 else { return }
            withAnimation(reduceMotion ? HXMotion.crossfade : HXMotion.card(reduceMotion: reduceMotion)) { viewModel.index += 1 }
        }
    }

    // MARK: Deck by job

    /// A deck by job's card drawn by the card anatomy (`jobReading`): every act card but the Mandarin card,
    /// whose own view stays. Sleep, goals, the Ask and follow-ups keep their views by type.
    private var isJobCard: Bool { card.act != nil && !card.isMandarin }

    /// Whether the card names its kind in its first line rather than in the corner.
    private var showsKindLabel: Bool {
        switch card.type {
        case .close: DeckAct.isByJob(viewModel.visiblePages)
        case .prompt, .reflect, .item, .unknown: isJobCard || card.isIdea || card.isMandarin || card.isStory || card.isStoryPick || card.look != nil
        case .training, .weekMoney, .habits: true
        case .lesson: card.lesson != nil
        default: false
        }
    }

    /// An act card, top to bottom: its kind label, its title, its body, and the one ask. No reason
    /// footnote and no `lines` subtitles; a letter's countdown sits in its kind label.
    @ViewBuilder
    private var jobReading: some View {
        DeckKindLabel(symbol: palette.symbol, text: card.kindLabel(palette, advisor: viewModel.deck?.advisor), ink: palette.secondaryInk)
        let text = DeckCardText(card)
        let isYearAgo = card.itemKind == "on_this_day"
        let title = card.asksInTitle ? (viewModel.question(for: card) ?? text.lead)
            : isYearAgo ? (card.title ?? text.lead) : text.lead
        // The photo leads both photo cards, so it is the cue and the question or his words follow it.
        if isYearAgo, let photo = card.photo {
            // A photo story taken on this date: the photo, then his words about it. It was answered already, so
            // there is no "Not this one" and no "Tell Atlas more"; the foot opens the story.
            DeckPhotoView(photo: photo, server: viewModel.server, paper: palette.colors,
                          load: { await viewModel.deckPhotoData(id: $0) }, opensFull: true)
                .padding(.top, HXSpace.md)
        } else if let photo = card.photo, card.thread != nil || card.type == .prompt {
            // A Looking back photo, with "Not this one" under it, above the question it asks.
            photoBlock(photo).padding(.top, HXSpace.md)
        }
        if let title {
            Text(card.markdown(title))
                .font(isYearAgo ? AppFont.serif(style: .title2)
                      : AppFont.display(style: .title2, weight: card.asksInTitle ? .semibold : .bold))
                .foregroundStyle(palette.headline(for: title))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.md)
                .textSelection(.enabled)
                .id(title)
                .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
                .accessibilityAddTraits(.isHeader)
        }
        jobBody(text, isYearAgo: isYearAgo)
        diagramButtons
        if let piece = card.piece {
            PieceArgument(piece: piece, palette: palette).padding(.top, 22)
        }
        let question = card.asksInTitle ? nil : viewModel.question(for: card).flatMap { $0 == title ? nil : $0 }
        if question != nil || card.selfRatings != nil || card.takesText {
            jobAsk(question)
        }
    }

    /// An act card's one ask under a hairline: its question (when the title isn't it), then the answer.
    private func jobAsk(_ question: String?) -> some View {
        let showsInline = question != nil || card.selfRatings != nil || hasAnswer || !card.returns.isEmpty
        return VStack(alignment: .leading, spacing: 14) {
            if let question {
                Text(verbatim: question)
                    .font(AppFont.display(style: .headline, weight: .semibold))
                    .foregroundStyle(palette.headline(for: question))
                    .fixedSize(horizontal: false, vertical: true)
                    .id(question)
                    .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
            }
            if let traits = card.selfRatings {
                selfRatings(traits)
            } else if card.takesText {
                reflection(DeckCopy.invitation(for: card), pinned: true)
            }
            if let photo = card.photo, card.itemKind != "on_this_day", !viewModel.hiddenPhotos.contains(photo.id), hasAnswer {
                let starting = viewModel.startingPhotoChat == card.id
                ChoiceButton(title: starting ? "Starting the chat…" : "Tell Atlas more", isSelected: false) {
                    Task { await viewModel.tellPhotoStory(card) }
                }
                .disabled(viewModel.startingPhotoChat != nil)
                .accessibilityLabel(Text(verbatim: "Tell Atlas more"))
                .accessibilityValue(Text(verbatim: starting ? "Starting" : ""))
                .accessibilityHint(Text(verbatim: "Opens a short chat about this photo"))
            }
            if !card.returns.isEmpty {
                returnsPicker
            }
        }
        // With only the invitation left, and that pinned to the card's foot, there is nothing
        // here to rule off: the foot carries its own hairline.
        .padding(.top, showsInline ? 16 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            if showsInline { HXRowDivider() }
        }
        .padding(.top, showsInline ? 24 : 0)
    }

    private var hasAnswer: Bool {
        !(viewModel.answer(for: card)?.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    /// A Looking back photo with "Not this one" under it; once hidden, a line saying so and Undo.
    @ViewBuilder
    private func photoBlock(_ photo: DeckPhoto) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if viewModel.hiddenPhotos.contains(photo.id) {
                // Undo goes under the words when they run long (large text), like the workout's undo line.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { hiddenLine; Spacer(minLength: 0); undoHide }
                    VStack(alignment: .leading, spacing: 8) { hiddenLine; undoHide }
                }
            } else {
                DeckPhotoView(photo: photo, server: viewModel.server, paper: palette.colors,
                              load: { await viewModel.deckPhotoData(id: $0) }, opensFull: true,
                              showsDate: !(photo.when.map { card.kindLabel(palette, advisor: viewModel.deck?.advisor).hasSuffix($0) } ?? false))
                ChoiceButton(title: "Not this one", isSelected: false) {
                    // A swipe that hid a photo for good is worse than one that flashed a sheet.
                    guard swipeGuard.allowsTap() else { return }
                    Task { await viewModel.setPhotoHidden(true, on: card) }
                }
                .accessibilityHint(Text(verbatim: "Hides this photo for good"))
            }
            if let error = viewModel.photoError, error.card == card.id {
                Text(verbatim: error.message)
                    .font(AppFont.footnote())
                    .foregroundStyle(palette.secondaryInk)
            }
        }
        // The block sits above the question, so hiding the photo moves the question up: it slides, not snaps.
        .animation(HXMotion.swap(reduceMotion: reduceMotion), value: viewModel.hiddenPhotos.contains(photo.id))
        .onChange(of: viewModel.photoError?.message) { _, message in
            if let message, viewModel.photoError?.card == card.id {
                AccessibilityNotification.Announcement(message).post()
            }
        }
    }

    private var hiddenLine: some View {
        Text(verbatim: "Hidden. This photo won't come back.")
            .font(AppFont.footnote())
            .foregroundStyle(palette.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var undoHide: some View {
        ChoiceButton(title: "Undo", isSelected: false) {
            Task { await viewModel.setPhotoHidden(false, on: card) }
        }
        .accessibilityHint(Text(verbatim: "Brings the photo back"))
    }

    /// "From today's idea · <title>" in the idea card's own paper, on a writing card whose prompt builds on it.
    private func fromIdeaChip(_ idea: DeckFromIdea) -> some View {
        let source = viewModel.cards.first { $0.id == idea.id }.map { DeckPalette.of($0) }
        return HXChip(paper: source?.colors ?? .knowledge, symbol: source?.symbol ?? "lightbulb",
                      label: "From today's idea · \(idea.title)", lines: 2,
                      isOnAnotherPaper: palette.wearsAnotherPaper(than: source?.colors ?? .knowledge))
    }

    /// "You saved · <title>", which opens the page it names when it has one.
    @ViewBuilder
    private func savedChip(_ saved: DeckSaved) -> some View {
        let chip = HXChip(paper: .knowledge, symbol: "lightbulb", label: "You saved · \(saved.title)", lines: 2,
                          isOnAnotherPaper: palette.wearsAnotherPaper(than: .knowledge))
        if let route = saved.route, openBrainRoute.isAvailable, !isOpenCard {
            Button {
                guard swipeGuard.allowsTap() else { return }
                viewModel.opened("source", on: card.id)
                openBrainRoute(route)
            } label: {
                chip.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.capsule))
            .accessibilityHint(Text(verbatim: "Opens the page"))
        } else {
            chip
        }
    }

    /// An act card's body: a check-in's or letter's thread, then the message that leads into its question (under
    /// its speaker when that isn't the card's voice); a year-ago entry's later words; anything else its
    /// attribution and detail. An idea card has its own layout (`idea`).
    @ViewBuilder
    private func jobBody(_ text: DeckCardText, isYearAgo: Bool) -> some View {
        if card.thread != nil || card.type == .prompt {
            if let idea = card.fromIdea {
                fromIdeaChip(idea).padding(.top, 14)
            }
            if let thread = card.thread {
                DeckThreadView(thread: thread, palette: palette).padding(.top, 18)
            }
            if card.type == .prompt, let context = card.context, context != viewModel.question(for: card) {
                VStack(alignment: .leading, spacing: 6) {
                    if let from = card.contextFrom {
                        Text(verbatim: from)
                            .font(AppFont.footnote(weight: .semibold))
                            .foregroundStyle(palette.secondaryInk)
                    }
                    Text(card.markdown(context))
                        .font(AppFont.body())
                        .lineSpacing(3)
                        .foregroundStyle(Color.hxTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .padding(.top, 18)
            }
            if let saved = card.saved {
                savedChip(saved).padding(.top, 14)
            }
        } else if isYearAgo {
            if let later = card.body, later != card.title {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: "That day")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(palette.secondaryInk)
                    Text(card.markdown(later))
                        .font(AppFont.serif(style: .body))
                        .lineSpacing(3)
                        .foregroundStyle(Color.hxTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .padding(.top, 18)
            }
        } else {
            if let attribution = text.attribution {
                Text(verbatim: attribution)
                    .font(AppFont.subheadline())
                    .foregroundStyle(palette.secondaryInk)
                    .padding(.top, 6)
            }
            if let detail = text.detail {
                Text(card.markdown(detail))
                    .font(AppFont.body())
                    .lineSpacing(3)
                    .foregroundStyle(Color.hxTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
                    .textSelection(.enabled)
            }
        }
    }

    /// The Mandarin card's answer, said on the card: kept with the deck's answers and sent for feedback
    /// (an unchanged answer that already has feedback isn't sent again).
    private func answerMandarin(_ text: String) {
        viewModel.setText(text, for: card)
        let practice = viewModel.mandarinPractice(for: card)
        let asked = viewModel.question(for: card)
        Task { await practice.submit(text, question: asked == card.question ? nil : asked) }
    }

    /// Your words once written; until then, the way in. `pinned` puts the way in at the card's
    /// foot (DESIGN.md § Surfaces, Card foot), so the main action is at the same height on every card.
    /// The words land when the writing sheet closes, not as they are typed behind it
    /// (`DailyDeckViewModel.shownText`): they swap in, a seal lands on them, and the Brain pages
    /// they touch light up under them as the server finds them (DESIGN.md § Light).
    @ViewBuilder
    private func reflection(_ invitation: String = "Write a reflection", pinned: Bool = false) -> some View {
        if let text = viewModel.shownText(for: card), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let found = viewModel.connections[card.id]
            VStack(alignment: .leading, spacing: HXSpace.md) {
                Button { openWriting(.answer) } label: {
                    VStack(alignment: .leading, spacing: HXSpace.md) {
                        Text(verbatim: text)
                            // His own words, in the saved-words face and in ink: a paragraph in the card's hue
                            // is slow to read (DESIGN.md § Type).
                            .font(AppFont.serif(style: .body))
                            .lineSpacing(3)
                            .foregroundStyle(Color.hxTextPrimary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: HXSpace.sm) {
                            Label { Text(verbatim: "Edit") } icon: { Image(systemName: "pencil") }
                            Spacer(minLength: 0)
                            Image(systemName: "checkmark.seal.fill")
                                .hxIgnites(fresh: viewModel.landing.isFresh(for: card.id), delay: HXMotion.lightStagger,
                                           again: viewModel.landing.perCard[card.id] ?? 0)
                                .accessibilityHidden(true)
                        }
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(palette.ink)
                    }
                    .padding(HXSpace.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.colors.wash, in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
                }
                .buttonStyle(.hxPress(.card))
                .accessibilityLabel(Text(verbatim: "Your reflection: \(text). Edit"))
                // Not in the open card: a page pushed from there would open under its cover.
                if let found, openBrainRoute.isAvailable, !isOpenCard {
                    connections(found)
                }
            }
            .animation(HXMotion.disclosure(reduceMotion: reduceMotion), value: found?.pages)
            .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
        } else if pinned {
            Color.clear.frame(height: 0)
                .preference(key: DeckFootInvitationKey.self, value: invitation)
        } else {
            writeButton(invitation)
        }
    }

    /// The Brain pages the answer touches, by name: each a chip in its own paper that opens the
    /// page. They light up in order when the server finds them, and are simply there afterwards.
    private func connections(_ found: DeckConnections) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.sm) {
            Text(verbatim: "Connects to")
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(palette.secondaryInk)
            FlowRow(spacing: HXSpace.xs) {
                ForEach(Array(found.pages.enumerated()), id: \.element.id) { position, page in
                    let title = page.title.isEmpty ? page.id : page.title
                    Button {
                        guard swipeGuard.allowsTap() else { return }
                        openBrainRoute(.page(page.module, page.id))
                    } label: {
                        HXChip(paper: page.module.paper, symbol: page.module.symbolName, label: title,
                               isOnAnotherPaper: palette.wearsAnotherPaper(than: page.module.paper))
                            // The chip stays its size; the finger gets the full 44 pt.
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.hxPress(.capsule))
                    .hxIgnites(fresh: found.isFresh(), delay: Double(position) * HXMotion.lightStagger)
                    .accessibilityLabel(Text(verbatim: "\(title), \(page.module.kindName)"))
                    .accessibilityHint(Text(verbatim: "Opens the page"))
                }
            }
        }
        .transition(.opacity)
    }

    /// Opens the writing sheet, unless the tap is the tail of a swipe that turned the card.
    private func openWriting(_ target: ReflectionTarget = .text) {
        guard swipeGuard.allowsTap() else { return }
        writing = target
    }

    /// The invitation to write, from `reflection()` or pinned to the foot for it.
    private func writeButton(_ invitation: String) -> some View {
        // A second look writes the step that waits; every other card has the one answer.
        let step = card.look.flatMap { _ in DeckLookStep.current(viewModel.answer(for: card)) }
        return Button { openWriting(step?.target ?? .answer) } label: {
            Label { Text(verbatim: invitation) } icon: { Image(systemName: "square.and.pencil") }
        }
        .buttonStyle(.hxPrimary(.large))
    }

    /// The card's foot: its one main action under a hairline, on the card's own paper so the
    /// words scroll away above it.
    @ViewBuilder
    private var foot: some View {
        if let footInvitation {
            footBar { writeButton(footInvitation) }
        } else if let footAction {
            footBar {
                Button { if swipeGuard.allowsTap() { footAction.perform() } } label: {
                    Label { Text(verbatim: footAction.title) } icon: { Image(systemName: footAction.symbol) }
                }
                .buttonStyle(.hxPrimary(.large))
            }
        } else if let lesson = card.lesson, DeckLessonFoot.hasButton(lesson, step: lessonStep, next: nextCard) {
            footBar { DeckLessonFoot(lesson: lesson, step: $lessonStep, next: nextCard) }
        } else if card.isIdea, let nextCard {
            footBar {
                Button(action: nextCard) { Text(verbatim: "Next") }
                    .buttonStyle(.hxPrimary(.large))
                    .accessibilityHint(Text(verbatim: "Shows the next card"))
            }
        }
    }

    /// Whether `foot` shows a button, so the open card's own link takes the quieter style under it.
    private var hasFoot: Bool {
        footInvitation != nil || footAction != nil || (card.isIdea && nextCard != nil)
            || card.lesson.map { DeckLessonFoot.hasButton($0, step: lessonStep, next: nextCard) } == true
    }

    private func footBar(@ViewBuilder _ button: () -> some View) -> some View {
        VStack(spacing: 0) {
            HXRowDivider()
            button()
                .padding(.horizontal, HXSpace.glowInset)
                .padding(.top, HXSpace.md)
                .padding(.bottom, HXSpace.xl)
        }
        .background(palette.paper)
        .transition(HXMotion.bottomOverlayTransition(reduceMotion: reduceMotion))
    }

    /// When a message to future him comes back: one chip each, the chosen one filled (a year until he picks).
    private var returnsPicker: some View {
        let chosen = viewModel.returns(for: card)
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "Comes back to you in")
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(palette.secondaryInk)
            FlowRow(spacing: 6, rowSpacing: chipRowGap) {
                ForEach(card.returns) { option in
                    ChoiceButton(title: option.label, isSelected: chosen == option.id) {
                        viewModel.setReturns(option.id, for: card)
                    }
                    .accessibilityLabel(Text(verbatim: "Comes back in \(option.label)"))
                }
            }
        }
    }

    /// Each trait over a 1–10 row of the sleep card's chips; tapping the chosen score clears it.
    private func selfRatings(_ traits: [String]) -> some View {
        let scores = viewModel.traitScores(for: card)
        return VStack(alignment: .leading, spacing: 18) {
            ForEach(traits, id: \.self) { trait in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: trait)
                        .font(AppFont.subheadline(weight: .semibold))
                    FlowRow(spacing: 4) {
                        ForEach(1...10, id: \.self) { score in
                            ChoiceButton(title: "\(score)", isSelected: scores[trait] == score, compact: true) {
                                viewModel.rateTrait(trait, score, for: card)
                            }
                            .accessibilityLabel(Text(verbatim: "\(trait) \(score) of 10"))
                        }
                    }
                }
            }
        }
    }

    // MARK: Sleep

    /// Rate the night first, then last night's numbers: shown once rated (or when asked for) so
    /// they don't decide the rating. A note is optional.
    @ViewBuilder
    private var sleep: some View {
        let rating = viewModel.answer(for: card)?.rating
        Text(verbatim: card.question ?? "How did you sleep?")
            .font(AppFont.display(style: .title2, weight: .semibold))
            .foregroundStyle(palette.headline(for: card.question ?? ""))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.trailing, 30)
        FlowRow(spacing: 8, rowSpacing: chipRowGap) {
            ForEach(Array(card.scale.enumerated()), id: \.offset) { index, label in
                ChoiceButton(title: label, isSelected: rating == index + 1) {
                    // The first rating opens last night's numbers under the chips.
                    withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { viewModel.rate(index + 1, for: card) }
                }
            }
        }
        .padding(.top, 18)
        if !card.tags.isEmpty {
            let tapped = viewModel.answer(for: card)?.tags ?? []
            Text(verbatim: "Anything that played a part?")
                .font(AppFont.subheadline(weight: .semibold))
                .padding(.top, 20)
            FlowRow(spacing: 8, rowSpacing: chipRowGap) {
                ForEach(card.tags) { tag in
                    ChoiceButton(title: tag.label, isSelected: tapped.contains(tag.id)) {
                        viewModel.toggleTag(tag.id, for: card)
                    }
                }
            }
            .padding(.top, 10)
        }
        if let numbers = card.sleep {
            if rating != nil || showsNumbers {
                SleepNumbers(sleep: numbers, palette: palette) { showsSleepHistory = true }
                    .padding(.top, 26)
                    .transition(HXMotion.disclosureTransition(reduceMotion: reduceMotion))
            } else {
                Button {
                    withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { showsNumbers = true }
                } label: {
                    Label { Text(verbatim: "Show last night") } icon: { Image(systemName: "chart.bar") }
                        .font(AppFont.subheadline(weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .frame(minHeight: HXSpace.rowCompact)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hxPress(.row))
                .padding(.top, HXSpace.md)
            }
        }
        reflection("Add a note").padding(.top, 24)
        DeckFootnote(card: card, palette: palette)
    }

    // MARK: Meals

    /// Last night's dinner: which of the week's dinners it was, how it went, and a cooking note.
    @ViewBuilder
    private var dinner: some View {
        let answer = viewModel.answer(for: card)
        Text(verbatim: card.question ?? "What was last night's dinner?")
            .font(AppFont.display(style: .title2, weight: .semibold))
            .foregroundStyle(palette.headline(for: card.question ?? ""))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.trailing, 30)
        FlowRow(spacing: HXSpace.sm, rowSpacing: chipRowGap) {
            ForEach(card.options) { option in
                ChoiceButton(title: option.label, isSelected: answer?.action == option.id) {
                    // The pick opens "Make it again?" under the chips, or closes it.
                    withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { viewModel.pick(option.id, for: card) }
                }
            }
        }
        .padding(.top, 18)
        if let pick = answer?.action, pick != "out" {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "Make it again?")
                    .font(AppFont.subheadline(weight: .semibold))
                    .padding(.top, 20)
                HStack(spacing: 8) {
                    ChoiceButton(title: "Yes", isSelected: answer?.rating == 2) { viewModel.rate(2, for: card) }
                    ChoiceButton(title: "Not really", isSelected: answer?.rating == 1) { viewModel.rate(1, for: card) }
                }
                .padding(.top, 10)
            }
            .transition(HXMotion.disclosureTransition(reduceMotion: reduceMotion))
        }
        reflection(answer?.action == "other" ? "What did you make?" : "Add a cooking note").padding(.top, 24)
        DeckFootnote(card: card, palette: palette)
    }

    /// The habit card, then the morning's question about today's plan for one habit (the vault's `ask`): what the
    /// hour is for, in his words, which tomorrow's card shows beside the day he marks. The card is neutral and its
    /// dots are its main action, so the plan is a secondary button, and once written his words in the serif with a
    /// Nous-blue Edit, never the card's amber.
    @ViewBuilder
    private var habits: some View {
        DeckHabitsCard(card: card, palette: palette, viewModel: viewModel)
        if let question = card.question {
            Rectangle().fill(Color.hxSeparator).frame(height: 0.5).padding(.top, HXSpace.lg)
            Text(verbatim: question)
                .font(AppFont.display(style: .title3, weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.md)
            Group {
                if let plan = viewModel.answer(for: card)?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !plan.isEmpty {
                    Button { openWriting() } label: {
                        VStack(alignment: .leading, spacing: HXSpace.sm) {
                            Text(verbatim: plan)
                                .font(AppFont.serif(style: .body))
                                .foregroundStyle(Color.hxTextPrimary)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Label { Text(verbatim: "Edit") } icon: { Image(systemName: "pencil") }
                                .font(AppFont.footnote(weight: .semibold))
                                .foregroundStyle(Color.accentColor) // design-drift: allow neutral card whose palette tint is amber; Edit is a control
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.hxPress(.row))
                    .accessibilityLabel(Text(verbatim: "Today's plan: \(plan). Edit"))
                } else {
                    Button { openWriting() } label: {
                        Label { Text(verbatim: "Write today's plan") } icon: { Image(systemName: "square.and.pencil") }
                    }
                    .buttonStyle(.hxSecondary)
                }
            }
            .padding(.top, HXSpace.md)
            habitStartTime
        }
        // His reminders, rebuilt from today's card whenever it shows or the plan's words or time change.
        let answer = viewModel.answer(for: card)
        Color.clear.frame(height: 0)
            .task(id: "\(viewModel.date)|\(answer?.time ?? "")|\(answer?.text ?? "")|\(viewModel.setsHabitReminders)") {
                guard viewModel.setsHabitReminders else { return }
                await HabitReminders.refresh(card: card, answer: answer, deckDate: viewModel.date)
            }
    }

    /// When today's plan starts: the vault's offered times and Other (a time picker), one reminder at the time
    /// picked. A second tap on the chosen time takes it back. Under it, after a miss, that today counts.
    @ViewBuilder
    private var habitStartTime: some View {
        let answer = viewModel.answer(for: card)
        let time = answer?.time
        let offered = card.startTimes
        let isOther = time.map { !offered.contains($0) } ?? false
        let missed = card.askHabit.flatMap { hid in
            (answer?.statuses?[hid] ?? card.habits.first { $0.id == hid }?.days.first { $0.date == card.habitsDay }?.state) == "missed"
                ? DeckHabitMarks.dayName(card.habitsDay) : nil
        }
        if !offered.isEmpty {
            Text(verbatim: "Start at")
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(.hxSecondary)
                .padding(.top, HXSpace.md)
            FlowRow(spacing: HXSpace.sm, rowSpacing: chipRowGap) {
                ForEach(offered, id: \.self) { option in
                    ChoiceButton(title: DeckClock.label(option), isSelected: time == option) {
                        viewModel.setTime(time == option ? nil : option, for: card)
                    }
                }
                ChoiceButton(title: "Other", isSelected: isOther) {
                    viewModel.setTime(isOther ? nil : DeckClock.nextHour(after: Date(), avoiding: offered), for: card)
                }
            }
            .padding(.top, HXSpace.sm)
            if isOther, let time {
                DatePicker("Start time", selection: Binding(
                    get: { DeckClock.date(time, on: Date()) ?? Date() },
                    set: { picked in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: picked)
                        viewModel.setTime(DeckClock.text(minutes: (parts.hour ?? 0) * 60 + (parts.minute ?? 0)), for: card)
                    }), displayedComponents: .hourAndMinute)
                    .font(AppFont.subheadline())
                    .tint(Color.accentColor) // design-drift: allow neutral card whose palette tint is amber; the picker is a control
                    .padding(.top, HXSpace.sm)
            }
        }
        if let note = DeckHabitMarks.planNote(missedDay: missed, time: time, minimum: card.askMinimum) {
            Text(verbatim: note)
                .font(AppFont.footnote())
                .foregroundStyle(.hxSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.sm)
        }
    }

    /// The Daily Ask: today's three roles, live.
    @ViewBuilder
    private var ask: some View {
        DeckAskCard(card: card, deckDate: viewModel.date)
        DeckFootnote(card: card, palette: palette)
    }

    /// The goal card: live check-ins, then a note on how yesterday went.
    @ViewBuilder
    private var goal: some View {
        DeckGoalCard(card: card, palette: palette, deckDate: viewModel.date, isHerPaused: viewModel.isHerPaused)
        reflection("Add a note").padding(.top, 24)
        DeckFootnote(card: card, palette: palette)
    }

    // MARK: Opener and close

    /// The day's title, a line about yesterday (on a weekly review, the week and its highlights),
    /// and the cards ahead, so you know what you're about to get.
    /// "Learned: …" with Undo (a retired question approach only informs, with none), which files the rule's id so tomorrow's deck drops it ("Undone" takes it back).
    /// Under the close's "What Atlas learned" a learned rule drops its "Learned:" (`underHeading`).
    private func learnedRow(_ rule: DeckLearned, underHeading: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // A rule is a sentence to read, not a label: body size, in ink.
            Text(verbatim: underHeading && rule.isLearned ? rule.text : rule.line).font(AppFont.body())
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if rule.offersUndo {
                let undone = viewModel.signals.undo.contains(rule.id)
                Button {
                    viewModel.undoLearned(rule.id)
                } label: {
                    Text(verbatim: undone ? "Undone" : "Undo")
                        .font(AppFont.subheadline(weight: .semibold))
                        .foregroundStyle(palette.isNeutralCard ? Color.accentColor : palette.ink) // design-drift: allow a neutral card's control is Nous blue
                        // The word sits on the rule's first line; the finger gets the full 44 pt.
                        .padding(HXSpace.md)
                        .contentShape(Rectangle())
                        .padding(-HXSpace.md)
                }
                .buttonStyle(.hxPress(.row))
                .accessibilityLabel(Text(verbatim: undone ? "Undone. Tap to keep the rule" : rule.id.hasPrefix("week.") ? "Undo this week's learning" : "Undo this rule"))
            }
        }
    }

    @ViewBuilder
    private var opener: some View {
        let pages = viewModel.visiblePages
        if DeckAct.isByJob(pages) { jobOpener(pages) } else { frontOpener }
    }

    /// A deck by job's opener: the day's tag lines, the date, then each act's cards ("Ideas · 2 cards"). What Atlas
    /// learned shows on the close (2026-11-06: "the initial card is really cluttered at the top").
    @ViewBuilder
    private func jobOpener(_ pages: [DeckPage]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if card.headlineTags.isEmpty {
                ForEach(card.lines, id: \.self) { line in
                    Text(verbatim: line).font(AppFont.footnote())
                }
            } else {
                DeckTagLines(tags: card.shownTags(herPaused: viewModel.isHerPaused))
            }
        }
        .foregroundStyle(palette.ink)
        .padding(.trailing, 24)
        Text(verbatim: card.title ?? "Today")
            .font(AppFont.display(style: .largeTitle, weight: .semibold))
            .foregroundStyle(Color.hxTextPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 14)
            .accessibilityAddTraits(.isHeader)
        if let calendar = card.calendar {
            DeckOpenerCalendar(calendar: calendar, today: viewModel.date, paper: palette.colors).padding(.top, 16)
        }
        ForEach(Array(Self.acts(pages).enumerated()), id: \.offset) { index, group in
            act(group.name, group.pages).padding(.top, index == 0 ? 22 : 16)
        }
        Text(verbatim: "Swipe to begin")
            .font(AppFont.footnote())
            .foregroundStyle(palette.ink)
            .padding(.top, 16)
    }

    @ViewBuilder
    private var frontOpener: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(card.shownLines(herPaused: viewModel.isHerPaused), id: \.self) { line in
                Text(verbatim: line).font(AppFont.footnote())
            }
            // Far enough apart that two rules' Undo targets never overlap.
            VStack(alignment: .leading, spacing: HXSpace.xl) {
                ForEach(card.learned) { rule in
                    learnedRow(rule)
                }
            }
        }
        .foregroundStyle(palette.ink)
        .padding(.trailing, 24)
        Text(verbatim: card.title ?? "Today")
            .font(AppFont.display(style: .largeTitle, weight: .semibold))
            .foregroundStyle(Color.hxTextPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
        if let recap = card.recap {
            recapLine(viewModel.kind == "weekly" ? "This week" : "Yesterday", recap).padding(.top, 14)
        }
        ForEach(Array(card.entries.enumerated()), id: \.offset) { _, entry in
            recapLine(entry.label, entry.text).padding(.top, 10)
        }
        if let one = card.shownYesterdayOne(herPaused: viewModel.isHerPaused) {
            DeckYesterdayLine(card: card, one: one, palette: palette, viewModel: viewModel).padding(.top, 18)
        }
        let acts = Self.acts(viewModel.visiblePages)
        ForEach(Array(acts.filter { $0.divider == nil }.enumerated()), id: \.offset) { _, group in
            act(group.name, group.pages).padding(.top, 26)
        }
        let fronts = acts.filter { $0.divider != nil }
        if !fronts.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(fronts.enumerated()), id: \.offset) { _, group in
                    frontAct(group)
                }
            }
            .padding(.top, 22)
        }
        Text(verbatim: "Swipe to begin")
            .font(AppFont.footnote())
            .foregroundStyle(palette.ink)
            .padding(.top, 16)
    }

    /// A front on the opener's list: its symbol, its name, and how many cards it holds; the week's lead says so.
    private func frontAct(_ group: DeckAct) -> some View {
        let divider = group.divider
        let symbol = divider.map { DeckPalette.of($0).symbol } ?? "tray"
        let leads = divider?.type == .section
        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(AppFont.subheadline())
                .foregroundStyle(palette.ink)
                .frame(width: 28)
            Text(verbatim: group.name)
                .font(AppFont.body())
                .foregroundStyle(Color.hxTextPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(verbatim: leads ? "leads · \(group.pages.count)" : "\(group.pages.count)")
                .font(AppFont.subheadline())
                .foregroundStyle(Color.hxTextSecondary)
                .monospacedDigit()
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { HXRowDivider() }
        .accessibilityElement(children: .combine)
    }

    /// One act of the opener's list: "Today · 3 cards" over a row per card.
    private func act(_ name: String, _ pages: [DeckPage]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(name) · \(pages.count) \(pages.count == 1 ? "card" : "cards")")
                .font(AppFont.display(style: .subheadline, weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            ForEach(pages) { page in
                DeckAheadRow(page)
            }
        }
    }

    /// The cards ahead of the opener, grouped by the divider they follow: those before any divider
    /// are Today, the week's `section` opens its front's group (its kicker, "This week · Body"),
    /// and each `front` divider opens one under its title ("Becoming a dad", "Also"). The opener,
    /// the dividers and the close card are not listed, and a group with no cards is left out.
    /// A deck by job groups by act instead (`DeckAct.byJob`).
    static func acts(_ pages: [DeckPage]) -> [DeckAct] {
        if DeckAct.isByJob(pages) { return DeckAct.byJob(pages) }
        var groups = [DeckAct(name: "Today", divider: nil, pages: [])]
        for page in pages {
            if case .card(let card) = page {
                switch card.type {
                case .headline, .close: continue
                case .section:
                    groups.append(DeckAct(name: card.frontName ?? card.lines.first ?? "This week", divider: card, pages: []))
                    continue
                case .front:
                    groups.append(DeckAct(name: card.title ?? "Also", divider: card, pages: []))
                    continue
                default: break
                }
            }
            groups[groups.count - 1].pages.append(page)
        }
        return groups.filter { !$0.pages.isEmpty }
    }

    /// "Yesterday · …" on the opener: the label bold in the ink, the line in body text.
    private func recapLine(_ label: String?, _ text: String) -> some View {
        (Text(verbatim: label.map { "\($0) · " } ?? "").font(AppFont.display(style: .subheadline, weight: .semibold))
            + Text(verbatim: text).font(AppFont.subheadline()).foregroundStyle(Color.hxTextPrimary))
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The divider between Today and the week's question: its kicker and the question, the last
    /// time's answer, and (on the open card's foot) "Open the page" for the view it comes from.
    @ViewBuilder
    private var section: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(viewModel.sectionLines(for: card).enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line).font(AppFont.footnote())
                }
            }
            .padding(.trailing, 24)
            Text(verbatim: shownQuestion)
                .font(AppFont.display(style: .title, weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .id(shownQuestion)
                .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: card.sectionSpokenLabel(question: shownQuestion)))
        .accessibilityAddTraits(.isHeader)
        if let intention = card.intention { intentionLine(intention).padding(.top, 10) }
        DeckFrontWeek(card: card, palette: palette, deckDate: viewModel.date)
        if !card.altQuestions.isEmpty { newQuestion }
        if let recap = card.recap {
            recapLine("Last time", recap).padding(.top, 14)
        }
    }

    private var shownQuestion: String { viewModel.question(for: card) ?? card.title ?? "This week" }

    /// The week's intention as its short line, with his full words one tap away ("More").
    private func intentionLine(_ intention: DeckIntentionLine) -> some View {
        let short = intention.short ?? intention.text
        let more = short != intention.text || !(intention.ifThen ?? "").isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            (Text(verbatim: "Intention · ").font(AppFont.subheadline(weight: .semibold)).foregroundStyle(Color.hxTextPrimary)
                + Text(verbatim: short).font(AppFont.subheadline()).foregroundStyle(Color.hxTextSecondary))
                .fixedSize(horizontal: false, vertical: true)
            if showsFullIntention {
                Text(verbatim: intention.line.replacingOccurrences(of: "Your intention: ", with: ""))
                    .font(AppFont.serif(style: .subheadline))
                    .foregroundStyle(Color.hxTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if more {
                Button {
                    withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { showsFullIntention.toggle() }
                } label: {
                    Text(verbatim: showsFullIntention ? "Less" : "More")
                        .font(AppFont.subheadline(weight: .semibold))
                        .foregroundStyle(Color.accentColor) // design-drift: allow the opener is a neutral card, and its tint is the ink
                        .frame(minHeight: HXSpace.rowCompact)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hxPress(.row))
                .accessibilityHint(Text(verbatim: showsFullIntention ? "Shows the short line" : "Shows your intention in full"))
            }
        }
    }

    /// A season front's divider: where the front stands today over its name, its week as dots, and its one thing today.
    @ViewBuilder
    private var frontDivider: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line).font(AppFont.footnote())
                }
            }
            .padding(.trailing, 24)
            Text(verbatim: card.title ?? palette.name)
                .font(AppFont.display(style: .title, weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: ([card.title ?? palette.name] + card.lines).joined(separator: ", ")))
        .accessibilityAddTraits(.isHeader)
        DeckFrontWeek(card: card, palette: palette, deckDate: viewModel.date)
    }

    /// "New question" steps to the week's next drafted question (its sources replace the last's
    /// in act 2); once asked, an optional one-line note on why goes with it.
    @ViewBuilder
    private var newQuestion: some View {
        Button {
            hasAskedNewQuestion = true
            withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { viewModel.regenerateQuestion(for: card) }
            AccessibilityNotification.Announcement("New question: \(shownQuestion)").post()
        } label: {
            Label { Text(verbatim: "New question") } icon: { Image(systemName: "arrow.triangle.2.circlepath") }
        }
        .buttonStyle(.hxSecondary(.large))
        .padding(.top, 18)
        .accessibilityLabel(Text(verbatim: "New question"))
        .accessibilityHint(Text(verbatim: "Shows another question for this week"))
        let note = viewModel.answer(for: card)?.text ?? ""
        if hasAskedNewQuestion || viewModel.answer(for: card)?.question != nil || !note.isEmpty {
            // Reads the model, not `note`: dictation holds the binding across renders.
            let noteBinding = Binding(get: { viewModel.answer(for: card)?.text ?? "" },
                                      set: { viewModel.setNote($0, for: card) })
            TextField(text: noteBinding, prompt: Text(verbatim: "Why? (optional)").foregroundStyle(palette.colors.secondaryInk)) {
                Text(verbatim: "Why? (optional)")
            }
            .font(AppFont.body())
            .submitLabel(.done)
            .padding(.leading, 16)
            .withDictation(noteBinding)
            .frame(minHeight: 46)
            .background(palette.colors.wash, in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
            .padding(.top, 10)
        }
    }

    /// Where the close card is with filing, without the answers behind it: the swap between these plays once
    /// per change, and typing on another card never animates the close.
    private enum ClosePhase { case open, filing, failed, filed }

    private var closePhase: ClosePhase {
        switch viewModel.filing {
        case .filing: .filing
        case .failed: .failed
        case .idle: viewModel.isFiled && !viewModel.hasChanges ? .filed : .open
        }
    }

    private var close: some View {
        Group {
            if showsKindLabel { jobClose } else { plainClose }
        }
        // Filing's end is one swap: the button and its progress leave as the filed mark arrives, and what
        // sits under them moves up with it. An edit after filing swaps them back the same way.
        .animation(HXMotion.swap(reduceMotion: reduceMotion), value: closePhase)
    }

    /// A deck by job's close. With the week's rows it is the habit tracker: "This week" over the grid (the day
    /// letters, a row per habit, counts as pips), then what Atlas learned from his notes, each with Undo, then
    /// filing. This brings the week back to the close (it left on 2026-11-06). A close without rows keeps the
    /// learned lines alone.
    @ViewBuilder
    private var jobClose: some View {
        let learned = viewModel.cards.first { $0.type == .headline }?.learned ?? []
        if card.weekRows.isEmpty {
            let day = DailyDeckPaths.date(day: viewModel.date)?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            DeckKindLabel(symbol: palette.symbol, text: day.map { "Close · \($0)" } ?? "Close", ink: palette.secondaryInk)
            Text(verbatim: "What Atlas learned")
                .font(AppFont.display(style: .title2, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(verbatim: "This week")
                .font(AppFont.display(style: .title2, weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
                .accessibilityAddTraits(.isHeader)
            DeckWeekGrid(rows: card.shownWeekRows(herPaused: viewModel.isHerPaused), deckDate: viewModel.date)
                .padding(.top, 12)
                .hxSensoryFeedback(.success, trigger: goalCheckIns?.landedCheckIns ?? 0)
            Text(verbatim: "What Atlas learned")
                .font(AppFont.display(style: .subheadline, weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
                .padding(.top, 20)
                .accessibilityAddTraits(.isHeader)
        }
        VStack(alignment: .leading, spacing: HXSpace.md) {
            if learned.isEmpty {
                Text(verbatim: "Nothing new since yesterday.").font(AppFont.body())
            }
            ForEach(Array(learned.enumerated()), id: \.element.id) { index, rule in
                if index > 0 { HXRowDivider() }
                learnedRow(rule, underHeading: true)
            }
        }
        .foregroundStyle(Color.hxTextPrimary)
        .padding(.top, card.weekRows.isEmpty ? 12 : 8)
        if learned.contains(where: \.offersUndo) {
            Text(verbatim: "Undo drops the rule from tomorrow's deck.")
                .font(AppFont.footnote())
                .foregroundStyle(palette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
        if let variantCard = viewModel.variantCard {
            DeckVariantPick(card: variantCard, viewModel: viewModel, palette: palette)
                .padding(.top, 24)
        }
        closeStatus(seal: false)
        fileButton()
    }

    @ViewBuilder
    private var plainClose: some View {
        let count = viewModel.answeredCount
        let filed = viewModel.isFiled && !viewModel.hasChanges
        let seal = viewModel.isSealedWeekly
        if let month = card.month {
            // The month's close: the year with this month lit, then filing, without the daily close's lines.
            MonthCloseHero(month: month, title: viewModel.cards.first?.title, palette: palette,
                           answered: count, filed: filed, isOnTop: viewModel.currentCardID == card.id,
                           stars: viewModel.cards.first.flatMap { viewModel.answer(for: $0)?.lists?["stars"]?.count } ?? 0,
                           hasPlayed: viewModel.hasPlayedEntrance(MonthCloseHero.entrance),
                           onPlayed: { [viewModel] in viewModel.playedEntrance(MonthCloseHero.entrance) })
            if case .failed(let message) = viewModel.filing {
                Text(verbatim: message).font(AppFont.footnote()).foregroundStyle(Color.hxDanger).padding(.top, 12)
            }
            fileButton()
        } else {
            Text(verbatim: DeckCopy.closeHeading(seal: seal, filed: filed, count: count))
                .font(AppFont.display(style: .largeTitle, weight: .semibold))
            if seal {
                Text(verbatim: DeckCopy.answered(count))
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .padding(.top, 4)
            }
            closeStatus(seal: seal)
            if !card.shownOptions(herPaused: viewModel.isHerPaused).isEmpty, !seal {
                DeckTodaysOne(card: card, palette: palette, viewModel: viewModel).padding(.top, 24)
            }
            if let variantCard = viewModel.variantCard, !seal {
                DeckVariantPick(card: variantCard, viewModel: viewModel, palette: palette)
                    .padding(.top, 24)
            }
            fileButton()
        }
    }

    /// What filing does (or did), and anything that failed.
    @ViewBuilder
    private func closeStatus(seal: Bool) -> some View {
        let count = viewModel.answeredCount
        let filed = viewModel.isFiled && !viewModel.hasChanges
        if filed {
            // Filed, nothing changed since: a mark, and no button left to press.
            Label {
                Text(verbatim: DeckCopy.filedLine(seal: seal))
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.hxSuccess)
            }
            .font(AppFont.body(weight: .semibold))
            .foregroundStyle(Color.hxTextPrimary)
            .padding(.top, HXSpace.lg)
            .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
        } else {
            Text(verbatim: viewModel.isFiled
                 ? (seal ? "Sealing again replaces this week's page with these answers."
                         : "Filing again updates the journal: changed answers replace what was filed, new ones are added, nothing is deleted.")
                 : seal
                 ? "Sealing writes this week's page from your answers."
                 : count == 0
                 ? "Nothing written yet. Swipe back to any card, or file the follow-ups you chose."
                 : "Atlas writes them into today's journal and runs the follow-ups you chose.")
                .font(AppFont.body())
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
        }
        if filed, let failures = viewModel.filedNote?.failures, !failures.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(failures.enumerated()), id: \.offset) { _, failure in
                    Label { Text(verbatim: failure) } icon: { Image(systemName: "exclamationmark.triangle") }
                }
            }
            .font(AppFont.footnote())
            .foregroundStyle(Color.hxWarning)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 12)
        }
        if case .failed(let message) = viewModel.filing {
            Text(verbatim: message).font(AppFont.footnote()).foregroundStyle(Color.hxDanger).padding(.top, 12)
        }
    }

    /// File It (Seal the week on a weekly review), then Rate earlier cards on today's morning deck.
    @ViewBuilder
    private func fileButton() -> some View {
        // The card's one filled button wears its glow (Seal the week on the dusk review included) through the
        // card's `\.hxPaper`; only on a neutral card (the habit tracker, the opener's paper) is it Nous blue.
        // Disabled until the server's deck is read (a device copy shows first) and while nothing changed.
        let sealsWeek = viewModel.isSealedWeekly
        // Filed with nothing changed leaves no button: the filed mark above says it is done.
        if !viewModel.isFiled || viewModel.hasChanges || viewModel.filing == .filing {
            Button(action: file) {
                HStack {
                    if viewModel.filing == .filing {
                        ProgressView()
                            .tint(HXButtonStyle.primaryColors(on: palette.isNeutralCard ? nil : palette.colors).text)
                    }
                    Text(verbatim: sealsWeek ? (viewModel.isFiled ? "Seal your edits" : "Seal the week")
                         : viewModel.isFiled ? "File Changes" : "File It")
                }
            }
            .buttonStyle(.hxPrimary(.large))
            .disabled(!viewModel.canFile || !viewModel.hasChanges)
            .padding(.top, 28)
            .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
        }
        // Filing landed: the morning's last act, played as the server takes it.
        Color.clear.frame(height: 0)
            .hxSensoryFeedback(.success, trigger: viewModel.landedFilings)
        if let labelQueue {
            RateRecentCardsLink(queue: labelQueue, palette: palette)
                .padding(.top, 8)
        }
    }
}

/// A recap's entries: each label set small and bold above its text, shown once for a run of
/// entries that share it (the items under "Career Priorities"), with hairlines between groups.
/// A Piece card's argument: its steps as "The parts" (the map behind "Open the map" has every step and
/// where it sits), then "In its own words", a few of its quotes in the saved-words serif.
private struct PieceArgument: View {
    let piece: DeckPiece
    let palette: DeckPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !piece.steps.isEmpty {  // the variant's gist face shows the quotes alone
                DeckPartsList(parts: piece.steps.map { ($0.name, $0.claim, nil) }, palette: palette)
            }
            if !piece.quotes.isEmpty {
                Text(verbatim: "In its own words")
                    .font(AppFont.footnote(weight: .semibold))
                    .foregroundStyle(palette.secondaryInk)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, piece.steps.isEmpty ? 0 : 22)
                    .padding(.bottom, 8)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(piece.quotes, id: \.self) { quote in
                        DeckQuoteRow(text: quote.text, at: quote.at, palette: palette)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RecapList: View {
    let entries: [DeckEntry]
    let palette: DeckPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                let newGroup = index == 0 || entry.label != entries[index - 1].label
                if newGroup && index > 0 {
                    HXRowDivider().padding(.vertical, 14)
                }
                if newGroup, let label = entry.label {
                    Text(verbatim: label)
                        .font(AppFont.subheadline(weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 4)
                }
                Text(Self.titled(entry.text))
                    .font(AppFont.serif(style: .body))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, newGroup ? 0 : 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Volume Increase: target 8+ applications" with its short title in bold, so a plan scans.
    static func titled(_ text: String) -> AttributedString {
        var out = inlineMarkdown(text)
        guard let colon = text.range(of: ": "),
              text.distance(from: text.startIndex, to: colon.lowerBound) <= 48,
              !text[..<colon.lowerBound].contains(where: { ".!?,".contains($0) }),
              let range = out.range(of: String(text[..<colon.lowerBound]))
        else { return out }
        out[range].inlinePresentationIntent = .stronglyEmphasized
        return out
    }
}

/// The week on one 0–10 scale: energy (Garmin Body Battery) as a solid line, mood (read from your
/// writing) dashed; a missing reading leaves a gap. Under the chart, sleep as a dot a day
/// (`SleepDot`: numbers are dots, never bars), then each day's mood with the words it was read from.
private struct MoodChart: View {
    let points: [DeckPoint]
    let palette: DeckPalette

    private var hasSleep: Bool { points.contains { $0.sleep != nil } }
    private var hasEnergy: Bool { points.contains { $0.energy != nil } }
    private var hasMood: Bool { points.contains { $0.mood != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if hasEnergy || hasMood { chart }
            if hasSleep { sleepDots }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(points.filter { $0.mood != nil && !($0.quote ?? "").isEmpty }, id: \.label) { point in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: point.label)
                            .font(AppFont.footnote(weight: .semibold))
                            .foregroundStyle(palette.secondaryInk)
                            .frame(width: 34, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: [point.mood.map { "Mood \($0)" }, point.note].compactMap { $0 }
                                .filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(AppFont.subheadline(weight: .medium))
                            Text(verbatim: "“\(point.quote ?? "")”")
                                .font(AppFont.serif(style: .subheadline))
                                .foregroundStyle(palette.secondaryInk)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Energy and mood on one 0–10 chart, with their key.
    @ViewBuilder
    private var chart: some View {
        Chart {
            ForEach(points.filter { $0.energy != nil }, id: \.label) { point in
                LineMark(x: .value("Day", point.label), y: .value("Value", point.energy ?? 0), series: .value("Kind", "Energy"))
                    .foregroundStyle(palette.ink)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                PointMark(x: .value("Day", point.label), y: .value("Value", point.energy ?? 0))
                    .foregroundStyle(palette.ink)
                    .accessibilityLabel(Text(verbatim: "\(point.label), energy"))
                    .accessibilityValue(Text(verbatim: "\(point.energy ?? 0) of 10"))
            }
            ForEach(points.filter { $0.mood != nil }, id: \.label) { point in
                LineMark(x: .value("Day", point.label), y: .value("Value", point.mood ?? 0), series: .value("Kind", "Mood"))
                    .foregroundStyle(palette.ink.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 4]))
                PointMark(x: .value("Day", point.label), y: .value("Value", point.mood ?? 0))
                    .foregroundStyle(palette.ink.opacity(0.55))
                    .symbolSize(30)
                    .accessibilityLabel(Text(verbatim: "\(point.label), mood"))
                    .accessibilityValue(Text(verbatim: "\(point.mood ?? 0) of 10"))
            }
        }
        .chartXScale(domain: points.map(\.label))
        .chartYScale(domain: 0...10)
        .chartYAxis {
            AxisMarks(values: [0, 5, 10]) { _ in
                AxisGridLine().foregroundStyle(palette.ink.opacity(0.12))
                AxisValueLabel().foregroundStyle(palette.secondaryInk)
            }
        }
        .chartXAxis {
            AxisMarks { _ in AxisValueLabel().foregroundStyle(palette.secondaryInk) }
        }
        .frame(height: 180)
        HStack(spacing: 14) {
            if hasEnergy { legend("Energy", line: []) }
            if hasMood { legend("Mood", line: [4, 4]) }
        }
        .font(AppFont.footnote(weight: .medium))
        .foregroundStyle(palette.secondaryInk)
        .accessibilityHidden(true)
    }

    /// Sleep hours, one dot a day in the same order as the chart, with the hours and the day under it.
    private var sleepDots: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "Sleep")
                    .font(AppFont.footnote(weight: .semibold))
                    .foregroundStyle(palette.secondaryInk)
                Spacer(minLength: 8)
                Text(verbatim: SleepDot.key)
                    .font(AppFont.caption2())
                    .foregroundStyle(palette.secondaryInk)
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(points, id: \.label) { point in
                    VStack(spacing: 4) {
                        DeckDot(state: SleepDot.state(hours: point.sleep, need: nil), ink: palette.ink, column: DeckDots.dot)
                        Text(verbatim: point.sleep.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–")
                            .font(AppFont.caption2())
                            .foregroundStyle(Color.hxTextPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(verbatim: point.label)
                            .font(AppFont.caption2())
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Sleep"))
        .accessibilityValue(Text(verbatim: points.map { point in
            "\(point.label): " + (point.sleep.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) hours" } ?? "no data")
        }.joined(separator: ", ")))
    }

    private func legend(_ name: String, line dash: [CGFloat]) -> some View {
        HStack(spacing: 6) {
            Path { $0.move(to: CGPoint(x: 0, y: 4)); $0.addLine(to: CGPoint(x: 18, y: 4)) }
                .stroke(palette.ink.opacity(dash.isEmpty ? 1 : 0.55), style: StrokeStyle(lineWidth: 2, dash: dash))
                .frame(width: 18, height: 8)
            Text(verbatim: name)
        }
    }
}

/// A goals card's week: each commitment under its goal, with a pip per unit of its target, filled for
/// each one hit, in the close tracker's columns (`DeckWeekGridLayout`). Numbers are pips, never a bar or a count.
private struct GoalMeters: View {
    let meters: [DeckMeter]
    let palette: DeckPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(meters.enumerated()), id: \.offset) { index, meter in
                if let group = meter.group, index == 0 || meters[index - 1].group != group {
                    Text(verbatim: group)
                        .font(AppFont.subheadline(weight: .semibold))
                        .foregroundStyle(palette.secondaryInk)
                        .padding(.top, index == 0 ? 0 : 6)
                }
                HStack(alignment: .center, spacing: 8) {
                    Text(verbatim: meter.label)
                        .font(AppFont.body())
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    pips(meter)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(meter.label), \(meter.done) of \(meter.target)"))
            }
        }
    }

    private func pips(_ meter: DeckMeter) -> some View {
        let count = max(meter.target, meter.done)
        let column = DeckWeekGridLayout.pipColumn(pips: count, addsOne: false)
        return HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                DeckDot(state: index < meter.done ? "done" : "missed", ink: palette.ink, column: column,
                        size: min(DeckDots.dot, column - 4))
            }
        }
    }
}

/// What the writing sheet writes into: the answer's `text` (a reflection, what he noticed), or a Tell a story
/// card's written telling (`DailyDeckViewModel.setWrittenTelling`).
enum ReflectionTarget: Identifiable {
    var id: Self { self }

    /// The answer's text, shown live on the card as it is typed.
    case text
    /// The answer's text on a card that shows it through `reflection()`: the words wait for the
    /// sheet to close and land there.
    case answer
    case telling
    /// A second look's first and last steps (`DeckLookStep`), in the answer's notes.
    case situation
    case retelling
}

/// The invitation a card pins to its foot; nil when it has none or he has already written.
struct DeckFootInvitationKey: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) {
        value = nextValue() ?? value
    }
}

/// A main action a card's own view pins to the foot: the button's words and symbol, and what it does.
/// Equal while the words and `id` are, so pass as `id` whatever `perform` depends on.
struct DeckFootAction: Equatable {
    let title: String
    let symbol: String
    var id = ""
    let perform: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.symbol == rhs.symbol && lhs.id == rhs.id
    }
}

struct DeckFootActionKey: PreferenceKey {
    static let defaultValue: DeckFootAction? = nil
    static func reduce(value: inout DeckFootAction?, nextValue: () -> DeckFootAction?) {
        value = nextValue() ?? value
    }
}

/// Writing a reflection: the card's question on its own paper in the deck's writing sheet.
private struct ReflectionSheet: View {
    let card: DeckCard
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel
    var target: ReflectionTarget = .text

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// This sheet holds the card as it was (`beginWriting`), and owes it the landing when it closes.
    @State private var holdsCard = false

    var body: some View {
        sheet
            // The sheet's own lifetime brackets the hold, so the card is released however it closes.
            .onAppear {
                guard target == .answer || card.look != nil, !holdsCard else { return }
                holdsCard = true
                viewModel.beginWriting(card)
            }
            .onDisappear {
                guard holdsCard else { return }
                holdsCard = false
                withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { _ = viewModel.endWriting(card) }
            }
    }

    @ViewBuilder
    private var sheet: some View {
        let answer = viewModel.answer(for: card)
        let question = viewModel.question(for: card) ?? DeckCardText(card).lead ?? "Your thoughts"
        let title = target == .situation ? card.look?.ask ?? question : target == .retelling ? card.look?.retell ?? question : question
        // A second look keeps the situation, as he first told it, in view while he answers and retells it.
        let situation = target == .situation ? nil : DeckLookStep.situation.words(in: answer)
        let line = card.look == nil ? card.writingCue(under: title) : situation.map { (text: $0, isSavedWords: true) }
        DeckWritingSheet(
            title: title,
            placeholder: target == .situation || target == .retelling ? "A line or two is enough" : "Write as much or as little as you like",
            palette: palette,
            cue: DeckWritingCue(photo: card.photo.flatMap { viewModel.hiddenPhotos.contains($0.id) ? nil : $0 },
                                line: line?.text, isSavedWords: line?.isSavedWords ?? false,
                                server: viewModel.server, load: { await viewModel.deckPhotoData(id: $0) }),
            initial: words(in: answer) ?? ""
        ) { new in
            switch target {
            case .text, .answer: viewModel.setText(new, for: card)
            case .telling: viewModel.setWrittenTelling(new, for: card)
            case .situation: viewModel.setNote(DeckLookStep.situationKey, new, for: card)
            case .retelling: viewModel.setNote(DeckLookStep.retellingKey, new, for: card)
            }
        }
    }

    private func words(in answer: DeckAnswer?) -> String? {
        switch target {
        case .text, .answer: answer?.text
        case .telling: answer?.notes?["transcript"]
        case .situation: answer?.notes?[DeckLookStep.situationKey]
        case .retelling: answer?.notes?[DeckLookStep.retellingKey]
        }
    }
}

/// Every follow-up on one page: each row shows what's open and its choices; choosing
/// Answer, Edit, or Draft opens a box for the words.
private struct FollowUpsPage: View {
    let cards: [DeckCard]
    let viewModel: DailyDeckViewModel
    let feedback: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // One alone leads with the person; several share a heading.
                if cards.count > 1 {
                    Text(verbatim: "\(cards.count) follow-ups")
                        .font(AppFont.display(style: .title2, weight: .semibold))
                        .padding(.trailing, 30)
                        .padding(.bottom, HXSpace.lg)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(Array(cards.enumerated()), id: \.element.id) { offset, card in
                    if offset > 0 { HXRowDivider().padding(.vertical, HXSpace.lg) }
                    FollowUpRow(card: card, viewModel: viewModel, isPage: cards.count == 1)
                }
            }
            .padding(.horizontal, HXSpace.glowInset)
            .padding(.top, 28)
            .padding(.bottom, HXSpace.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .moreBelowHint(fill: DeckPalette.followUps.paper, mark: DeckPalette.followUps.ink)
        .swipeUpForFeedback(mark: DeckPalette.followUps.ink, action: feedback)
        .overlay(alignment: .topTrailing) {
            Image(systemName: DeckPalette.followUps.symbol)
                .font(AppFont.body(weight: .medium))
                .foregroundStyle(DeckPalette.followUps.ink.opacity(0.35)) // design-drift: allow the corner mark is decorative
                .padding(18)
                .accessibilityHidden(true)
        }
        .foregroundStyle(DeckPalette.followUps.ink)
        .environment(\.hxPaper, DeckPalette.followUps.colors)
    }
}

private struct FollowUpRow: View {
    let card: DeckCard
    let viewModel: DailyDeckViewModel
    var palette: DeckPalette = .followUps
    /// The card has a page to itself (the week's question): its title leads in the display voice.
    var isPage = false
    /// The Messages sheet that is up: its Text action and the words it opened with.
    @State private var composing: Compose?
    /// The suggested text as edited here; nil until it is changed. Text sends these words.
    @State private var editedText: String?
    @FocusState private var isEditingText: Bool
    @Environment(\.deckSwipeGuard) private var swipeGuard
    @Environment(\.openURL) private var openURL
    @Environment(\.openBrainRoute) private var openBrainRoute

    private struct Compose: Identifiable {
        let id = UUID()
        let action: DeckAction
        let message: DeckMessage
    }

    var body: some View {
        let chosen = viewModel.answer(for: card)?.action
        VStack(alignment: .leading, spacing: 8) {
            // The Sunday view-take card: its kicker, the week's answers, and what you said last time.
            ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(AppFont.footnote()).foregroundStyle(isPage ? palette.ink : palette.secondaryInk)
            }
            Text(verbatim: card.title ?? (isPage ? palette.name : "Follow-up"))
                .font(isPage ? AppFont.display(style: .title2, weight: .semibold) : AppFont.headline())
                .foregroundStyle(isPage ? palette.headline(for: card.title ?? "") : Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, isPage ? 24 : 0)
                .padding(.bottom, isPage ? 6 : 0)
                .accessibilityAddTraits(isPage ? .isHeader : [])
            if let body = card.decisionBody {
                Text(verbatim: body).font(AppFont.subheadline()).foregroundStyle(palette.secondaryInk)
            }
            if card.isViewTake, !card.entries.isEmpty {
                // His answers fold under their days, as the brief's parts do (e729daa81d88).
                DeckPartsList(parts: card.entries.map { entry in
                                  // His words in the saved-words serif under their day.
                                  (label: (entry.label ?? "").isEmpty ? "Your answer" : entry.label,
                                   text: "", quote: entry.text)
                              },
                              palette: palette, folded: true, title: "Your answers")
                    .padding(.vertical, 6)
            } else if !card.entries.isEmpty {
                RecapList(entries: card.entries, palette: palette).padding(.vertical, 6)
            }
            if let context = card.context {
                Text(verbatim: context).font(AppFont.subheadline()).foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let preview = draftPreview {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(verbatim: preview.heading)
                        if preview.editable {
                            Spacer(minLength: 8)
                            Image(systemName: "pencil").accessibilityHidden(true)
                        }
                    }
                    .font(AppFont.caption(weight: .semibold))
                    .foregroundStyle(palette.secondaryInk)
                    if preview.editable {
                        // The words Text sends: tap to change them before Messages opens.
                        let message = Binding(get: { editedText ?? preview.text }, set: { editedText = $0 })
                        TextField(text: message, axis: .vertical) {
                            Text(verbatim: "Your message")
                        }
                        .font(AppFont.body())
                        .focused($isEditingText)
                        .accessibilityLabel(Text(verbatim: "Message to send"))
                        .withDictation(message)
                    } else {
                        Text(verbatim: preview.text).font(AppFont.body())
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.hxSurface, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
                .onTapGesture { if preview.editable, swipeGuard.allowsTap() { isEditingText = true } }
            }
            // Side by side when they fit; stacked at large text sizes.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons(chosen) }
                VStack(alignment: .leading, spacing: 8) { buttons(chosen) }
            }
            if let chosen, card.actions.first(where: { $0.id == chosen })?.takesText == true {
                AnswerBox(card: card, viewModel: viewModel, prompt: card.answerPrompt(chosen: chosen), minHeight: 88)
            } else if chosen == "draft" {
                AnswerBox(card: card, viewModel: viewModel, prompt: "Anything to mention? (optional)", minHeight: 88)
            }
        }
        .sheet(item: $composing) { compose in
            MessageComposer(message: compose.message) { sent, body in
                composing = nil
                if sent { viewModel.markTexted(compose.action, body: body ?? compose.message.body, for: card) }
            }
            .ignoresSafeArea()
        }
    }

    /// "Open their page" leads a person's follow-up, so their Catch up is a tap away before texting.
    @ViewBuilder
    private func buttons(_ chosen: String?) -> some View {
        if let route = card.sourceRoute, openBrainRoute.isAvailable {
            ChoiceButton(title: DeckCard.openTitle(for: route), isSelected: false) {
                viewModel.opened("source", on: card.id)
                openBrainRoute(route)
            }
        }
        ForEach(card.actions) { action in
            let texted = action.message != nil && chosen == action.id
            ChoiceButton(title: texted ? "Texted" : action.label, isSelected: chosen == action.id) {
                if let message = action.message {
                    text(message, with: action)
                } else {
                    viewModel.choose(action, for: card)
                }
            }
        }
    }

    /// The words to be sent, shown before sending: an agent's draft, else the Text action's
    /// suggestion. Editable when a Text action will send them from this phone.
    private var draftPreview: (heading: String, text: String, editable: Bool)? {
        let sendsHere = card.actions.contains { $0.message != nil }
        if let draft = card.draft, let text = draft.text {
            return ("Draft to \(draft.to ?? "them")\(draft.channel.map { " · \($0)" } ?? "")", text, sendsHere)
        }
        if let body = card.actions.lazy.compactMap({ $0.message?.body }).first(where: { !$0.isEmpty }) {
            return ("Suggested text", body, true)
        }
        return nil
    }

    /// Opens the Messages sheet with the edited words, if any. Where the device can't send texts
    /// (the simulator), it hands off to Messages instead, which can't report back, so the card
    /// stays unanswered.
    private func text(_ message: DeckMessage, with action: DeckAction) {
        isEditingText = false
        let message = DeckMessage(to: message.to, body: editedText ?? message.body)
        if MessageComposer.canSend {
            composing = Compose(action: action, message: message)
        } else if let url = message.smsURL {
            openURL(url)
        }
    }
}

/// The system Messages compose sheet, prefilled (a Daily Brief follow-up, a person page's Text).
/// Reports whether the text was actually sent (`false` for a cancel or a failure) and the words
/// it went out with, which may differ from the prefilled ones.
struct MessageComposer: UIViewControllerRepresentable {
    let message: DeckMessage
    let onFinish: (_ sent: Bool, _ body: String?) -> Void

    static var canSend: Bool { MFMessageComposeViewController.canSendText() }

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = [message.to]
        controller.body = message.body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: (Bool, String?) -> Void

        init(onFinish: @escaping (Bool, String?) -> Void) { self.onFinish = onFinish }

        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) {
            onFinish(result == .sent, controller.body)
        }
    }
}

/// A writing area that takes the space it is offered (at least `minHeight`); tapping
/// anywhere in it puts the cursor in the text.
private struct AnswerBox: View {
    let card: DeckCard
    let viewModel: DailyDeckViewModel
    let prompt: String
    var minHeight: CGFloat = 180
    @FocusState private var isFocused: Bool
    @Environment(\.deckSwipeGuard) private var swipeGuard

    var body: some View {
        TextField(text: textBinding, axis: .vertical) {
            Text(verbatim: prompt)
        }
        .focused($isFocused)
        .font(AppFont.body())
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
        .withDictation(textBinding)
        .background(Color.hxSurface, in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
        .onTapGesture { if swipeGuard.allowsTap() { isFocused = true } }
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { viewModel.answer(for: card)?.text ?? "" },
            set: { viewModel.setText($0, for: card) }
        )
    }
}

/// A pill choice: the decision card's buttons, also the Daily Ask's. On a glow card (the paper in
/// `\.hxPaper`) it wears the card's hue like `WeekChoiceChip`: the wash and edge until chosen, then
/// filled with the glow. On a neutral card or the app's own surfaces it stays Nous blue.
struct ChoiceButton: View {
    let title: String
    let isSelected: Bool
    /// A small SF Symbol before the title, as a hint about the choice (the Spending queue's
    /// suggested group wears a sparkle); VoiceOver skips it, so say the hint as a value.
    var symbol: String?
    /// A narrow chip for a row of numbers, so ten fit on one line.
    var compact = false
    let action: () -> Void

    @Environment(\.hxPaper) private var paper
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Taps on this chip, so a pick can be told from a flip that came from somewhere else (`ChoicePick`).
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(AppFont.caption(weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(verbatim: title)
                    .lineLimit(1)
            }
            .font(AppFont.subheadline(weight: .medium))
            .monospacedDigit()
            .padding(.horizontal, compact ? 4 : 12)
            .frame(minWidth: compact ? 30 : nil, minHeight: 36)
            .foregroundStyle(foreground)
            .background(fill, in: Capsule())
            // A hairline so the chip reads on its card: the paper's edge, or `hxSeparator` on a neutral
            // card, whose fill is the same surface.
            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : (paper?.edge ?? Color.hxSeparator),
                                            lineWidth: paper == nil ? 1 : 0.5))
            // The capsule is 36 pt; the touch is 44 (DESIGN.md § Space).
            .frame(minHeight: HXSpace.rowCompact)
            .contentShape(Rectangle())
            // The pick itself: the fill and the words change on `quickState` wherever the chip is used, so a
            // call site wraps its action in an animation only for what else the pick moves.
            .animation(HXMotion.quickState(reduceMotion: reduceMotion), value: isSelected)
        }
        .buttonStyle(.hxPress(.capsule))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .hxSensoryFeedback(.selection, trigger: ChoicePick(taps: taps, isSelected: isSelected)) { old, new in
            ChoicePick.isPick(from: old, to: new)
        }
    }

    private var foreground: Color {
        guard let paper else { return isSelected ? .hxOnAccent : .hxTextPrimary }
        return isSelected ? paper.onGlow : paper.glow
    }

    private var fill: Color {
        guard let paper else { return isSelected ? .accentColor : .hxSurface }
        return isSelected ? paper.glow : paper.wash
    }
}

/// What a `ChoiceButton` is between two updates: how often it has been tapped, and whether it is picked.
/// A pick, which the selection haptic answers, is the chip's own tap flipping it there and then: both change
/// in the one update. A tap that changes nothing arms nothing, and a flip that arrives on its own (a save
/// answering, words typed into a field, a deck read, the neighbor a pick clears) is silent.
struct ChoicePick: Equatable {
    var taps: Int
    var isSelected: Bool

    static func isPick(from old: Self, to new: Self) -> Bool {
        old.taps != new.taps && old.isSelected != new.isSelected
    }
}

/// One card ahead on the opener: its kind's icon on a glow tile, its title, and its kind.
struct DeckAheadRow: View {
    let symbol: String
    /// The symbol's color, on a tile in `wash`.
    let ink: Color
    let wash: Color
    let title: String
    /// The thing's kind in one word, at the row's end.
    let kind: String
    let kindColor: Color

    /// A Brief opener row: the card's kind on its paper, its title, its kind in secondary text.
    init(_ page: DeckPage) {
        let palette = DeckPalette.of(page)
        self.init(symbol: palette.symbol, ink: palette.ink, wash: palette.colors.wash,
                  title: Self.title(page), kind: palette.shortName, kindColor: Color.hxTextSecondary)
    }

    init(symbol: String, ink: Color, wash: Color, title: String, kind: String, kindColor: Color) {
        self.symbol = symbol
        self.ink = ink
        self.wash = wash
        self.title = title
        self.kind = kind
        self.kindColor = kindColor
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(AppFont.caption(weight: .semibold))
                .foregroundStyle(ink)
                .frame(width: 26, height: 26)
                .background(wash, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
                .accessibilityHidden(true)
            Text(verbatim: title)
                .font(AppFont.subheadline())
                .foregroundStyle(Color.hxTextPrimary)
                .lineLimit(2)
            Spacer(minLength: 8)
            Text(verbatim: kind)
                .font(AppFont.caption())
                .foregroundStyle(kindColor)
                .lineLimit(1)
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }

    /// The card's own title (a year-ago card's day), else its question, else what kind of card it is.
    static func title(_ page: DeckPage) -> String {
        switch page {
        case .followUps(let cards):
            return cards.count == 1 ? cards[0].title ?? "1 follow-up" : "\(cards.count) follow-ups"
        case .card(let card):
            // A year-ago card's title is his own opening words; its row names the day instead.
            if let day = card.dateLabel { return day }
            // A Mandarin card's title is a brief about him; its row names who he talks with, said to him.
            if card.isMandarin { return card.mandarinScene }
            // A letter's title is only "To her"; its row names today's prompt.
            let first = card.isLetter && card.act != nil ? [card.question, card.title] : [card.title, card.question]
            return first.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? DeckPalette.of(card).name
        }
    }
}

extension DeckCardText {
    /// A card's lead font, wherever the card is drawn. Saved words (a quote, a book highlight,
    /// a past journal entry, a journal entry picked for the week) keep the serif; every other lead is the rounded display voice,
    /// smaller as the lead grows.
    static func leadFont(for card: DeckCard, lead: String) -> Font {
        let style = leadStyle(length: lead.count, isQuote: card.itemKind == "quote")
        let quotesSavedWords = ["quote", "book", "on_this_day", "journal"].contains(card.itemKind ?? "")
        return quotesSavedWords ? AppFont.serif(style: style) : AppFont.display(style: style, weight: .semibold)
    }

    /// A lead's text style: a quote at title size, anything else smaller as it grows.
    static func leadStyle(length: Int, isQuote: Bool) -> Font.TextStyle {
        isQuote ? .title : length > 480 ? .body : length > 220 ? .title3 : .title2
    }
}

extension View {
    /// On a card's ScrollView: a soft fade into `fill` and a down arrow in `mark` while there is
    /// more card below. Daily Deck cards and Brain review bites share it.
    func moreBelowHint(fill: Color, mark: Color) -> some View {
        modifier(MoreBelowHint(fill: fill, mark: mark))
    }
}

private struct MoreBelowHint: ViewModifier {
    let fill: Color
    let mark: Color

    @State private var overflows = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // The card's foot is a bottom inset: words hidden behind it are still below.
                geometry.contentSize.height - geometry.contentOffset.y
                    > geometry.containerSize.height - geometry.contentInsets.bottom + 8
            } action: { _, more in
                overflows = more
            }
            .overlay(alignment: .bottom) { hint }
    }

    @ViewBuilder
    private var hint: some View {
        if overflows {
            LinearGradient(colors: [fill.opacity(0), fill], startPoint: .top, endPoint: .bottom)
                .frame(height: 64)
                .overlay(alignment: .bottom) {
                    Image(systemName: "chevron.compact.down")
                        .font(.system(.title3, weight: .semibold))
                        .foregroundStyle(mark.opacity(0.45))
                        .padding(.bottom, 8)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    /// On a card's scroll view: pulling up past the end and letting go runs `action` (Send
    /// feedback), with a cue that fades in as the card is pulled. Nil turns it off.
    func swipeUpForFeedback(mark: Color, action: (() -> Void)?) -> some View {
        modifier(SwipeUpForFeedback(mark: mark, action: action))
    }
}

private struct SwipeUpForFeedback: ViewModifier {
    let mark: Color
    let action: (() -> Void)?

    /// How far past the end a card is pulled before letting go opens feedback.
    private static let threshold: CGFloat = 72
    /// How far past the end the card is, clamped to the threshold.
    @State private var pull: CGFloat = 0
    @State private var isDragging = false
    /// Pulled far enough by a finger (not a fling's bounce); letting go now opens feedback.
    @State private var isArmed = false

    func body(content: Content) -> some View {
        content
            .onScrollPhaseChange { old, new in
                isDragging = new == .interacting
                if old == .interacting, !isDragging, isArmed { action?() }
                if !isDragging { isArmed = false }
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                let end = max(geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height,
                              -geometry.contentInsets.top)
                return min(max(geometry.contentOffset.y - end, 0), Self.threshold).rounded()
            } action: { _, pull in
                guard action != nil else { return }
                self.pull = pull
                if isDragging { isArmed = pull >= Self.threshold }
            }
            .overlay(alignment: .bottom) { cue }
            .hxSensoryFeedback(.impact(weight: .light), trigger: isArmed) { _, armed in armed }
            .accessibilityActions {
                if let action {
                    Button(action: action) { Text(verbatim: "Send Feedback") }
                }
            }
    }

    @ViewBuilder
    private var cue: some View {
        // Only under a finger: a fling's bounce past the end never shows it.
        if action != nil, isDragging, pull > 0 {
            Label { Text(verbatim: isArmed ? "Release for feedback" : "Pull up for feedback") } icon: {
                Image(systemName: "message")
            }
            .font(AppFont.footnote(weight: .semibold))
            .foregroundStyle(mark)
            .opacity(Double(pull / Self.threshold))
            .padding(.bottom, 14)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
