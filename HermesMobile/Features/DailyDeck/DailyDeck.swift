import Foundation

/// A Daily Deck: the morning (or evening) brief as cards. The server writes it to
/// `briefs/<date>.<kind>.json` in the brief's workspace (second-brain
/// `tools/daily_deck.py`); the app only reads it and sends the answers back.
struct DailyDeck: Decodable, Equatable {
    let version: Int?
    let date: String
    let kind: String
    let advisor: String?
    /// A card that fails to decode (no `id`, say) is dropped, never the deck.
    let cards: [DeckCard]
    /// What the morning check found and did, a line per checked part; missing means none.
    let checks: [DeckCheck]

    private enum CodingKeys: String, CodingKey { case version, date, kind, advisor, cards, checks }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try? c.decodeIfPresent(Int.self, forKey: .version)
        date = try c.decode(String.self, forKey: .date)
        kind = try c.decode(String.self, forKey: .kind)
        advisor = try? c.decodeIfPresent(String.self, forKey: .advisor)
        cards = try c.decode([Lossy<DeckCard>].self, forKey: .cards).compactMap(\.value)
        checks = ((try? c.decodeIfPresent([Lossy<DeckCheck>].self, forKey: .checks)) ?? []).compactMap(\.value)
    }

    static func decode(_ content: String) throws -> DailyDeck {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(DailyDeck.self, from: Data(content.utf8))
    }
}

/// One finding of the morning check (second-brain `tools/daily_deck.py`): a card's part
/// (`card`, `question`), what was wrong with it, and what the check did about it.
struct DeckCheck: Decodable, Equatable {
    /// The card's id.
    let card: String
    let part: String?
    /// `judge:<criterion>` when the eval judge failed the part.
    let defect: String?
    /// `kept` (shown as is), `regenerated`, `fallback`, or `ok`.
    let action: String?

    /// Whether the eval judge failed this part.
    var judgeFailed: Bool { defect?.hasPrefix("judge:") == true }

    private enum CodingKeys: String, CodingKey { case card, part, defect, action }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        card = try c.decode(String.self, forKey: .card)
        part = try? c.decodeIfPresent(String.self, forKey: .part)
        defect = try? c.decodeIfPresent(String.self, forKey: .defect)
        action = try? c.decodeIfPresent(String.self, forKey: .action)
    }
}

/// One card. Every field but `id` and `type` is optional so a newer deck never
/// fails to decode; an unknown `type` renders its `fallback` text as a plain card.
@dynamicMemberLookup
struct DeckCard: Decodable, Equatable, Identifiable {
    enum CardType: Equatable {
        case headline, prompt, decision, reflect, item, sleep, goal, changes, ask, dinner, habits, section, close
        /// The job search at a glance: coming interviews and the pipeline's numbers, read live (`DeckSearchCard`).
        case search
        /// A morning of an AI week's lesson (`DeckLessonCard`), in place of the idea cards.
        case lesson
        /// A season front's divider: where it stands, its week as dots, and its one thing today.
        case front
        /// The weekly review's cards (`WeeklyReviewModels.swift`): the cover of moments, last week's
        /// intention, one card per value, next week's intention, and the note to the future.
        case cover, lastIntention, value, intention, keepsakes
        /// The Sunday review's training card: Hulcher's read of the week's lifting and his proposals.
        case training
        /// The Sunday review's money card: the week's spending, read live from `spending.json` (`WeekMoneyCard`).
        case weekMoney
        /// The monthly review's own cards (`MonthlyReview*.swift`): the cover, the weeks arc, the month
        /// in dots, an insight, the month's sleep, and a reflection question with what led to it.
        case monthCover, monthWeeks, monthDots, monthInsight, monthSleep, monthQuestion
        /// The weekly review's own cards in the monthly format (`WeeklyWrappedCards.swift`): did last week's
        /// intention hold, and next week's intention as Atlas proposes it.
        case weekHeld, weekPlan, weekLetter, weekValues
        case unknown(String)

        init(_ raw: String) {
            switch raw {
            case "headline": self = .headline
            case "prompt": self = .prompt
            case "decision": self = .decision
            case "reflect": self = .reflect
            case "item": self = .item
            case "sleep": self = .sleep
            case "goal": self = .goal
            case "changes": self = .changes
            case "ask": self = .ask
            case "search": self = .search
            case "lesson": self = .lesson
            case "dinner": self = .dinner
            case "habits": self = .habits
            case "section": self = .section
            case "close": self = .close
            case "front": self = .front
            case "cover": self = .cover
            case "keepsakes": self = .keepsakes
            case "last_intention": self = .lastIntention
            case "value": self = .value
            case "intention": self = .intention
            case "training": self = .training
            case "week_money": self = .weekMoney
            case "month_cover": self = .monthCover
            case "month_weeks": self = .monthWeeks
            case "month_dots": self = .monthDots
            case "month_insight": self = .monthInsight
            case "month_sleep": self = .monthSleep
            case "month_question": self = .monthQuestion
            case "week_held": self = .weekHeld
            case "week_plan": self = .weekPlan
            case "week_letter": self = .weekLetter
            case "week_values": self = .weekValues
            default: self = .unknown(raw)
            }
        }
    }

    /// The decoded fields, read as `card.title`. A card has ~75 of them, several KB inline, so they live
    /// behind one reference: an unoptimized build's view bodies copy a card dozens of times per frame, and
    /// inline copies overflowed the iPhone's 1 MB main-thread stack on opening the deck.
    private final class Storage {
        let fields: Fields
        /// The card's text with its emphasis, parsed once per text (`markdown(_:)`).
        var markdown: [String: AttributedString] = [:]
        let lock = NSLock()
        init(_ fields: Fields) { self.fields = fields }
    }

    private let storage: Storage

    init(from decoder: Decoder) throws { storage = Storage(try Fields(from: decoder)) }

    var id: String { storage.fields.id }

    /// `inlineMarkdown(text)`, parsed the first time this card shows it and kept with the card, so a card
    /// redrawn during a swipe never parses Markdown again.
    func markdown(_ text: String) -> AttributedString {
        storage.lock.withLock {
            if let parsed = storage.markdown[text] { return parsed }
            let parsed = inlineMarkdown(text)
            storage.markdown[text] = parsed
            return parsed
        }
    }

    subscript<T>(dynamicMember keyPath: KeyPath<Fields, T>) -> T { storage.fields[keyPath: keyPath] }

    static func == (lhs: DeckCard, rhs: DeckCard) -> Bool {
        lhs.storage === rhs.storage || lhs.storage.fields == rhs.storage.fields
    }

    /// The Brain page the card's source opens, by the vault folder its link lives in.
    var sourceRoute: BrainRoute? { self.link.flatMap(Self.brainRoute(forLink:)) }

    /// A vault path as the Brain page it is: the folder decides the module (the server's
    /// `brain_catalog` scans the same folders) and the page id is the path with `.md`.
    static func brainRoute(forLink link: String) -> BrainRoute? {
        let folders: [(String, BrainModuleID)] = [
            ("wiki/", .wiki), ("journal/", .journal), ("email_ingest/summaries/", .articles),
            ("crm/contacts/", .people), ("youtube_highlights/summaries/", .highlights),
            ("daughter/letters/", .letters), ("memories/", .memories), ("us/", .us),
            ("threads/", .threads),
        ]
        let path = link.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let module = folders.first(where: { path.hasPrefix($0.0) })?.1 else { return nil }
        return .page(module, path.hasSuffix(".md") ? path : path + ".md")
    }

    /// The open card's foot button for a source in `module`.
    static func openTitle(for route: BrainRoute) -> String {
        guard case .page(let module, _) = route else { return "Open in Brain" }
        switch module {
        case .wiki: return "Open the page"
        case .journal: return "Open the journal day"
        case .articles: return "Open the article"
        case .people: return "Open their page"
        case .highlights: return "Open the video"
        case .letters: return "Open the letter"
        case .memories: return "Open the story"
        case .us: return "Open in Us"
        case .threads: return "Open the topic"
        }
    }

    /// The front a `section` divider opens, by name ("Landing the AI role"), from its kicker "This week · <front>".
    var frontName: String? {
        guard self.type == .section, let kicker = self.lines.first, let dot = kicker.range(of: " · ") else { return nil }
        return String(kicker[dot.upperBound...])
    }

        /// What VoiceOver reads for a `section` divider: "This week, Being a father, <the question>", then the intention line when it has one.
    /// `lines[0]` is "This week · <area>"; the question is the title.
    var sectionSpokenLabel: String { sectionSpokenLabel(question: self.title) }

    /// The same label for the question on screen, which Regenerate may have changed.
    func sectionSpokenLabel(question: String?) -> String {
        let kicker = (self.lines.first ?? "This week").replacingOccurrences(of: " · ", with: ", ")
        return [kicker, question, self.intention?.line].compactMap { $0 }.joined(separator: ", ")
    }

    /// The placeholder of a decision card's answer box once `chosen` (a text action) is picked:
    /// the card's own question (the Sunday view-take's "Your take, in a sentence"), else "Your answer".
    func answerPrompt(chosen: String) -> String {
        chosen == "edit" ? "Your version" : (self.question ?? "Your answer")
    }

    /// The Sunday review's close of the week's question: his answers as `entries`, Still open / Settled.
    var isViewTake: Bool { self.type == .decision && self.itemKind == "view_take" }

    /// The line under `title` in the writing sheet: what the question is about, when the title alone doesn't
    /// say. Nil when it would repeat the title. Saved words (a quote, a highlight, a past entry) are marked so.
    func writingCue(under title: String) -> (text: String, isSavedWords: Bool)? {
        let said = self.gist ?? (self.type == .prompt ? self.context : self.body)
        guard let line = said?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty else { return nil }
        let bare = title.trimmingCharacters(in: CharacterSet(charactersIn: "“”\"").union(.whitespacesAndNewlines))
        guard !line.hasPrefix(bare) else { return nil }
        let isSaved = self.gist == nil && ["quote", "book", "on_this_day", "journal"].contains(self.itemKind ?? "")
        return (String(self.markdown(line).characters), isSaved)
    }

    /// A birthday to answer (`birthday-<name>`): its day is today, so it never waits inside "2 follow-ups".
    var isBirthday: Bool { self.type == .decision && id.hasPrefix("birthday-") }

    /// Whether the card asks something he answers in writing, so its question can be swapped from the swipe up.
    /// The live Mandarin card, the photo story's pick and a card rated 1 to 10 keep their own.
    var takesQuestionSwap: Bool {
        guard self.question?.isEmpty == false, !isMandarin, !isStoryPick, selfRatings == nil else { return false }
        switch self.type {
        case .prompt, .reflect, .item: return true
        case .monthQuestion: return !self.altQuestions.isEmpty
        default: return false
        }
    }

    /// A decision that belongs on the shared follow-ups page: every decision but the view-take.
    var isFollowUp: Bool { self.type == .decision && !isViewTake }

    /// The prose a decision row shows under its title: none when it repeats the title, and none
    /// when the card has `entries`, since `body` is only their plain copy for older builds.
    var decisionBody: String? {
        guard self.entries.isEmpty, let body = self.body, body != self.title else { return nil }
        return body
    }

    /// The Dad card: a prompt to say something to his daughter, with the countdown to her birth
    /// (then her age) in `lines`. Its answer is filed as a letter to her, not into the journal.
    var isLetter: Bool { self.type == .prompt && self.itemKind == "letter" }

    /// The season front about being her father.
    static let herFront = "fatherhood"

    /// Asks for a letter to her or for words said to her, or belongs to the front about being her father. None of them
    /// shows while pages about her are paused (`BookModel.isHerPaused`). The weekly review's choice of a front stays:
    /// there `front` is only the one suggested.
    var isAboutHer: Bool {
        isLetter || (isMandarin && self.speaker == "baby") || (self.front == Self.herFront && self.fronts.isEmpty)
    }

    // What a card that stays leaves out while pages about her are paused.

    func shownTags(herPaused: Bool) -> [DeckTag] { openerTags.filter { !herPaused || !$0.isAboutHer } }
    func shownLines(herPaused: Bool) -> [String] {
        guard herPaused else { return self.lines }
        let hers = Set(self.headlineTags.filter(\.isAboutHer).map(\.text))
        return self.lines.filter { !hers.contains($0) }
    }
    func shownOptions(herPaused: Bool) -> [DeckSleepTag] { self.options.filter { !herPaused || $0.front != Self.herFront } }
    func shownFronts(herPaused: Bool) -> [DeckSleepTag] { self.fronts.filter { !herPaused || $0.id != Self.herFront } }
    func shownWeekRows(herPaused: Bool) -> [DeckFrontRow] { self.weekRows.filter { !herPaused || $0.front != Self.herFront } }
    func shownYesterdayOne(herPaused: Bool) -> DeckYesterdayOne? {
        herPaused && self.yesterdayOne?.front == Self.herFront ? nil : self.yesterdayOne
    }

    /// The Mandarin practice card: one question from his life to tell out loud, hear retold naturally,
    /// and tell again. Its answer is filed to the vault's Mandarin log.
    var isMandarin: Bool { self.type == .prompt && self.itemKind == "mandarin" }

    /// The Looking back card: a question about a story, a friend, a time of his life, or something to let go.
    /// Its answer is filed to the vault's past/ folder, not the journal.
    var isPast: Bool { self.type == .prompt && self.itemKind == "past" }

    /// The Looking ahead card: a question about who he's becoming, or a message to his future self (offering
    /// `returns`); on the day a message comes back, the message quoted in `thread`. Filed to the vault's future/.
    var isFuture: Bool { self.type == .prompt && self.itemKind == "future" }

    /// The Us card: one private question about Alex and the two of them, on a rotating theme (its `title`:
    /// Seeing her, Me as a partner, Us as parents, Our story), sometimes with a retro's words quoted in `thread`.
    /// Drawn like Looking back; filed to the vault's us/, not the journal.
    var isUs: Bool { self.type == .prompt && self.itemKind == "us" }

    /// The Tell a story card: a time of his life (`reason` "Tell a story · Fall 2003", `title` "You were 9",
    /// `context` the place), one question, and three `techniques`. He records a minute on video, rates it and
    /// notes what he noticed; the vault files the ratings and note to stories/ (the video stays on the phone).
    var isStory: Bool { self.type == .prompt && self.itemKind == "story" }

    /// The Sunday review's Keep your best telling card: the week's `tellings` to watch back, one to keep on the
    /// Mac (uploaded when picked, `statuses["kept"]`) and what he liked about it (`text`).
    var isStoryPick: Bool { self.type == .prompt && self.itemKind == "story_pick" }

    /// The return a Looking ahead message gets when he doesn't pick one (the vault files a missing `returns` as this).
    static let defaultReturn = "1y"

    /// One of Atlas's open questions from last night's self-review: `context` is its short title and
    /// the question follows. Its answer is filed into that night's dream log, which the next review reads.
    var isDream: Bool { self.type == .prompt && self.itemKind == "dream" }

    /// The weekly work-ethic card's traits, each rated 1–10 by tapping instead of typed. Keyed off
    /// the card's stable id, so decks already written get the picker too; the answer stays text.
    var selfRatings: [String]? {
        self.type == .prompt && id == "q-hormozi" ? ["Consistency", "Intensity", "Focus", "Boredom tolerance", "Sacrifice"] : nil
    }

    /// Whether answering this card means typing (prompt and reflect cards, and a sleep or goal card's note).
    var takesText: Bool {
        (self.type == .prompt && selfRatings == nil) || self.type == .reflect || self.type == .sleep || self.type == .goal || self.type == .dinner
    }

    /// Whether "Not for Me" applies: material the brief chose, not the deck's own pages.
    var takesFeedback: Bool {
        switch self.type {
        case .prompt, .reflect, .item, .unknown: true
        case .headline, .decision, .sleep, .goal, .changes, .ask, .search, .lesson, .dinner, .habits, .section, .close, .front: false
        case .cover, .lastIntention, .value, .intention, .keepsakes, .training, .weekMoney: false
        case .monthCover, .monthWeeks, .monthDots, .monthInsight, .monthSleep, .monthQuestion, .weekHeld, .weekPlan, .weekLetter, .weekValues: false
        }
    }

    struct Fields: Decodable, Equatable {
        let id: String
        let type: CardType
        /// For `item` cards: book, insight, video, youtube, media. A `prompt` card's is `letter` for the Dad card.
        let itemKind: String?
        let title: String?
        let body: String?
        let source: String?
        let lines: [String]
        let question: String?
        let context: String?
        /// Who speaks the `context` when it isn't the card's own voice: the day's advisor on the letter.
        let contextFrom: String?
        let voice: String?
        let why: String?
        let draft: DeckDraft?
        let actions: [DeckAction]
        let fallback: String?
        /// Why the brief picked this card today ("fits today's thread · unseen 3 weeks").
        let reason: String?
        /// Other questions for the same material; Regenerate steps through them.
        let altQuestions: [String]
        /// On the headline card: one sentence about yesterday (a weekly review's: about the week), written by the brief.
        let recap: String?
        /// A recap's items (a review's days, answers, or last week's plan), each under an optional label;
        /// on a weekly review's headline, the week's highlights under their days.
        let entries: [DeckEntry]
        /// A weekly review's mood card: energy and mood per weekday, nil where nothing was written.
        let points: [DeckPoint]
        /// A weekly review's goals card: one meter per commitment.
        let meters: [DeckMeter]
        /// A goals card's paper name ("wiki"), as its goal sets it.
        let color: String?
        /// A sleep card's rating labels, worst to best; the answer's `rating` is a 1-based index.
        let scale: [String]
        /// A sleep card's numbers from the user's watch.
        let sleep: DeckSleep?
        /// A sleep card's tags: what might have shaped the night, tapped beside the rating.
        let tags: [DeckSleepTag]
        /// A goal card's personal goals (slugs). The card checks in on them live through the Goals API;
        /// `fallback` is the brief's text for when the server can't serve them.
        let goals: [String]
        /// A Mandarin card's progress as the deck was built (not shown; kept for the practice record).
        let progress: DeckMandarinProgress?
        /// A Mandarin card's question (in `question`, as characters) in pinyin, one syllable per
        /// character (`questionRuby`), and in English.
        let questionPinyin: String?
        let questionRuby: [String]?
        let questionEn: String?
        /// A Mandarin card's line naming the real thing he can tell: "Saturday you ran 10 miles."
        let hook: String?
        /// Who a Mandarin card has him talk with: "mom", "dad", "parents" or "baby".
        let speaker: String?
        /// A Mandarin card's question in a few words, said to him: "Mom asks about the move".
        let scene: String?
        /// A weekly review's What changed card: the fixes whose status moved this week, newest first.
        let rows: [DeckChangeRow]
        /// The headline's style rules learned or dropped since the last deck (`tools/style_learn.py`).
        let learned: [DeckLearned]
        /// The day's variant card: this card written two ways, picked between on the close card; nil on other cards.
        let variant: DeckVariant?
        /// A weekly card's chapter ("remember", "reflect", "values", "steer"); the cover and close have none.
        let chapter: String?
        /// A training card's headline, its short bullets, and Hulcher's proposals for next week.
        let headline: String?
        let bullets: [String]
        let proposals: [BodyProposal]
        /// A training card's numbers (`gym.week_stats`): its tiles and the lifts that went up.
        let trainingStats: DeckTrainingStats?
        /// A money card's week, its Monday ("2026-10-12"): the `week_details` entry it shows.
        let weekStart: String?
        /// The cover's week number, date range ("Oct 19–25"), and the note a year-ago self left.
        let weekNumber: Int?
        let range: String?
        let noteFromPast: DeckPastNote?
        /// The cover's moments of the week and the spares Swap brings in, and how the week ended.
        let moments: [DeckMoment]
        let spares: [DeckMoment]
        let ended: String?
        /// The v3 last-intention card's intention and its if-then plan, as last week sealed them.
        let text: String?
        let ifThen: String?
        /// A v3 value card's value ("people", wire `value`) and its name ("Showed up for my people");
        /// with the last-intention card, the week's `fact` beside it.
        let valueID: String?
        let name: String?
        let fact: DeckFact?
        /// A section divider's intention from Sunday's review; nil when empty.
        let intention: DeckIntentionLine?
        /// The v3 intention card's coach changes, one per goal.
        let changes: [DeckGoalChange]
        /// A Piece card's argument and quotes, from the long piece's map (the vault's tools/piece_view.py).
        let piece: DeckPiece?
        /// A dinner card's night ("2026-10-26"), the dinner it asks about.
        let date: String?
        /// A dinner card's choices: the week's dinners not yet logged, then "other" and "out". The pick
        /// files as the answer's `action`, 👍/👎 as `rating` 2/1, and a cooking note as `text`. The close
        /// card's three actions for today's one thing, and the headline's Done / Partly / Not today for
        /// yesterday's, file the same way.
        let options: [DeckSleepTag]
        /// A Looking ahead card's choices for when a message to future him comes back ("1m", "6m", "1y", "5y"),
        /// filed as the answer's `returns`; empty on every other card.
        let returns: [DeckSleepTag]
        /// A Tell a story card's three speaking techniques to pick one from; empty on every other card.
        let techniques: [DeckStoryTechnique]
        /// The Sunday review's Keep your best telling card: the week's filed tellings, oldest first.
        let tellings: [DeckStoryTelling]
        /// A front divider's (and the week divider's) week: a row of day dots per daily commitment, pips for a count.
        let weekRows: [DeckFrontRow]
        /// A front divider's one thing to do today (wire `today`): "Outreach: Anthropic, from Today's Ask".
        let todayAction: String?
        /// The headline's pick from yesterday's close card (wire `yesterday_one`), asked whether it happened.
        let yesterdayOne: DeckYesterdayOne?
        /// The habit card (`DeckHabitsCard`): his habits with their week, the day he marks (wire `yesterday`),
        /// and his own plan for the hard hour when he has written one.
        let habits: [DeckHabit]
        let habitsDay: String?
        let hardHour: DeckHardHour?
        /// The habit card's reasons a miss can give (wire `reasons`), the start times it offers for today's plan
        /// (`times`), the habit the plan is for (`ask_habit`), and that habit's small version today (`ask_minimum`).
        let habitReasons: [String]
        let startTimes: [String]
        let askHabit: String?
        let askMinimum: String?
        /// The season front a card belongs to ("ai", "fatherhood", "living-well", "relationships", or "tail"
        /// for "Also"); on a `front` divider, the front it opens.
        let front: String?
        /// The weekly review's intention card: the fronts to lead next week with, the suggested one in
        /// `front`, and why it was suggested.
        let fronts: [DeckSleepTag]
        let frontReason: String?
        /// A monthly review card's month: the cover's totals, the weeks, the dots, an insight's stat (`DeckMonth`).
        let month: DeckMonth?

        /// The vault file the card came from (`ref.link`, "wiki/nyc-marathon"); nil for pooled
        /// material with no page of its own (books, quotes, videos).
        let link: String?
        /// The pool item the brief picked (`ref.pool`, "media:kafka", "video:<id>"); nil for cards it didn't pick from a pool.
        let pool: String?

        /// Which of the week's drafted questions this card's sources answer (`week.variant`, 0 the first);
        /// nil on every card that isn't one of the week's sources.
        let weekVariant: Int?

        // Deck by job (vault 2026-10-27): every card but the headline and close names its act. A deck with
        // no `act` anywhere is an older deck and renders as before.

        /// The job this card belongs to: `today`, `ideas`, `writing`, `body`, or `people` (`DeckAct.order`).
        let act: String?
        /// The headline's tag lines, each with its kind of mark (wire `tags`, `{icon, text}`); a sleep card's
        /// `tags` decode into `tags` instead.
        let headlineTags: [DeckTag]
        /// The opener's week and today's events, drawn as a calendar (`DeckOpenerCalendar`); nil on older decks
        /// and when the calendar didn't load.
        let calendar: DeckDayCalendar?
        /// An idea card's one-sentence gist, its verbatim quotes, its labelled parts, and the week's question it serves.
        let gist: String?
        let quotes: [DeckPiece.Quote]
        let parts: [DeckPart]
        let weekQuestion: String?
        /// A check-in's or letter's thread: yesterday's words it picks up from.
        let thread: DeckThread?
        /// An idea card's link to something he wrote before: an answer he filed or an open question (wire `linked`).
        let linked: DeckThread?
        /// The idea a writing card's prompt builds on (wire `from_idea`), for its "From today's idea" chip.
        let fromIdea: DeckFromIdea?
        /// A Thread card's closest save (wire `saved`), for its "You saved" chip.
        let saved: DeckSaved?
        /// A second look's steps (wire `look`), on the Looking back card that has them (`DeckLookCard`).
        let look: DeckLook?
        /// A lesson card's part and its visual (wire `lesson`).
        let lesson: DeckLesson?
        /// An idea card's take on its source, in a sentence or two; older decks have only the `gist`.
        let take: String?
        /// Whether an idea card was written from a summary, with none of the source's own text on hand (wire
        /// `summary: true`, or `source_text: false`). Nil on decks that don't say; `DeckIdea` works it out.
        let isFromSummary: Bool?
        /// A year-ago card's day, "Tue, Oct 28, 2025".
        let dateLabel: String?
        /// A Looking back card's photo from his Google Takeout (vault `tools/photos.py`), shown above the question.
        let photo: DeckPhoto?

        private enum CodingKeys: String, CodingKey {
            case id, type, title, body, source, lines, question, context, contextFrom, voice, why, draft, actions, fallback
            case reason, altQuestions, entries, recap, scale, sleep, tags, points, meters, color, goals, ref
            case progress, questionPinyin, questionRuby, questionEn, hook, speaker, scene, rows, week
            case chapter, weekNumber, range, noteFromPast, headline, bullets, proposals, weekStart, stats
            case piece, learned, variant, date, options, returns, techniques, tellings, front, fronts, frontReason, weekRows, yesterdayOne
            case todayAction = "today"
            case habits, hardHour, askHabit, askMinimum
            case habitReasons = "reasons"
            case startTimes = "times"
            case habitsDay = "yesterday"
            case moments, spares, ended, text, ifThen, name, fact, changes, intention
            case act, gist, quotes, parts, weekQuestion, thread, linked, fromIdea, saved, dateLabel, month
            case take, summary, sourceText, calendar, photo, look, lesson
            case valueID = "value"
            case itemKind = "kind"
        }

        private struct Week: Decodable {
            let variant: Int?

            init(from decoder: Decoder) throws {
                variant = try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Int.self, forKey: .variant)
            }

            private enum CodingKeys: String, CodingKey { case variant }
        }

        private struct Ref: Decodable {
            let link: String?
            let pool: String?

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                link = try? c.decodeIfPresent(String.self, forKey: .link)
                pool = try? c.decodeIfPresent(String.self, forKey: .pool)
            }

            private enum CodingKeys: String, CodingKey { case link, pool }
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            type = CardType((try? c.decode(String.self, forKey: .type)) ?? "")
            itemKind = try? c.decodeIfPresent(String.self, forKey: .itemKind)
            title = try? c.decodeIfPresent(String.self, forKey: .title)
            body = try? c.decodeIfPresent(String.self, forKey: .body)
            source = try? c.decodeIfPresent(String.self, forKey: .source)
            lines = (try? c.decodeIfPresent([String].self, forKey: .lines)) ?? []
            question = try? c.decodeIfPresent(String.self, forKey: .question)
            context = try? c.decodeIfPresent(String.self, forKey: .context)
            contextFrom = (try? c.decodeIfPresent(String.self, forKey: .contextFrom)).flatMap { $0.isEmpty ? nil : $0 }
            voice = try? c.decodeIfPresent(String.self, forKey: .voice)
            why = try? c.decodeIfPresent(String.self, forKey: .why)
            draft = try? c.decodeIfPresent(DeckDraft.self, forKey: .draft)
            actions = ((try? c.decodeIfPresent([Lossy<DeckAction>].self, forKey: .actions)) ?? []).compactMap(\.value)
            fallback = try? c.decodeIfPresent(String.self, forKey: .fallback)
            reason = try? c.decodeIfPresent(String.self, forKey: .reason)
            recap = (try? c.decodeIfPresent(String.self, forKey: .recap))
                .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            altQuestions = (try? c.decodeIfPresent([String].self, forKey: .altQuestions)) ?? []
            entries = ((try? c.decodeIfPresent([Lossy<DeckEntry>].self, forKey: .entries)) ?? []).compactMap(\.value)
            points = ((try? c.decodeIfPresent([Lossy<DeckPoint>].self, forKey: .points)) ?? []).compactMap(\.value)
            meters = ((try? c.decodeIfPresent([Lossy<DeckMeter>].self, forKey: .meters)) ?? []).compactMap(\.value)
            color = try? c.decodeIfPresent(String.self, forKey: .color)
            scale = (try? c.decodeIfPresent([String].self, forKey: .scale)) ?? []
            sleep = try? c.decodeIfPresent(DeckSleep.self, forKey: .sleep)
            tags = ((try? c.decodeIfPresent([Lossy<DeckSleepTag>].self, forKey: .tags)) ?? []).compactMap(\.value)
            goals = (try? c.decodeIfPresent([String].self, forKey: .goals)) ?? []
            progress = try? c.decodeIfPresent(DeckMandarinProgress.self, forKey: .progress)
            questionPinyin = try? c.decodeIfPresent(String.self, forKey: .questionPinyin)
            questionRuby = try? c.decodeIfPresent([String].self, forKey: .questionRuby)
            questionEn = try? c.decodeIfPresent(String.self, forKey: .questionEn)
            hook = (try? c.decodeIfPresent(String.self, forKey: .hook)).flatMap { $0.isEmpty ? nil : $0 }
            speaker = try? c.decodeIfPresent(String.self, forKey: .speaker)
            scene = (try? c.decodeIfPresent(String.self, forKey: .scene)).flatMap { $0.isEmpty ? nil : $0 }
            rows = ((try? c.decodeIfPresent([Lossy<DeckChangeRow>].self, forKey: .rows)) ?? []).compactMap(\.value)
            learned = ((try? c.decodeIfPresent([Lossy<DeckLearned>].self, forKey: .learned)) ?? []).compactMap(\.value)
            variant = try? c.decodeIfPresent(DeckVariant.self, forKey: .variant)
            weekVariant = (try? c.decodeIfPresent(Week.self, forKey: .week))?.variant
            chapter = try? c.decodeIfPresent(String.self, forKey: .chapter)
            headline = Self.nonEmpty(try? c.decodeIfPresent(String.self, forKey: .headline))
            bullets = ((try? c.decodeIfPresent([Lossy<String>].self, forKey: .bullets)) ?? []).compactMap(\.value)
            proposals = ((try? c.decodeIfPresent([Lossy<BodyProposal>].self, forKey: .proposals)) ?? []).compactMap(\.value)
                .filter { !$0.id.isEmpty }
            trainingStats = try? c.decodeIfPresent(DeckTrainingStats.self, forKey: .stats)
            weekStart = try? c.decodeIfPresent(String.self, forKey: .weekStart)
            weekNumber = try? c.decodeIfPresent(Int.self, forKey: .weekNumber)
            range = try? c.decodeIfPresent(String.self, forKey: .range)
            noteFromPast = try? c.decodeIfPresent(DeckPastNote.self, forKey: .noteFromPast)
            moments = ((try? c.decodeIfPresent([Lossy<DeckMoment>].self, forKey: .moments)) ?? []).compactMap(\.value)
            spares = ((try? c.decodeIfPresent([Lossy<DeckMoment>].self, forKey: .spares)) ?? []).compactMap(\.value)
            ended = try? c.decodeIfPresent(String.self, forKey: .ended)
            text = try? c.decodeIfPresent(String.self, forKey: .text)
            ifThen = try? c.decodeIfPresent(String.self, forKey: .ifThen)
            valueID = try? c.decodeIfPresent(String.self, forKey: .valueID)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
            fact = try? c.decodeIfPresent(DeckFact.self, forKey: .fact)
            intention = (try? c.decodeIfPresent(DeckIntentionLine.self, forKey: .intention))
                .flatMap { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            changes = ((try? c.decodeIfPresent([Lossy<DeckGoalChange>].self, forKey: .changes)) ?? []).compactMap(\.value)
            piece = (try? c.decodeIfPresent(DeckPiece.self, forKey: .piece)).flatMap { $0.steps.isEmpty ? nil : $0 }
            date = try? c.decodeIfPresent(String.self, forKey: .date)
            options = ((try? c.decodeIfPresent([Lossy<DeckSleepTag>].self, forKey: .options)) ?? []).compactMap(\.value)
            returns = ((try? c.decodeIfPresent([Lossy<DeckSleepTag>].self, forKey: .returns)) ?? []).compactMap(\.value)
            techniques = ((try? c.decodeIfPresent([Lossy<DeckStoryTechnique>].self, forKey: .techniques)) ?? []).compactMap(\.value)
            tellings = ((try? c.decodeIfPresent([Lossy<DeckStoryTelling>].self, forKey: .tellings)) ?? []).compactMap(\.value)
            month = try? c.decodeIfPresent(DeckMonth.self, forKey: .month)
            front = (try? c.decodeIfPresent(String.self, forKey: .front)).flatMap { $0.isEmpty ? nil : $0 }
            fronts = ((try? c.decodeIfPresent([Lossy<DeckSleepTag>].self, forKey: .fronts)) ?? []).compactMap(\.value)
            frontReason = (try? c.decodeIfPresent(String.self, forKey: .frontReason)).flatMap { $0.isEmpty ? nil : $0 }
            weekRows = ((try? c.decodeIfPresent([Lossy<DeckFrontRow>].self, forKey: .weekRows)) ?? []).compactMap(\.value)
            todayAction = (try? c.decodeIfPresent(String.self, forKey: .todayAction)).flatMap { $0.isEmpty ? nil : $0 }
            yesterdayOne = try? c.decodeIfPresent(DeckYesterdayOne.self, forKey: .yesterdayOne)
            let allHabits = ((try? c.decodeIfPresent([Lossy<DeckHabit>].self, forKey: .habits)) ?? []).compactMap(\.value)
            habits = allHabits.filter { !$0.isAboutHer }
            habitsDay = (try? c.decodeIfPresent(String.self, forKey: .habitsDay)).flatMap { $0.isEmpty ? nil : $0 }
            hardHour = try? c.decodeIfPresent(DeckHardHour.self, forKey: .hardHour)
            habitReasons = ((try? c.decodeIfPresent([String].self, forKey: .habitReasons)) ?? []).filter { !$0.isEmpty }
            startTimes = ((try? c.decodeIfPresent([String].self, forKey: .startTimes)) ?? []).filter { DeckClock.minutes($0) != nil }
            askHabit = (try? c.decodeIfPresent(String.self, forKey: .askHabit)).flatMap { asked in
                asked.isEmpty || allHabits.contains { $0.id == asked && $0.isAboutHer } ? nil : asked
            }
            askMinimum = (try? c.decodeIfPresent(String.self, forKey: .askMinimum)).flatMap { $0.isEmpty ? nil : $0 }
            act = (try? c.decodeIfPresent(String.self, forKey: .act)).flatMap { $0.isEmpty ? nil : $0 }
            headlineTags = ((try? c.decodeIfPresent([Lossy<DeckTag>].self, forKey: .tags)) ?? []).compactMap(\.value)
            calendar = (try? c.decodeIfPresent(DeckDayCalendar.self, forKey: .calendar)).flatMap { $0.isEmpty ? nil : $0 }
            gist = Self.nonEmpty(try? c.decodeIfPresent(String.self, forKey: .gist))
            quotes = ((try? c.decodeIfPresent([Lossy<DeckPiece.Quote>].self, forKey: .quotes)) ?? []).compactMap(\.value)
                .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            parts = ((try? c.decodeIfPresent([Lossy<DeckPart>].self, forKey: .parts)) ?? []).compactMap(\.value)
            weekQuestion = Self.nonEmpty(try? c.decodeIfPresent(String.self, forKey: .weekQuestion))
            thread = (try? c.decodeIfPresent(DeckThread.self, forKey: .thread)).flatMap { $0.quote.isEmpty ? nil : $0 }
            linked = (try? c.decodeIfPresent(DeckThread.self, forKey: .linked)).flatMap { $0.quote.isEmpty ? nil : $0 }
            fromIdea = (try? c.decodeIfPresent(DeckFromIdea.self, forKey: .fromIdea)).flatMap { $0.title.isEmpty ? nil : $0 }
            saved = (try? c.decodeIfPresent(DeckSaved.self, forKey: .saved)).flatMap { $0.title.isEmpty ? nil : $0 }
            look = try? c.decodeIfPresent(DeckLook.self, forKey: .look)
            lesson = try? c.decodeIfPresent(DeckLesson.self, forKey: .lesson)
            take = Self.nonEmpty(try? c.decodeIfPresent(String.self, forKey: .take))
            photo = (try? c.decodeIfPresent(DeckPhoto.self, forKey: .photo)).flatMap { DeckPhoto.isValidID($0.id) ? $0 : nil }
            isFromSummary = (try? c.decodeIfPresent(Bool.self, forKey: .summary))
                ?? (try? c.decodeIfPresent(Bool.self, forKey: .sourceText)).map { !$0 }
            dateLabel = Self.nonEmpty(try? c.decodeIfPresent(String.self, forKey: .dateLabel))
            let ref = try? c.decodeIfPresent(Ref.self, forKey: .ref)
            link = ref?.link.flatMap { $0.isEmpty ? nil : $0 }
            pool = ref?.pool.flatMap { $0.isEmpty ? nil : $0 }
        }

        private static func nonEmpty(_ text: String?) -> String? {
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return text
        }
    }
}

/// One of the headline's tag lines: what it is about (`advisor`, `race`, `due`, `birthday`, `fixes`) and its words.
struct DeckTag: Decodable, Equatable, Hashable {
    let icon: String?
    let text: String

    /// It counts the days to her.
    var isAboutHer: Bool { icon == "due" }

    /// The tag's mark; an icon the app doesn't know yet gets a plain dot.
    var symbol: String {
        switch icon {
        case "advisor": "bubble.left"
        case "race": "flag"
        case "due": "figure.and.child.holdinghands"
        case "birthday": "gift"
        case "fixes": "wrench.and.screwdriver"
        case "calendar": "calendar"
        default: "smallcircle.filled.circle"
        }
    }
}

/// The idea a writing card builds on: its card's id, its title, and its kind ("book", "wiki").
struct DeckFromIdea: Decodable, Equatable {
    let id: String?
    let title: String
    let kind: String?
}

/// One labelled part of an idea ("The loop", "text in, text out; your code runs the tools.").
struct DeckPart: Decodable, Equatable, Hashable {
    let label: String
    let text: String
    /// The source's own line the part stands on, when the card doesn't already show it up top.
    var quote: String? = nil
}

/// Yesterday's words a check-in or letter picks up from: a small label, the quote, and who said it where.
/// A photo on a Looking back card: its id in the Mac's Takeout index (served by `GET /api/photos/<id>`), when
/// it was taken ("June 2021"), and the people Google Photos named in it.
struct DeckPhoto: Codable, Hashable, Sendable {
    let id: String
    let when: String?
    let people: [String]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        when = (try? c.decodeIfPresent(String.self, forKey: .when)).flatMap { $0.isEmpty ? nil : $0 }
        people = ((try? c.decodeIfPresent([Lossy<String>].self, forKey: .people)) ?? []).compactMap(\.value)
    }

    init(id: String, when: String?, people: [String] = []) {
        self.id = id
        self.when = when
        self.people = people
    }

    /// The line under the photo: "June 2021 · Sam Lee, Pat", or "" when it has neither.
    var caption: String {
        ([when].compactMap { $0 } + (people.isEmpty ? [] : [people.joined(separator: ", ")])).joined(separator: " · ")
    }

    /// What VoiceOver says for the photo: "Your photo from June 2021, with Sam Lee, Pat".
    var spokenLabel: String {
        var text = "Your photo"
        if let when { text += " from \(when)" }
        if !people.isEmpty { text += ", with \(people.joined(separator: ", "))" }
        return text
    }

    /// The full-screen viewer's title: when it was taken, else "Photo".
    var lightboxTitle: String { when ?? "Photo" }

    /// Twelve lowercase hex characters, the vault's id shape, so an id can only ever name a photo.
    static func isValidID(_ id: String) -> Bool {
        id.count == 12 && id.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }

    private enum CodingKeys: String, CodingKey { case id, when, people }
}

struct DeckThread: Decodable, Equatable {
    let label: String?
    let quote: String
    let at: String?
    /// A Thread card's lines, each with its own date (vault `threads.py`), shown in place of `quote` and `at`, which
    /// stay for older builds. Empty on every other thread.
    var lines: [Line] = []

    struct Line: Decodable, Equatable, Hashable {
        let quote: String
        let at: String?
    }
}

extension DeckThread {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = try? c.decodeIfPresent(String.self, forKey: .label)
        quote = try c.decode(String.self, forKey: .quote)
        at = try? c.decodeIfPresent(String.self, forKey: .at)
        lines = ((try? c.decodeIfPresent([Lossy<Line>].self, forKey: .lines)) ?? []).compactMap(\.value)
            .filter { !$0.quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private enum CodingKeys: String, CodingKey { case label, quote, at, lines }
}

/// What a Thread card's topic connects to in what he saved (vault `threads.py`), for its "You saved" chip.
struct DeckSaved: Decodable, Equatable {
    let title: String
    /// Its vault file, which the chip opens as a Brain page.
    var path: String?

    var route: BrainRoute? { path.flatMap(DeckCard.brainRoute(forLink:)) }
}

/// Last night from the user's watch, already written by the brief: `headline` is hours against need
/// ("8.5 h of 9 h needed", nil before the watch syncs), `lines` the timing and recovery (for decks
/// without tiles), `nights` the last seven, oldest first, for the charts. `tiles` are last night's
/// stats (asleep, woke, slept, wake-ups), `coach` the sleep coach's note and `insight` the one-line
/// fallback when there is no note. `hrvBand` is Garmin's normal range for HRV.
struct DeckSleep: Decodable, Equatable {
    let headline: String?
    let lines: [String]
    let nights: [DeckNight]
    let insight: String?
    let tiles: [DeckSleepTile]
    let coach: DeckSleepCoach?
    let hrvBand: ClosedRange<Double>?
    let hrvStatus: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        headline = try? c.decodeIfPresent(String.self, forKey: .headline)
        lines = (try? c.decodeIfPresent([String].self, forKey: .lines)) ?? []
        nights = (try? c.decodeIfPresent([DeckNight].self, forKey: .nights)) ?? []
        insight = (try? c.decodeIfPresent(String.self, forKey: .insight)).flatMap { $0.isEmpty ? nil : $0 }
        tiles = ((try? c.decodeIfPresent([Lossy<DeckSleepTile>].self, forKey: .tiles)) ?? []).compactMap(\.value)
        coach = try? c.decodeIfPresent(DeckSleepCoach.self, forKey: .coach)
        let band = (try? c.decodeIfPresent([Double].self, forKey: .hrvBand)) ?? []
        hrvBand = band.count == 2 && band[0] < band[1] ? band[0]...band[1] : nil
        hrvStatus = (try? c.decodeIfPresent(String.self, forKey: .hrvStatus)).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// `hrv_band` and `hrv_status` on the wire: the deck decodes snake_case keys.
    private enum CodingKeys: String, CodingKey { case headline, lines, nights, insight, tiles, coach, hrvBand, hrvStatus }
}

/// One of last night's stats, already written by the brief: "Wake-ups", "4", "usually 2 · 54 min awake".
struct DeckSleepTile: Decodable, Equatable {
    let label: String
    let value: String
    let note: String?
}

/// The sleep coach's note on the card: who wrote it and what she said.
struct DeckSleepCoach: Decodable, Equatable {
    let name: String
    let text: String
}

/// Something that might have shaped the night ("Late meal"); `id` is what gets filed. A dinner
/// card's options have the same shape.
struct DeckSleepTag: Decodable, Equatable, Identifiable {
    let id: String
    let label: String
    /// On the close card's actions, the front the action serves ("ai", "fatherhood", …).
    var front: String? = nil
}

/// One night on the charts: its weekday, hours slept against hours needed, and overnight HRV
/// (each nil when unknown).
struct DeckNight: Decodable, Equatable {
    let day: String
    let hours: Double?
    let need: Double?
    let hrv: Double?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = (try? c.decode(String.self, forKey: .day)) ?? ""
        hours = try? c.decodeIfPresent(Double.self, forKey: .hours)
        need = try? c.decodeIfPresent(Double.self, forKey: .need)
        hrv = try? c.decodeIfPresent(Double.self, forKey: .hrv)
    }

    private enum CodingKeys: String, CodingKey { case day, hours, need, hrv }
}

/// One item in a recap card. An entry that fails to decode is dropped, never the card.
/// The Sunday training card's week in numbers (vault `gym_coach._stats_json`): pounds lifted and time as tiles,
/// and each lift that went up as a tile ("100 lb", "from 90 lb"). Every part decodes tolerantly, so a missing
/// one is just left off the card.
struct DeckTrainingStats: Decodable, Equatable {
    let tiles: [DeckMonth.Sleep.NumberTile]
    let improved: [Lift]

    struct Lift: Decodable, Equatable {
        let name: String
        let value: String
        let note: String?

        var tile: DeckMonth.Sleep.NumberTile { .init(label: name, value: value, note: note) }
    }

    private enum CodingKeys: String, CodingKey { case tiles, improved }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tiles = ((try? c.decodeIfPresent([Lossy<DeckMonth.Sleep.NumberTile>].self, forKey: .tiles)) ?? []).compactMap(\.value)
        improved = ((try? c.decodeIfPresent([Lossy<Lift>].self, forKey: .improved)) ?? []).compactMap(\.value)
    }
}

struct DeckEntry: Decodable, Equatable, Hashable {
    let label: String?
    let text: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = try? c.decodeIfPresent(String.self, forKey: .label)
        text = try c.decode(String.self, forKey: .text)
    }

    private enum CodingKeys: String, CodingKey { case label, text }
}

/// A Piece card's long piece, laid out from its map: the argument in numbered steps, each with where it
/// sits in the piece ("Parts 3–5 · from 0:24"), then a few quotes from across it in its own words.
struct DeckPiece: Decodable, Equatable, Hashable {
    struct Step: Decodable, Equatable, Hashable {
        let name: String?
        let claim: String
        let span: String?
    }

    struct Quote: Decodable, Equatable, Hashable {
        let text: String
        let at: String?
    }

    /// "3 hours · 15 parts".
    let meta: String?
    let steps: [Step]
    let quotes: [Quote]

    init(meta: String?, steps: [Step], quotes: [Quote]) {
        self.meta = meta
        self.steps = steps
        self.quotes = quotes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        meta = try? c.decodeIfPresent(String.self, forKey: .meta)
        steps = ((try? c.decodeIfPresent([Lossy<Step>].self, forKey: .steps)) ?? []).compactMap(\.value)
            .filter { !$0.claim.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        quotes = ((try? c.decodeIfPresent([Lossy<Quote>].self, forKey: .quotes)) ?? []).compactMap(\.value)
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private enum CodingKeys: String, CodingKey { case meta, steps, quotes }
}

/// One weekday on the mood card. Energy (Garmin Body Battery) and mood (read from what you
/// wrote, with the `quote` it rests on) run 1–10; sleep is hours. nil is a gap.
struct DeckPoint: Decodable, Equatable, Hashable {
    let label: String
    let energy: Int?
    let mood: Int?
    let sleep: Double?
    let quote: String?
    let note: String?
}

/// One commitment's week on the goals card, grouped under its goal.
struct DeckMeter: Decodable, Equatable, Hashable {
    let group: String?
    let label: String
    let done: Int
    let target: Int

    /// How full the meter is, 0–1.
    var fraction: Double { target > 0 ? min(1, Double(done) / Double(target)) : 0 }
}

/// One row of a weekly review's What changed card: a fix from the feedback loop whose status
/// moved this week. `id` is the feedback entry's, `said` the user's note (clipped), `change` the
/// plan's title. `undoable` is set while the fix is shipped; Undo posts the entry's `undo` decision.
struct DeckChangeRow: Decodable, Equatable, Identifiable {
    enum State: Equatable {
        case shipped, merged, held, recurred, reverted
        case unknown(String)

        init(_ raw: String) {
            switch raw {
            case "shipped": self = .shipped
            case "merged": self = .merged
            case "held": self = .held
            case "recurred": self = .recurred
            case "reverted": self = .reverted
            default: self = .unknown(raw)
            }
        }

        /// The state chip's words: "Shipped", "Recurred ×2", "Undone".
        func label(recurred: Int?) -> String {
            switch self {
            case .shipped: "Shipped"
            case .merged: "Merged"
            case .held: "Held"
            case .recurred: (recurred ?? 0) > 0 ? "Recurred ×\(recurred ?? 0)" : "Recurred"
            case .reverted: "Undone"
            case .unknown(let raw): raw.prefix(1).uppercased() + raw.dropFirst()
            }
        }
    }

    let id: String
    let said: String
    let change: String
    let state: State
    let recurred: Int?
    let undoable: Bool?
    /// The same card as it was written before the fix and after it, so the fix can be seen to have worked.
    /// Both or neither: one face alone shows nothing.
    let proof: Proof?

    /// One card written twice: before a fix and after it.
    struct Proof: Equatable {
        let before: DeckChangeFace
        let after: DeckChangeFace
    }

    private enum CodingKeys: String, CodingKey { case id, said, change, state, recurred, undoable, before, after }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        said = (try? c.decodeIfPresent(String.self, forKey: .said)) ?? ""
        change = (try? c.decodeIfPresent(String.self, forKey: .change)) ?? ""
        state = State((try? c.decodeIfPresent(String.self, forKey: .state)) ?? "")
        recurred = try? c.decodeIfPresent(Int.self, forKey: .recurred)
        undoable = try? c.decodeIfPresent(Bool.self, forKey: .undoable)
        let before = (try? c.decodeIfPresent(DeckChangeFace.self, forKey: .before)).flatMap { $0.isEmpty ? nil : $0 }
        let after = (try? c.decodeIfPresent(DeckChangeFace.self, forKey: .after)).flatMap { $0.isEmpty ? nil : $0 }
        if let before, let after, before != after { proof = Proof(before: before, after: after) } else { proof = nil }
    }
}

/// A card as it read at one moment, on a What changed row: what a reader would notice of it. Decoded from a card
/// in the deck's own shape, every field optional; a face with no words is dropped.
struct DeckChangeFace: Decodable, Equatable {
    /// The card's title, else the first line it led with.
    let title: String?
    /// The first of the source's own lines it quoted.
    let quote: String?
    /// Its take on the source: `take`, else its gist, context or body.
    let text: String?
    let question: String?

    var isEmpty: Bool { title == nil && quote == nil && text == nil && question == nil }

    private enum CodingKeys: String, CodingKey { case title, quotes, take, gist, context, body, question, kind }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func words(_ key: CodingKeys) -> String? {
            (try? c.decodeIfPresent(String.self, forKey: key))
                .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        }
        title = words(.title)
        question = words(.question)
        let quotes = ((try? c.decodeIfPresent([Lossy<DeckPiece.Quote>].self, forKey: .quotes)) ?? []).compactMap(\.value)
            .map { DeckIdea.unquoted($0.text) }.filter { !$0.isEmpty }
        // An old book highlight's body is the source's own words.
        let isHighlight = words(.kind) == "book" && words(.gist) == nil && quotes.isEmpty
        quote = quotes.first ?? (isHighlight ? words(.body).map(DeckIdea.unquoted) : nil)
        let said = words(.take) ?? words(.gist) ?? words(.context) ?? (isHighlight ? nil : words(.body))
        text = said == title ? nil : said
    }
}

/// The local model's feedback on a Mandarin telling: his story retold the way a native speaker would
/// say it (with its pinyin per character) and up to three upgrades marked in it. Feedback filed before
/// upgrades (fixes, gaps, flow) decodes with none. A block without `natural` doesn't decode, so
/// nothing half-shows.
struct DeckMandarinFeedback: Codable, Equatable {
    let said: String?
    let natural: String
    let naturalRuby: [String]?
    let upgrades: [DeckMandarinUpgrade]

    init(said: String? = nil, natural: String, naturalRuby: [String]? = nil, upgrades: [DeckMandarinUpgrade] = []) {
        self.said = said
        self.natural = natural
        self.naturalRuby = naturalRuby
        self.upgrades = upgrades
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        said = try? c.decodeIfPresent(String.self, forKey: .said)
        natural = try c.decode(String.self, forKey: .natural)
        naturalRuby = try? c.decodeIfPresent([String].self, forKey: .naturalRuby)
        upgrades = ((try? c.decodeIfPresent([Lossy<DeckMandarinUpgrade>].self, forKey: .upgrades)) ?? []).compactMap(\.value)
    }

    private enum CodingKeys: String, CodingKey { case said, natural, naturalRuby, upgrades }
}

/// One change worth learning: his words, the better words (in the retelling), their English and why.
/// `fromBefore` marks a phrasebook phrase woven back in where it fit.
struct DeckMandarinUpgrade: Codable, Equatable, Hashable {
    let said: String
    let better: String
    let betterRuby: [String]?
    let en: String?
    let why: String?
    let fromBefore: Bool

    init(said: String, better: String, betterRuby: [String]? = nil, en: String? = nil, why: String? = nil,
         fromBefore: Bool = false) {
        self.said = said
        self.better = better
        self.betterRuby = betterRuby
        self.en = en
        self.why = why
        self.fromBefore = fromBefore
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        said = try c.decode(String.self, forKey: .said)
        better = try c.decode(String.self, forKey: .better)
        betterRuby = try? c.decodeIfPresent([String].self, forKey: .betterRuby)
        en = (try? c.decodeIfPresent(String.self, forKey: .en)).flatMap { $0.isEmpty ? nil : $0 }
        why = (try? c.decodeIfPresent(String.self, forKey: .why)).flatMap { $0.isEmpty ? nil : $0 }
        fromBefore = (try? c.decodeIfPresent(Bool.self, forKey: .fromBefore)) ?? false
    }

    private enum CodingKeys: String, CodingKey { case said, better, betterRuby, en, why, fromBefore }
}

/// Phrases in the book, how many he used in this week's answers, and English words per answer this
/// week and the week before (nil without answers).
struct DeckMandarinProgress: Codable, Equatable {
    let phrases: Int?
    let usedWeek: Int?
    let englishNow: Double?
    let englishBefore: Double?
}

/// Decodes one item, or nothing when it is malformed, so a bad item never costs the list.
struct Lossy<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

struct DeckDraft: Decodable, Equatable {
    let to: String?
    let channel: String?
    let text: String?
}

/// A decision button. `input == "text"` asks for text before choosing it
/// (an answer, or an edited draft); the server maps the choice to its command.
struct DeckAction: Decodable, Equatable, Identifiable {
    let id: String
    let label: String
    let input: String?
    /// Set on a "Text <name>" action: the phone's own Messages sends it, and the
    /// card is answered only once the message went out.
    let message: DeckMessage?

    var takesText: Bool { input == "text" }
}

/// A text the phone sends itself: who to, and the suggested words (editable in the sheet).
struct DeckMessage: Decodable, Equatable {
    /// An iMessage phone number or email.
    let to: String
    let body: String?
}

/// A Messages sheet is presented per recipient.
extension DeckMessage: Identifiable {
    var id: String { to }
}

extension DeckMessage {
    /// `sms:` to the same recipient and words, for a device without the Messages sheet (the
    /// simulator). A phone number keeps only its digits and a leading `+`, so "+1 (555) 010-0100"
    /// still makes a link; the body escapes `&`, `+`, `=` and `#`, which would cut it short.
    var smsURL: URL? {
        var safe = CharacterSet.urlQueryAllowed
        safe.remove(charactersIn: "&+=#?")
        let recipient = to.contains("@")
            ? to.trimmingCharacters(in: .whitespaces).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? to
            : String(to.trimmingCharacters(in: .whitespaces).enumerated()
                .filter { $1.isNumber || ($1 == "+" && $0 == 0) }.map(\.element))
        let words = body?.addingPercentEncoding(withAllowedCharacters: safe) ?? ""
        return URL(string: "sms:\(recipient)" + (words.isEmpty ? "" : "&body=\(words)"))
    }
}

/// What the user did with one card. Only non-empty answers are sent.
struct DeckAnswer: Codable, Equatable {
    var card: String
    var text: String?
    var action: String?
    /// A sleep card's rating: a 1-based index into the card's `scale`.
    var rating: Int?
    /// A sleep card's tapped tags (ids); nil for none. The vault reads a filed sleep answer without
    /// tags as none, so untapping them all and filing again clears them.
    var tags: [String]?
    /// The question answered, when it isn't the card's own (regenerated, or the user's).
    var question: String?
    /// A Looking ahead message's return (one of the card's `returns` ids); nil files as the card's default,
    /// a year. Not an answer on its own: only the words are.
    var returns: String?
    /// "Not for Me" on this card; a card with feedback leaves the deck.
    var feedback: DeckFeedback?
    /// The weekly cards' answers, each encoded only when set: a value card's 1–10 `scores`, the
    /// cover's kept `lists["moments"]` (his own moments' words in `notes`), last week's `statuses["last"]`,
    /// the intention card's `notes` and `lists["accepted"]`. Keys are the card's item ids. A list that is
    /// present but empty still answers: chips he removed are filed as none, not refilled from the draft.
    var scores: [String: Int]?
    var notes: [String: String]?
    var lists: [String: [String]]?
    var statuses: [String: String]?
    /// The habit card's start time for today's plan, "HH:mm"; nil for none.
    var time: String?

    /// Nothing typed or chosen. Text counts as typed, spaces too, so a field bound to it keeps a
    /// leading space while editing; filing trims, and a blank text files as none.
    var isEmpty: Bool {
        (text?.isEmpty ?? true) && action == nil && rating == nil && question == nil && returns == nil && feedback == nil && time == nil
            && !hasTags && !hasWeeklyFields
    }

    private var hasWeeklyFields: Bool {
        !(scores?.isEmpty ?? true) || !(notes?.isEmpty ?? true)
            || !(statuses?.isEmpty ?? true) || !(lists?.isEmpty ?? true)
    }

    private var hasTags: Bool { !(tags?.isEmpty ?? true) }

    private var hasText: Bool {
        !(text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    /// Written about, or sent away with Not for Me: the card already says how it landed, so
    /// Rate earlier cards doesn't ask again.
    var saysHowItLanded: Bool { hasText || feedback != nil }

    /// Whether this answers `card`: a decision whose chosen action needs text
    /// (Answer, Edit) answers nothing until the text is there.
    func isAnswer(for card: DeckCard) -> Bool {
        // The week's divider holds a question choice and a note, never an answer.
        if card.type == .section { return false }
        if let action, card.actions.first(where: { $0.id == action })?.takesText == true { return hasText }
        return hasText || action != nil || rating != nil || hasTags || hasWeeklyFields || time != nil
    }

    /// Whether this says something worth filing: an answer, or feedback on the card. On the week's
    /// divider that is the question chosen and the note on why.
    func isMeaningful(for card: DeckCard) -> Bool {
        if card.type == .section { return question != nil || hasText }
        return feedback != nil || isAnswer(for: card)
    }
}

/// Why a card wasn't for the user. `brain brief file` weighs future picks by it.
struct DeckFeedback: Codable, Equatable {
    enum Verdict: String, Codable {
        /// Not today; no signal about the material.
        case skip
        /// Show this kind of thing less.
        case less
        /// Show more like this (the Us card's 👍). The card stays in the deck to answer.
        case more
    }

    var verdict: Verdict
    /// Ids from `DeckFeedback.reasons(for:)`.
    var reasons: [String] = []
    var note: String?
    /// The question on screen when the vote was given (a swapped-in alternate, or his own); set on the
    /// Us card only, whose votes are about its question.
    var question: String?

    /// Whether the card leaves the deck: Skip and Less like this; More like this only records the vote.
    var dismissesCard: Bool { verdict != .more }

    static let reasons: [(id: String, label: String)] = [
        ("topic", "Topic isn't me anymore"),
        ("question", "Question misses"),
        ("repeat", "Seen it too often"),
        ("length", "Too long")
    ]

    /// The Us card's reasons: about the question, since its theme is fixed.
    static let usReasons: [(id: String, label: String)] = [
        ("wording", "Wording's off"),
        ("not_now", "Not now"),
        ("heavy", "Too heavy"),
        ("covered", "Covered it")
    ]

    /// The reason chips the feedback sheet offers on `card`.
    static func reasons(for card: DeckCard) -> [(id: String, label: String)] {
        card.isUs ? usReasons : reasons
    }
}

extension DeckFeedback {
    private enum CodingKeys: String, CodingKey { case verdict, reasons, note, question }

    /// `reasons`, `note` and `question` may be missing; an unknown verdict fails only this answer.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        verdict = try c.decode(Verdict.self, forKey: .verdict)
        reasons = (try? c.decodeIfPresent([String].self, forKey: .reasons)) ?? []
        note = try? c.decodeIfPresent(String.self, forKey: .note)
        question = try? c.decodeIfPresent(String.self, forKey: .question)
    }
}

/// What one swipe shows: a single card, or every follow-up together so they can be
/// cleared in one pass.
enum DeckPage: Identifiable, Equatable {
    case card(DeckCard)
    case followUps([DeckCard])

    var id: String {
        switch self {
        case .card(let card): card.id
        case .followUps(let cards): "followups-\(cards.first?.id ?? "")"
        }
    }

    /// Cards in deck order, with all follow-ups gathered onto one page where the first sat. A birthday is
    /// today's, so it has a page to itself. The Sunday view-take is a decision too, but it is the week's
    /// question, so it keeps its own page.
    static func pages(for cards: [DeckCard]) -> [DeckPage] {
        let followUps = cards.filter { $0.isFollowUp && !$0.isBirthday }
        var pages: [DeckPage] = []
        for card in cards {
            if card.isBirthday {
                pages.append(.followUps([card]))
            } else if card.isFollowUp {
                if card.id == followUps.first?.id { pages.append(.followUps(followUps)) }
            } else {
                pages.append(.card(card))
            }
        }
        return pages
    }

    /// Whether the page is the Us card, whose swipe up opens its question's feedback.
    var isUs: Bool {
        if case .card(let card) = self { return card.isUs }
        return false
    }

    /// Whether the page answers in place (a decision's answer box), so it needs the keyboard inset.
    var answersInPlace: Bool {
        switch self {
        case .followUps: true
        case .card(let card): card.type == .decision
        }
    }
}

/// One group of the opener's list: the cards before any divider (Today), or a front's, under its divider;
/// in a deck by job, one job's cards.
struct DeckAct {
    let name: String
    let divider: DeckCard?
    var pages: [DeckPage]

    /// A deck by job's acts, in the order they ship, with their names on the opener. The body cards (sleep, a goal's
    /// check) ship right after Today's and are listed with them (2026-11-06).
    static let order: [(id: String, name: String)] = [
        ("today", "Today"), ("ideas", "Ideas"), ("writing", "Writing"), ("people", "People"),
    ]

    /// Whether these pages come from a deck by job: any card names its act.
    static func isByJob(_ pages: [DeckPage]) -> Bool { pages.contains { $0.act != nil } }

    /// A deck by job's pages grouped by act in `order`; a page with no act joins Today, an act the app
    /// doesn't know follows the known ones. The opener and close are not listed, nor an empty act.
    static func byJob(_ pages: [DeckPage]) -> [DeckAct] {
        var groups = order.map { DeckAct(name: $0.name, divider: nil, pages: []) }
        var ids = order.map(\.id)
        for page in pages {
            if case .card(let card) = page, card.type == .headline || card.type == .close { continue }
            let act = page.act == "body" ? "today" : page.act ?? "today"
            if let index = ids.firstIndex(of: act) {
                groups[index].pages.append(page)
            } else {
                ids.append(act)
                groups.append(DeckAct(name: act.prefix(1).uppercased() + act.dropFirst(), divider: nil, pages: [page]))
            }
        }
        return groups.filter { !$0.pages.isEmpty }
    }
}

extension DeckPage {
    /// The page's act in a deck by job: its card's, or the first follow-up's.
    var act: String? {
        switch self {
        case .card(let card): card.act
        case .followUps(let cards): cards.first(where: { $0.act != nil })?.act
        }
    }
}

/// The answers file the agent saves verbatim and files with `brain brief file`.
/// A self-rating card's scores as its answer text, "Consistency: 8, intensity: 6, …": the same
/// line the vault files under the question, and read back from text typed before the picker.
enum DeckSelfRatings {
    /// Each trait's score in `text`, case-insensitive, with or without the colon or space ("Consistency8").
    static func scores(in text: String?, traits: [String]) -> [String: Int] {
        guard let text else { return [:] }
        var scores: [String: Int] = [:]
        for trait in traits {
            let pattern = "(?i)\\b" + NSRegularExpression.escapedPattern(for: trait) + "\\s*:?\\s*(10|[1-9])\\b"
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { continue }
            scores[trait] = Int(text[range])
        }
        return scores
    }

    /// The scores in trait order, unscored traits left out; nil when none is scored.
    static func text(_ scores: [String: Int], traits: [String]) -> String? {
        let parts = traits.enumerated().compactMap { index, trait in
            scores[trait].map { "\(index == 0 ? trait : trait.lowercased()): \($0)" }
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

struct DeckAnswersPayload: Encodable, Equatable, Sendable {
    let version = 1
    let date: String
    let kind: String
    let completedAt: String
    private(set) var answers: [DeckAnswer]
    /// The style learner's signals (`DeckSignals`), each left out when empty.
    let style: [DeckSignalRows.Style]?
    let usage: [DeckSignalRows.Usage]?
    let pick: DeckPick?
    let undo: [String]?

    private enum CodingKeys: String, CodingKey { case version, date, kind, completedAt, answers, style, usage, pick, undo }

    /// Answers in deck order, empty ones dropped, text trimmed; then the signals in deck order.
    init(deck: DailyDeck, answers: [String: DeckAnswer], signals: DeckSignals = DeckSignals(), completedAt: Date) {
        date = deck.date
        kind = deck.kind
        self.completedAt = ISO8601DateFormatter().string(from: completedAt)
        let rows = DeckSignalRows(signals, cardOrder: deck.cards.map(\.id))
        (style, usage, pick, undo) = (rows.style, rows.usage, rows.pick, rows.undo)
        self.answers = deck.cards.compactMap { card in
            guard var answer = answers[card.id], answer.isMeaningful(for: card) else { return nil }
            answer.text = answer.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            if answer.text?.isEmpty == true { answer.text = nil }
            return answer
        }
    }

    /// The one chat message that files the deck: where to save the JSON, the
    /// command to run, then the JSON itself.
    func message(refiling: Bool = false) throws -> String {
        let json = try fileContent()
        return """
        \(refiling ? "File my edits to the" : "File the") \(date) \(kind) brief: save the JSON below to \
        \(DailyDeckPaths.answers(date: date, kind: kind)) exactly (replacing any earlier copy), then run \
        `bin/brain brief file \(date) \(kind) --run-steps`, then do only the "Agent steps" it prints, in order.
        ```json
        \(json)
        ```
        """
    }

    /// The answers file's JSON, as the vault keeps it (`DeckAnswersFile` reads it back). `keeping` is what the vault
    /// holds on to for cards this deck doesn't show.
    func fileContent(keeping hidden: [DeckAnswer] = []) throws -> String {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var file = self
        file.answers += hidden
        return String(decoding: try encoder.encode(file), as: UTF8.self)
    }

    /// After the server filed the deck: the follow-ups only the agent can do, in order.
    /// Carries no JSON, since the answers are already filed.
    func followUpMessage(steps: [String]) -> String {
        let rules = kind == "monthly" ? "monthly-checkins/AGENTS.md" : "followups/AGENTS.md"
        return (["Finish filing the \(date) \(kind) brief. Its answers are already filed. Do these follow-up steps in order, per \(rules):"]
            + steps.map { "- \($0)" }).joined(separator: "\n")
    }
}

/// The answers file the agent saved when a deck was filed: the same shape the app sends.
enum DeckAnswersFile {
    private struct Body: Decodable { let answers: [Lossy<DeckAnswer>]? }

    /// Card id → answer; empty when the file is unreadable. A malformed answer is dropped alone.
    static func decodeAnswers(_ content: String) -> [String: DeckAnswer] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let answers = ((try? decoder.decode(Body.self, from: Data(content.utf8)))?.answers ?? []).compactMap(\.value)
        return Dictionary(answers.map { ($0.card, $0) }, uniquingKeysWith: { _, last in last })
    }
}

enum DailyDeckPaths {
    static let directory = "briefs"

    static func deck(date: String, kind: String) -> String { "\(directory)/\(date).\(kind).json" }
    static func answers(date: String, kind: String) -> String { "\(directory)/\(date).\(kind).answers.json" }

    /// "Oct 5" for `2026-10-05`.
    static func label(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return day }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// `2026-10-04` in the device's time zone: the deck's day is the user's day.
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// A `yyyy-MM-dd` day as noon that day in `calendar`; nil when it doesn't read as one.
    static func date(day: String, calendar: Calendar = .current) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
}

/// Per-server Daily Deck state in UserDefaults: the brief's workspace, today's
/// session, and unsent answers per deck. Keys end in `|<server absoluteString>` like the
/// other per-server preferences; `remove(for:)` runs when a server is removed.
struct DailyDeckStore {
    var defaults: UserDefaults = .standard

    private func key(_ name: String, _ server: URL) -> String { "dailyDeck.\(name)|\(server.absoluteString)" }

    func workspace(for server: URL) -> String? { defaults.string(forKey: key("workspace", server)) }

    func setWorkspace(_ path: String?, for server: URL) {
        // Another workspace's deck copy would open as this one's brief (DailyDeckViewModel.load).
        if path != workspace(for: server) { defaults.removeObject(forKey: key("deckCopy", server)) }
        defaults.set(path, forKey: key("workspace", server))
        defaults.removeObject(forKey: key("session", server))
    }

    /// The session the Brief reads the vault's files through. The server's file routes need a session, so
    /// one is kept and reused day after day (whichever day made it) instead of a new empty one each morning;
    /// `date` is the day asking. A session the server lost is replaced by the caller.
    func session(for server: URL, date: String) -> String? {
        latestSession(for: server)?.id
    }

    /// The newest stored day session, if any.
    func latestSession(for server: URL) -> (date: String, id: String)? {
        let stored = defaults.dictionary(forKey: key("session", server)) as? [String: String]
        return stored?.max { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    func setSession(_ sessionID: String, for server: URL, date: String) {
        defaults.set([date: sessionID], forKey: key("session", server))
    }

    /// Unsent answers per deck, kept for the most recent `draftDays` decks so editing an
    /// older deck never wipes today's. One held by `holdDrafts` stays until it is filed.
    func answers(for server: URL, date: String, kind: String) -> [String: DeckAnswer] {
        drafts(for: server)["\(date).\(kind)"] ?? [:]
    }

    func setAnswers(_ answers: [String: DeckAnswer], for server: URL, date: String, kind: String) {
        var all = drafts(for: server)
        all["\(date).\(kind)"] = answers.isEmpty ? nil : answers
        let held = heldDrafts(for: server)
        for stale in all.keys.filter({ !held.contains($0) }).sorted(by: >).dropFirst(Self.draftDays) { all[stale] = nil }
        if !held.isEmpty { defaults.set(held.filter { all[$0] != nil }.sorted(), forKey: key("held", server)) }
        let k = key("drafts", server)
        if all.isEmpty {
            defaults.removeObject(forKey: k)
        } else if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: k)
        }
    }

    static let draftDays = 7

    /// Keeps every draft there is now until it is filed, however many decks come after: he paused pages about her,
    /// and any of them may hold words on a card he can't see to file.
    func holdDrafts(for server: URL) {
        let drafts = drafts(for: server)
        if !drafts.isEmpty { defaults.set(drafts.keys.sorted(), forKey: key("held", server)) }
    }

    private func heldDrafts(for server: URL) -> Set<String> {
        Set(defaults.stringArray(forKey: key("held", server)) ?? [])
    }

    /// The page he was on when he left a deck he hasn't filed, by its id. One deck per server: the last one left.
    func place(for server: URL, date: String, kind: String) -> String? {
        let stored = defaults.dictionary(forKey: key("place", server)) as? [String: String]
        return stored?["\(date).\(kind)"]
    }

    func setPlace(_ page: String?, for server: URL, date: String, kind: String) {
        if let page {
            defaults.set(["\(date).\(kind)": page], forKey: key("place", server))
        } else if place(for: server, date: date, kind: kind) != nil {
            defaults.removeObject(forKey: key("place", server))
        }
    }

    /// The deck's style signals (`DeckSignals`), kept like the answers' drafts.
    func signals(for server: URL, date: String, kind: String) -> DeckSignals {
        guard let data = defaults.data(forKey: key("signals", server)),
              let all = try? JSONDecoder().decode([String: DeckSignals].self, from: data)
        else { return DeckSignals() }
        return all["\(date).\(kind)"] ?? DeckSignals()
    }

    func setSignals(_ signals: DeckSignals, for server: URL, date: String, kind: String) {
        let k = key("signals", server)
        var all = (defaults.data(forKey: k)).flatMap { try? JSONDecoder().decode([String: DeckSignals].self, from: $0) } ?? [:]
        all["\(date).\(kind)"] = signals.isEmpty ? nil : signals
        for stale in all.keys.sorted(by: >).dropFirst(Self.draftDays) { all[stale] = nil }
        if all.isEmpty {
            defaults.removeObject(forKey: k)
        } else if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: k)
        }
    }

    private func drafts(for server: URL) -> [String: [String: DeckAnswer]] {
        guard let data = defaults.data(forKey: key("drafts", server)),
              let all = try? JSONDecoder().decode([String: [String: DeckAnswer]].self, from: data)
        else { return [:] }
        return all
    }

    /// The deck last read for `server`, kept so today's brief can be reread without the server: the deck file
    /// as the server sent it and, when it was filed, its answers file. One deck per server.
    struct SavedDeck: Codable, Equatable {
        let date: String
        let kind: String
        let deck: String
        var answers: String?
    }

    func deckCopy(for server: URL, date: String, kind: String) -> SavedDeck? {
        guard let data = defaults.data(forKey: key("deckCopy", server)),
              let copy = try? JSONDecoder().decode(SavedDeck.self, from: data), copy.date == date, copy.kind == kind
        else { return nil }
        return copy
    }

    func setDeckCopy(_ copy: SavedDeck, for server: URL) {
        if let data = try? JSONEncoder().encode(copy) { defaults.set(data, forKey: key("deckCopy", server)) }
    }

    func remove(for server: URL) {
        let suffix = "|\(server.absoluteString)"
        for k in defaults.dictionaryRepresentation().keys where k.hasPrefix("dailyDeck.") && k.hasSuffix(suffix) {
            defaults.removeObject(forKey: k)
        }
    }
}

/// How a card reads top to bottom: the line it leads with (the quote, the takeaway), the
/// line saying where it came from, and everything else to scroll into.
struct DeckCardText: Equatable {
    var lead: String?
    var attribution: String?
    var detail: String?
    /// The lead is the card's question (a check-in with no message), so it isn't asked twice.
    var leadIsQuestion = false

    init(_ card: DeckCard) {
        switch card.type {
        case .prompt:
            // The advisor's whole message leads; the question follows it.
            lead = card.context ?? card.question
            leadIsQuestion = card.context == nil
            attribution = card.voice
        case .reflect:
            switch card.itemKind {
            case "quote":
                lead = card.body
                attribution = [card.title, card.source].compactMap { $0 }.joined(separator: ", ")
                detail = card.context
            case "book":
                lead = card.body.map { "“\($0)”" }
                attribution = card.source ?? card.title
                detail = card.context
            default:
                let (first, rest) = Self.split(card.body)
                lead = first ?? card.title
                attribution = first == nil ? card.source : [card.title, card.source == card.title ? nil : card.source]
                    .compactMap { $0 }.joined(separator: " · ")
                detail = Self.join(rest, card.context)
            }
            if let why = card.why { detail = Self.join(detail, "Why you saved it: \(why)") }
        case .item, .unknown:
            lead = card.title ?? card.fallback
            attribution = card.source == card.title ? nil : card.source
            // A recap's entries, a mood chart, or goal meters are drawn; the plain `body` copy is only
            // for older builds. A theme's summary is its `context`.
            let drawn = !card.entries.isEmpty || !card.points.isEmpty || !card.meters.isEmpty || card.piece != nil
            detail = card.context ?? (drawn ? nil : (card.body ?? (card.title == nil ? nil : card.fallback)))
        case .sleep, .dinner:
            // The question leads; the numbers show after the rating so they don't decide it.
            lead = card.question
            leadIsQuestion = true
        case .cover, .keepsakes, .monthCover, .monthWeeks, .monthDots, .habits:
            // Each is drawn by its own view; the cover leads with its title.
            lead = card.title
        case .monthInsight, .monthSleep:
            lead = card.title
            detail = card.body
        case .monthQuestion:
            lead = card.question
            leadIsQuestion = true
        case .weekHeld, .weekPlan, .weekLetter, .weekValues:
            lead = card.title
        case .lastIntention:
            lead = card.text
            detail = card.fact?.line
        case .value:
            lead = card.question
            leadIsQuestion = true
            attribution = card.name
        case .intention:
            lead = card.title
        case .training:
            lead = card.headline
        case .weekMoney:
            lead = card.title
        case .goal, .changes, .ask, .search:
            // The check-ins, the week's fixes and the Ask are drawn (`DeckGoalCard`, `DeckChangesCard`,
            // `DeckAskCard`).
            lead = card.title ?? card.fallback
        case .headline, .decision, .section, .close, .front, .lesson:
            lead = card.title
            detail = card.body
        }
        if attribution?.isEmpty == true { attribution = nil }
    }

    /// The opening sentence (two, when the first is a fragment) and the rest of `text`.
    static func split(_ text: String?) -> (String?, String?) {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return (nil, nil) }
        var sentences: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if ".!?".contains(character) {
                sentences.append(current)
                current = ""
            }
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { sentences.append(current) }
        var count = 1
        while count < sentences.count, sentences.prefix(count).joined().count < 40 { count += 1 }
        let lead = sentences.prefix(count).joined().trimmingCharacters(in: .whitespaces)
        let rest = sentences.dropFirst(count).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return (lead, rest.isEmpty ? nil : rest)
    }

    private static func join(_ a: String?, _ b: String?) -> String? {
        let parts = [a, b].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }
}

/// A weekly or monthly review deck in `briefs/`: `<date>.weekly.json` (the Sunday that ends the
/// week) or `<date>.monthly.json` (the month's last day).
struct DeckReview: Identifiable, Equatable {
    let date: String
    let kind: String
    let isFiled: Bool

    var id: String { "\(date).\(kind)" }

    /// "Week ending Oct 4" or "September review".
    var label: String {
        if kind == "weekly" { return "Week ending \(DailyDeckPaths.label(date))" }
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let day = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: 1))
        else { return "Month review" }
        return "\(day.formatted(.dateTime.month(.wide))) review"
    }

    static func all(in names: [String]) -> [DeckReview] {
        ["weekly", "monthly"].flatMap { kind in
            let filed = DailyDeckViewModel.filedDates(in: names, kind: kind)
            return DailyDeckViewModel.deckDates(in: names, kind: kind).map { DeckReview(date: $0, kind: kind, isFiled: filed.contains($0)) }
        }
        .sorted { ($0.date, $0.kind) > ($1.date, $1.kind) }
    }
}
