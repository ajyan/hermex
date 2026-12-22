import SwiftUI
import UIKit

/// Each kind of Daily Deck card has its own paper (`HermexPaper`), symbol, and spoken name.
struct DeckPalette: Equatable {
    let colors: HermexPaper
    /// The opener summarizes the day rather than being one kind of thing, so it sits on the
    /// neutral surface and keeps its color for the accents.
    let isNeutralCard: Bool
    /// The card's opaque fill: its glow card, or `hxSurface` for a neutral card.
    var paper: Color { isNeutralCard ? .hxSurface : colors.card }
    /// The card's role: a glow card in its paper, or a summary card for a neutral one.
    var cardRole: HXCardRole { isNeutralCard ? .summary : .glow(colors) }
    /// The card's hairline.
    var edge: Color { isNeutralCard ? .hxSeparator : colors.edge }
    /// Text and marks on the card: the paper's glow.
    var ink: Color { colors.glow }
    /// Supporting text on the card (a kind line, a small label, where a quote is from), at full strength: the
    /// paper's `secondaryInk` on a glow card, `hxTextSecondary` on a neutral one. Never the ink faded.
    var secondaryInk: Color { isNeutralCard ? .hxTextSecondary : colors.secondaryInk }

    /// A card's headline: in the card's hue while it is short (ink on a neutral card), in ink once
    /// it runs long, because a long question in a hue is slower to read (DESIGN.md § Type). The
    /// kicker, chips and button still carry the color.
    func headline(for text: String) -> Color { Self.isLongHeadline(text) ? .hxTextPrimary : cardRole.titleColor }

    /// Longer than about two lines of a card's title at the default text size.
    static func isLongHeadline(_ text: String) -> Bool { text.count > 56 }

    /// Whether a chip in `paper` sits on a card of another paper here, so its wash needs a solid
    /// ground (DESIGN.md § Surfaces). On a neutral card or its own paper the plain wash is right.
    func wearsAnotherPaper(than paper: HermexPaper) -> Bool { !isNeutralCard && paper != colors }
    /// Text on an `ink`-filled button.
    var onInk: Color { colors.onGlow }
    /// The kind's mark, drawn faintly in the card's corner.
    let symbol: String
    /// What VoiceOver calls this kind of card.
    let name: String
    /// The kind in one word, for the opener's list of cards ahead.
    let shortName: String

    private init(_ colors: HermexPaper, symbol: String, name: String, shortName: String, isNeutralCard: Bool = false) {
        self.colors = colors
        self.isNeutralCard = isNeutralCard
        self.symbol = symbol
        self.name = name
        self.shortName = shortName
    }

    /// This palette's symbol and names in another paper: a goal wears its own color (DESIGN.md §
    /// Decisions, "A goal keeps its own color") though the Brief's Brain palettes all wear the Brain's.
    func wearing(_ paper: HermexPaper) -> DeckPalette {
        DeckPalette(paper, symbol: symbol, name: name, shortName: shortName, isNeutralCard: isNeutralCard)
    }

    static let opener = DeckPalette(.opener, symbol: "sun.horizon", name: "Today", shortName: "Today", isNeutralCard: true)
    /// The "This week" divider: the opener's neutral paper, named for what it opens.
    static let section = DeckPalette(.opener, symbol: "calendar", name: "This week", shortName: "This week", isNeutralCard: true)
    /// The Sunday review's close of the week's question (its `view_take` card), on the divider's paper.
    static let weekQuestion = DeckPalette(.opener, symbol: "questionmark.bubble", name: "This week's question",
                                          shortName: "Question", isNeutralCard: true)
    /// A season front's divider: the neutral opener paper with the front's own symbol.
    static func front(_ slug: String?) -> DeckPalette {
        let (symbol, name, short) = fronts[slug ?? ""] ?? ("tray", "Also", "Also")
        return DeckPalette(.opener, symbol: symbol, name: name, shortName: short, isNeutralCard: true)
    }

    /// The week's divider: the This week paper, wearing the symbol of the front it leads with.
    static func section(front name: String?) -> DeckPalette {
        guard let symbol = fronts.values.first(where: { $0.name == name })?.symbol else { return section }
        return DeckPalette(.opener, symbol: symbol, name: "This week", shortName: "This week", isNeutralCard: true)
    }

    /// The season's fronts (the vault's views.AREAS): slug → symbol, name, short name.
    private static let fronts: [String: (symbol: String, name: String, short: String)] = [
        "ai": ("briefcase", "Landing the AI role", "AI role"), "fatherhood": ("heart", "Becoming a dad", "Dad"),
        "living-well": ("figure.run", "Body", "Body"), "relationships": ("person.2", "People", "People"),
    ]
    /// A deck by job's close, the week's habit tracker: a neutral summary card like the opener, since it sums up
    /// the week's habits (each row in its own paper) rather than being one kind of thing.
    static let tracker = DeckPalette(.opener, symbol: "checkmark.seal", name: "This week", shortName: "Close", isNeutralCard: true)
    /// The habit card: neutral like the tracker, since each habit's dots wear that habit's own paper.
    static let habits = DeckPalette(.opener, symbol: "checklist", name: "Habits", shortName: "Habits", isNeutralCard: true)
    static let quote = DeckPalette(.knowledge, symbol: "quote.opening", name: "Quote", shortName: "Quote")
    static let book = DeckPalette(.knowledge, symbol: "book.closed", name: "Book highlight", shortName: "Book")
    static let wiki = DeckPalette(.knowledge, symbol: "leaf", name: "From your wiki", shortName: "Wiki")
    static let reading = DeckPalette(.knowledge, symbol: "newspaper", name: "From your reading", shortName: "Reading")
    static let notes = DeckPalette(.knowledge, symbol: "lightbulb", name: "From your notes", shortName: "Notes")
    static let video = DeckPalette(.knowledge, symbol: "play.rectangle", name: "Video", shortName: "Video")
    static let past = DeckPalette(.knowledge, symbol: "clock.arrow.circlepath", name: "A year ago", shortName: "A year ago")
    /// A past journal entry picked for the week's question: the journal's paper, named for the journal.
    static let journal = DeckPalette(.knowledge, symbol: "book.pages", name: "Your journal", shortName: "Journal")
    /// Hulcher's Sunday training card, on the Body paper.
    static let money = DeckPalette(.money, symbol: "cart", name: "Money", shortName: "Money")
    static let training = DeckPalette(.training, symbol: "figure.strengthtraining.traditional", name: "Training", shortName: "Training")
    static let sleep = DeckPalette(.training, symbol: "moon.zzz", name: "Sleep", shortName: "Sleep")
    static let advisor = DeckPalette(.advisor, symbol: "bubble.left", name: "Check-in", shortName: "Check-in")
    /// The Dad card is the Dad advisor's, so it wears the advisor paper with its own mark.
    static let letter = DeckPalette(.advisor, symbol: "heart", name: "Letter to her", shortName: "Letter")
    static let lookingBack = DeckPalette(.dusk, symbol: "arrow.uturn.backward.circle", name: "Looking back", shortName: "Back")
    static let lookingAhead = DeckPalette(.dusk, symbol: "sunrise", name: "Looking ahead", shortName: "Ahead")
    /// The Us card: Us paper, with Brain › Us's mark (a heart on a page, not Letters' bare heart).
    static let us = DeckPalette(.us, symbol: BrainModuleID.us.symbolName, name: "Us", shortName: "Us")
    /// Tell a story: a minute of speaking practice on video, in the practice paper.
    static let story = DeckPalette(.story, symbol: "waveform", name: "Tell a story", shortName: "Story")
    static let mandarin = DeckPalette(.mandarin, symbol: "character.bubble", name: "Mandarin practice", shortName: "Mandarin")
    static let dinner = DeckPalette(.meal, symbol: "fork.knife", name: "Last night's dinner", shortName: "Dinner")
    /// Atlas's questions from last night's review: Atlas's own system cards (like What changed) wear the plain paper.
    static let dream = DeckPalette(.plain, symbol: "moon.stars", name: "Atlas asks", shortName: "Atlas")
    static let plain = DeckPalette(.knowledge, symbol: "tray", name: "From your library", shortName: "Library")
    /// A reflect card about a person (a week source from the CRM), in the person paper the Brain's
    /// People pages wear.
    static let people = DeckPalette(BrainModuleID.people.paper, symbol: "person.2", name: "From your people", shortName: "People")
    static let followUps = DeckPalette(.plain, symbol: "checklist", name: "Follow-ups", shortName: "Follow-ups")
    // A weekly review's Wrapped cards. Themes quote your own past words; mood reads like a
    // check-in; lessons come from your notes; the goals card wears its goal's paper.
    static let theme = DeckPalette(.dusk, symbol: "quote.bubble", name: "Theme", shortName: "Theme")
    static let mood = DeckPalette(.advisor, symbol: "waveform.path", name: "Energy and mood", shortName: "Mood")
    static let lessons = DeckPalette(.notes, symbol: "lightbulb", name: "Lessons", shortName: "Lessons")
    static let recap = DeckPalette(.plain, symbol: "list.bullet", name: "Recap", shortName: "Recap")
    /// The week's fixes from the feedback loop, on the recap's paper.
    static let changes = DeckPalette(.plain, symbol: "wrench.and.screwdriver", name: "What changed", shortName: "Changes")
    /// The v2 weekly review: every card of the week wears its paper, its two questions included.
    static let week = DeckPalette(.dusk, symbol: "sunset", name: "Your week", shortName: "Week")
    /// The Daily Ask and the search card are the job search, kin to Interview prep: they wear its paper, so they no
    /// longer read as "From your notes" (2026-11-06 review).
    static let ask = DeckPalette(.prep, symbol: "briefcase", name: "Today's Ask", shortName: "Ask")
    /// A morning of an AI week's lesson: kin to Prep's lessons, so it wears their paper.
    static let lesson = DeckPalette(.prep, symbol: "graduationcap", name: "Lesson", shortName: "Lesson")
    static let search = DeckPalette(.prep, symbol: "chart.bar", name: "Your job search", shortName: "Search")

    static func of(_ page: DeckPage) -> DeckPalette {
        switch page {
        case .followUps: return .followUps
        case .card(let card): return of(card)
        }
    }

    /// A page's palette within its deck: a v2 weekly review closes on the week's dusk paper, not
    /// the quote paper other decks close on.
    static func of(_ page: DeckPage, inV2Weekly: Bool) -> DeckPalette {
        if inV2Weekly, case .card(let card) = page, card.type == .close { return .week }
        return of(page)
    }

    /// A monthly review card (any card carrying a `month`): the paper of the kind it's about (an
    /// insight's, a value's) or the review's dusk, with a mark for what the card is.
    static func month(_ card: DeckCard) -> DeckPalette {
        let (symbol, name): (String, String) = switch card.type {
        case .monthCover: ("moon.stars", "Your month")
        case .monthWeeks: ("calendar", "Your weeks")
        case .monthDots: ("circle.grid.3x3", "Month in dots")
        case .monthInsight: (card.month?.symbol ?? "sparkles", "Insight")
        case .monthSleep: ("moon.zzz", "Sleep this month")
        case .monthQuestion: ("pencil.line", "Reflect")
        case .weekHeld: ("checkmark.seal", "Did it hold?")
        case .weekPlan: ("scope", "Next week's intention")
        case .weekLetter: ("envelope", "A letter to next year")
        case .weekValues: ("heart.circle", "Your values")
        case .value: ("heart.circle", "Value")
        case .prompt: ("pencil.line", "Reflect")
        case .close: ("checkmark.seal", "Close")
        default: ("sunset", "Your month")
        }
        // A review is one place, so its cards wear its dusk whatever color the vault names; sleep and the
        // letter keep the papers of where they live (Body, People).
        let paper: HermexPaper = switch card.type {
        case .monthSleep: .training
        case .weekLetter: .advisor
        default: .dusk
        }
        return DeckPalette(paper, symbol: symbol, name: name, shortName: "Month")
    }

    static func of(_ card: DeckCard) -> DeckPalette {
        if card.month != nil { return month(card) }
        switch card.type {
        case .headline: return .opener
        case .section: return .section(front: card.frontName)
        case .front: return .front(card.front)
        case .close: return card.weekRows.isEmpty ? .quote : .tracker
        case .prompt where card.isStoryPick: return .story
        case .prompt where card.chapter != nil: return .week
        case .prompt:
            if card.isPast { return .lookingBack }
            if card.isFuture { return .lookingAhead }
            if card.isUs { return .us }
            if card.isStory { return .story }
            return card.isMandarin ? .mandarin : card.isLetter ? .letter : card.isDream ? .dream : .advisor
        case .sleep: return .sleep
        case .goal:
            let goal = GoalPaper.palette(named: card.color ?? "", slug: card.goals.first ?? card.id)
            return DeckPalette(goal.colors, symbol: "flag", name: "Goals", shortName: "Goals")
        case .ask: return .ask
        case .search: return .search
        case .lesson: return .lesson
        case .dinner: return .dinner
        case .habits: return .habits
        case .decision: return card.isViewTake ? .weekQuestion : .followUps
        case .changes: return .changes
        case .cover, .lastIntention, .value, .intention, .keepsakes: return .week
        case .training: return .training
        case .weekMoney: return .money
        case .monthCover, .monthWeeks, .monthDots, .monthInsight, .monthSleep, .monthQuestion, .weekHeld, .weekPlan, .weekLetter, .weekValues:
            return month(card)
        case .item, .unknown:
            switch card.itemKind {
            case "theme": return .theme
            case "mood": return .mood
            case "lessons": return .lessons
            case "recap": return .recap
            case "goals":
                let goal = GoalPaper.palette(named: card.color ?? "", slug: card.meters.first?.group ?? card.id)
                return DeckPalette(goal.colors, symbol: "flag", name: "Goals", shortName: "Goals")
            default: return .plain
            }
        case .reflect:
            switch card.itemKind {
            case "quote": return .quote
            case "book": return .book
            case "wiki": return .wiki
            case "media": return .reading
            case "insight": return .notes
            case "video": return .video
            case "on_this_day": return .past
            case "journal": return .journal
            case "crm": return .people
            default: return .plain
            }
        }
    }

    static func == (lhs: DeckPalette, rhs: DeckPalette) -> Bool { lhs.symbol == rhs.symbol && lhs.name == rhs.name }
}
