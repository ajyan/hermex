import Foundation
import UserNotifications
import Observation
import OSLog

/// The network surface the Daily Deck needs. File reads are session-scoped on the
/// server, so the deck owns one session per day in the brief's workspace. Filing goes
/// through the server's filer when it has one, else one message in a fresh session.
protocol DailyDeckDataClient: Sendable {
    func workspacePaths() async throws -> [String]
    func createSession(workspace: String) async throws -> String
    func renameSession(id: String, title: String) async throws
    func entryNames(sessionID: String, path: String) async throws -> [String]
    func fileContent(sessionID: String, path: String) async throws -> String
    func startChat(sessionID: String, message: String, workspace: String) async throws
    /// Files the answers on the server without the model; nil when the server has no filer.
    func fileBrief(_ request: BriefFileRequest) async throws -> BriefFileResponse?
    /// A file's bytes (the week's photo); a missing file throws a 404 `APIError`.
    func rawFile(sessionID: String, path: String) async throws -> Data
    func uploadWeekPhoto(weekEnding: String, jpeg: Data) async throws
    /// A Tell a story telling heard back: transcript and at most one observation.
    func listenToStory(audio: Data, date: String, technique: String?, question: String?) async throws -> StoryListen
    /// Keeps a telling's video on the Mac, or takes it off.
    func keepStory(date: String, video: Data) async throws
    func unkeepStory(date: String) async throws
    /// A Looking back card's photo by its Takeout id.
    func photoData(id: String) async throws -> Data
    /// "Not this one": hides a photo for good, or undoes that.
    func setPhotoHidden(id: String, _ hide: Bool) async throws
    func deleteWeekPhoto(weekEnding: String) async throws
    /// Drafts the Sunday review's intention from its answers so far; an empty draft when the model can't.
    func draftIntention(date: String, answers: DeckAnswersPayload) async throws -> WeekIntentionDraft
    /// The Brain pages an answer touches. Read-only.
    func connections(text: String, date: String) async throws -> [BrainRef]
    /// The Goals server's today, sent as `as_of` with a week confirm, and whether it has pages about her paused.
    func goalsToday() async throws -> (day: String, isHerPaused: Bool)
    /// Confirms a goal's commitments for a week (`POST /api/goals/week`).
    func confirmWeek(_ request: GoalWeekRequest) async throws
}

extension DailyDeckDataClient {
    /// Servers and test doubles without the stories route: the telling simply isn't heard back.
    func listenToStory(audio: Data, date: String, technique: String?, question: String?) async throws -> StoryListen {
        throw APIError.http(statusCode: 404, body: nil)
    }

    func keepStory(date: String, video: Data) async throws { throw APIError.http(statusCode: 404, body: nil) }
    func unkeepStory(date: String) async throws { throw APIError.http(statusCode: 404, body: nil) }
    func photoData(id: String) async throws -> Data { throw APIError.http(statusCode: 404, body: nil) }
    func setPhotoHidden(id: String, _ hide: Bool) async throws { throw APIError.http(statusCode: 404, body: nil) }
    func connections(text: String, date: String) async throws -> [BrainRef] { throw APIError.http(statusCode: 404, body: nil) }
}

enum DailyDeckState: Equatable {
    case idle
    case loading
    /// No workspace chosen yet and the server has several: the user picks one.
    case needsWorkspace([String])
    /// The workspace has no deck for that day (the brief has not run, or was skipped).
    case noDeck
    /// A deck is on screen: to answer, or to reread and edit once filed (`isFiled`).
    case ready
    case failed(String)
}

enum DailyDeckFilingState: Equatable {
    case idle
    case filing
    case failed(String)
}

/// Where a successful filing leaves the user.
enum DailyDeckFilingResult: Equatable {
    /// The server filed everything; the deck shows it as filed.
    case filed
    /// A session is working on the filing (the whole of it, or the follow-ups): open it.
    case openSession(String)
}

/// What the server's filer reported, shown quietly on the close card.
struct DailyDeckFiledNote: Equatable {
    var summary: String?
    /// Steps that failed, as "step: error".
    var failures: [String] = []
}

@MainActor
@Observable
final class DailyDeckViewModel {
    private(set) var state: DailyDeckState = .idle
    private(set) var deck: DailyDeck?
    /// What each swipe shows; set with the deck.
    private(set) var pages: [DeckPage] = []
    /// What he's answered, kept here as he types; `store` gets it `draftDelay` after the last change
    /// (`saveDraft()` writes it at once).
    /// A Tell a story card's telling being heard back (`listen(to:for:)`), by "<date>/<card id>": the story
    /// card's id is the same every day.
    private(set) var storyListening: [String: StoryListenPhase] = [:]
    /// The server answered 404 to a listen: it has no stories route, so nothing offers to hear a telling back.
    private(set) var storyListenUnavailable = false
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "HermesMobile", category: "DailyDeck")
    /// The Sunday pick's upload or removal, by "<deck date>/<card id>" (every Sunday's card has the same id).
    private(set) var storyKeeping: [String: StoryKeepPhase] = [:]
    /// The keep or unkeep in flight per key; only the newest may write.
    @ObservationIgnored private var storyKeepTokens: [String: UUID] = [:]
    /// The listen in flight per key; a newer one (a retake) replaces it, and only the newest may write.
    @ObservationIgnored private var storyListens: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    private(set) var answers: [String: DeckAnswer] = [:] {
        didSet { syncVisibility() }
    }
    /// The card being written in the sheet, as it stood when the sheet opened: its words and its
    /// pip stay that way until the sheet closes, so the answer lands once, in view.
    private(set) var writingHold: DeckWritingHold?
    /// The newest answer to land (a writing sheet closed with new words): the success haptic
    /// counts these, and the card's seal pops for the one that just landed.
    private(set) var landing = DeckLanding()
    /// The Brain pages each written answer touches, by card id, and when they were found.
    private(set) var connections: [String: DeckConnections] = [:]
    /// The lookup in flight per card; a newer answer's replaces it.
    @ObservationIgnored private var connectionLookups: [String: Task<Void, Never>] = [:]
    /// The server answered 404 for the connects route: it has none, so no landing asks again.
    @ObservationIgnored private var connectionsUnavailable = false
    /// What decides which pages show, apart from `answers`, so typing an answer never redraws the stack.
    private(set) var visibility = DeckVisibility()
    private(set) var filing: DailyDeckFilingState = .idle
    /// Filings the server's filer took, counted as each one lands: the close card's success haptic plays from
    /// it (DESIGN.md § Motion, Haptics), never from the tap, and not when the filing was only handed to the
    /// agent as a message.
    private(set) var landedFilings = 0
    /// One-time entrances already played on the deck on screen (the close's ring and its lit mark), so a card
    /// that comes back shows them as they ended. Read only as a card is built, so it is not observed.
    @ObservationIgnored private var playedEntrances: Set<String> = []
    private(set) var sessionID: String?
    /// The deck on screen is this device's saved copy, shown because the server couldn't be reached.
    private(set) var isOfflineCopy = false
    /// The deck on screen is this device's copy, shown while the server's is read: filing waits for that read.
    private(set) var isAwaitingLiveRead = false
    private(set) var workspace: String?
    /// What was last filed for the deck on screen; nil until it is filed.
    private(set) var filedAnswers: [String: DeckAnswer]?
    /// How the deck was read, filed beside the answers for the style learner (`DeckSignals`).
    private(set) var signals = DeckSignals()
    private var filedSignals = DeckSignals()
    @ObservationIgnored private var usageTracker = DeckUsageTracker()
    /// The deck's views on screen (the deck, its open card) and the scene's state: the clock runs only when both say so.
    @ObservationIgnored private var screensShowing = 0
    @ObservationIgnored private var sceneActive = true
    /// The server filer's report from this screen's last filing; nil after a chat filing.
    private(set) var filedNote: DailyDeckFiledNote?
    /// Days with a deck in `briefs/`, newest first.
    private(set) var availableDates: [String] = []
    /// Days whose deck has been filed.
    private(set) var filedDates: Set<String> = []
    /// Weekly and monthly review decks in `briefs/`, newest first.
    private(set) var reviews: [DeckReview] = []
    /// The page on screen.
    var index = 0

    let server: URL
    /// The user's today: its deck opens first. Rolls forward in `refreshDay()`.
    private(set) var today: String
    /// The day of the deck on screen.
    private(set) var date: String
    /// "morning" for the Daily Brief; "weekly" or "monthly" for a review deck.
    private(set) var kind = "morning"

    var isReview: Bool { kind != "morning" }

    /// The v2 and later weekly review, which seals the week into its record and whose close card
    /// reads "Seal the week"; v1 weekly decks and the other kinds keep the filing copy.
    var isSealedWeekly: Bool { kind == "weekly" && (deck?.version ?? 0) >= 2 }

    var title: String {
        switch kind {
        case "weekly": "Weekly Review"
        case "monthly": "Monthly Review"
        default: "Daily Brief"
        }
    }
    private let client: any DailyDeckDataClient
    private let store: DailyDeckStore
    /// The feedback API, for Undo on the What changed card; nil leaves the card read-only.
    private let feedback: (any FeedbackDataClient)?
    /// The Mandarin card's live API (instant feedback, recall); nil keeps the card's steps local.
    private let mandarin: (any MandarinPracticeClient)?
    /// Each day's Mandarin practice, kept while this screen lives so a sheet and the card share it.
    @ObservationIgnored private var mandarinPractices: [String: MandarinPractice] = [:]
    /// Hulcher's proposals on the Sunday training card: Use and Not now go to the Body API.
    let training: WeekTrainingModel
    /// Starts a chat with these words, from a card that asks Atlas (the money card's rows); nil does nothing.
    @ObservationIgnored var askAtlas: ((String) -> Void)?
    /// Opens a session in the chat, for a card that starts its own (the photo card's Tell Atlas more).
    @ObservationIgnored var openSession: ((String) -> Void)?
    private let now: () -> Date
    /// How long after the last change an answer is written to `store`.
    private let draftDelay: Duration

    init(server: URL, client: any DailyDeckDataClient, store: DailyDeckStore = DailyDeckStore(),
         feedback: (any FeedbackDataClient)? = nil, mandarin: (any MandarinPracticeClient)? = nil,
         body: (any BodyDataClient)? = nil, now: @escaping () -> Date = Date.init,
         draftDelay: Duration = .milliseconds(500)) {
        self.training = WeekTrainingModel(client: body)
        self.server = server
        self.client = client
        self.store = store
        self.feedback = feedback
        self.mandarin = mandarin
        self.now = now
        self.draftDelay = draftDelay
        let today = DailyDeckPaths.day(now())
        self.today = today
        self.date = today
    }

    convenience init(server: URL) {
        let apiClient = APIClient(baseURL: server)
        self.init(server: server, client: APIClientDailyDeckAdapter(apiClient: apiClient),
                  feedback: APIClientFeedbackAdapter(apiClient: apiClient),
                  mandarin: APIClientMandarinAdapter(apiClient: apiClient),
                  body: APIClientBodyAdapter(apiClient: apiClient))
    }

    /// The Mandarin card's practice for the deck on screen; the same object until the card changes.
    func mandarinPractice(for card: DeckCard) -> MandarinPractice {
        let key = "\(date)|\(card.question ?? "")"
        if let practice = mandarinPractices[key] { return practice }
        let practice = MandarinPractice(card: card, date: date, server: server, client: mandarin)
        mandarinPractices[key] = practice
        return practice
    }

    /// A fresh look back over the sealed weeks of this deck's workspace, reading through the deck's
    /// session so its photos share the cover's cache entries; nil until there is a session.
    func makeWeeksModel() -> WeeksModel? {
        sessionID.map { WeeksModel(server: server, client: client, sessionID: $0) }
    }

    var cards: [DeckCard] { deck?.cards ?? [] }

    /// The day's variant card (written two ways), whose faces the close card offers to pick between.
    var variantCard: DeckCard? { cards.first { $0.variant != nil } }

    /// Cards answered (the headline and close cards never count, nor feedback alone, nor what the pause hides).
    var answeredCount: Int {
        let hidden = herCards
        return cards.filter { !hidden.contains($0.id) && answers[$0.id]?.isAnswer(for: $0) == true }.count
    }

    /// Pages about her are paused, so the deck leaves its own out. Words already on them wait in the draft until he
    /// resumes: filing sends only what the server has of them (`toSend`, `markFiled`).
    private(set) var isHerPaused = false
    /// The server knows whether they are, so the decks it serves follow his choice.
    var isHerPauseHeard = true
    /// The Mac serves decks without what is about her.
    var isHerPauseServed = false
    /// The deck on screen is one of those.
    private(set) var isDeckWithoutHer = false
    /// Its habit card may set reminders: none may be about her.
    var setsHabitReminders: Bool { !isHerPaused || isDeckWithoutHer }

    /// While paused the card can be gone, or have nothing to show, so its reminders are set from here.
    func setPausedReminders(center: any HabitReminderCenter = UNUserNotificationCenter.current()) async {
        guard isHerPaused, isDeckWithoutHer, state == .ready, kind == "morning", date == DailyDeckPaths.day(now()) else { return }
        guard let card = cards.first(where: { $0.type == .habits }) else { return await HabitReminders.clear(center) }
        await HabitReminders.refresh(card: card, answer: answer(for: card), deckDate: date, now: now(), center: center)
    }

    /// Changes when they have to be set again.
    var pausedReminders: String {
        guard isHerPaused, isDeckWithoutHer else { return "" }
        return ([date, kind] + cards.filter { $0.type == .habits }.flatMap(\.habits).map(\.id)).joined(separator: "|")
    }

    /// The cards of this deck the pause hides.
    private var herCards: Set<String> {
        guard isHerPaused else { return [] }
        let hidesWeek = cards.contains { $0.type == .section && $0.isAboutHer }
        return Set(cards.filter {
            $0.isAboutHer || (hidesWeek && $0.weekVariant != nil)
                // Every habit on it was about her.
                || ($0.type == .habits && $0.habits.isEmpty && $0.question?.isBlank != false)
        }.map(\.id))
    }

    /// The answers that may leave the phone: of a hidden card, only the one already filed, since the server would take
    /// none for one he took out.
    private var toSend: [String: DeckAnswer] {
        herCards.reduce(into: answers) { $0[$1] = filedAnswers?[$1] }
    }

    private var signalsToSend: DeckSignals {
        herCards.reduce(into: signals) {
            ($0.style[$1], $0.usage[$1]) = (filedSignals.style[$1], filedSignals.usage[$1])
            if $0.pick?.card == $1 { $0.pick = filedSignals.pick }
        }
    }
    /// The deck on screen may be the one without her cards, though he has resumed: filing it would tell the Mac he
    /// took those answers out, so `file` reads it again first.
    @ObservationIgnored private var mayLackHerCards = false
    /// So may this phone's copy, when it holds an answer for a card that isn't in it.
    private var lacksHerCards: Bool {
        let shown = Set(cards.map(\.id))
        return mayLackHerCards || (isOfflineCopy && !isHerPaused && (filedAnswers ?? [:]).keys.contains { !shown.contains($0) })
    }

    /// The Mac has his choice, and may have written the deck anew.
    func herPauseWasHeard() async {
        mayLackHerCards = !isHerPaused
        await reload()
    }

    func pauseHer(_ isPaused: Bool) {
        guard isPaused != isHerPaused else { return }
        mayLackHerCards = !isPaused
        if isPaused {
            saveDraft()
            store.holdDrafts(for: server)
        }
        // The card on screen stays, or the one after it takes its place.
        isDeckWithoutHer = false
        let onScreen = currentPage?.id, ahead = Set(visiblePages.prefix(index).map(\.id))
        isHerPaused = isPaused
        let visible = visiblePages
        index = visible.firstIndex { $0.id == onScreen }
            ?? min(visible.filter { ahead.contains($0.id) }.count, max(0, visible.count - 1))
    }

    /// What the deck shows: every page but cards marked "Not for Me". `index` counts these.
    var visiblePages: [DeckPage] {
        let visibility = visibility
        let hidden = herCards
        return pages.filter { page in
            guard case .card(let card) = page else { return true }
            if hidden.contains(card.id) { return false }
            if Self.isHiddenWeekCard(card, shownVariant: visibility.weekVariant) { return false }
            return !visibility.dismissed.contains(card.id)
        }
    }

    /// The cards marked "Not for Me" and the week divider's question, read from `answers`.
    struct DeckVisibility: Equatable {
        var dismissed: Set<String> = []
        /// `shownWeekVariant`: nil when the deck has no divider.
        var weekVariant: Int?
    }

    /// Updates `visibility` only when it changes, so its readers redraw only then.
    private func syncVisibility() {
        let next = DeckVisibility(dismissed: Set(answers.compactMap { $0.value.feedback?.dismissesCard == true ? $0.key : nil }),
                                  weekVariant: Self.shownWeekVariant(cards: cards, answers: answers))
        if next != visibility { visibility = next }
    }

    /// Which of the week's drafted questions is on the divider: its place among the question and
    /// the alternatives, 0 when the deck has no divider.
    var weekVariant: Int { visibility.weekVariant ?? 0 }

    /// The variant the deck's week divider shows, given the deck's answers (filed or unsent): the
    /// divider's answered question's place among its question and alternatives, 0 when it names
    /// none of them. Nil when the deck has no divider. Rate earlier cards reads it too, so only
    /// the sources he could see are asked about.
    nonisolated static func shownWeekVariant(cards: [DeckCard], answers: [String: DeckAnswer]) -> Int? {
        guard let section = cards.first(where: { $0.type == .section }) else { return nil }
        guard let shown = answers[section.id]?.question ?? section.question else { return 0 }
        return questionOptions(for: section).firstIndex(of: shown) ?? 0
    }

    /// The divider's lines for the question on screen. The vault's second line ("Day 3 · 2 answers
    /// so far", or "No sources fit today") is about the deck's original question, so after "New
    /// question" it becomes the day alone, or "No sources fit today" when the shown question has
    /// no source cards; back on the original it is the vault's again.
    func sectionLines(for card: DeckCard) -> [String] {
        let variant = weekVariant
        let hasSources = cards.contains { $0.type != .section && $0.weekVariant == variant }
        return Self.sectionLines(card.lines, variant: variant, hasSources: hasSources, date: deck?.date ?? date)
    }

    nonisolated static func sectionLines(_ lines: [String], variant: Int, hasSources: Bool, date: String) -> [String] {
        guard variant != 0, lines.count > 1 else { return lines }
        var out = lines
        if !hasSources {
            out[1] = "No sources fit today"
        } else if lines[1].hasPrefix("Day "), let day = lines[1].components(separatedBy: " · ").first {
            out[1] = day
        } else if let day = weekDay(date) {
            out[1] = "Day \(day)"  // the vault's "No sources fit today" carries no day: count it from the date
        } else {
            out.remove(at: 1)
        }
        return out
    }

    /// The day of the week of `2026-10-28`, Monday as 1, as the vault counts it.
    nonisolated private static func weekDay(_ day: String) -> Int? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        let calendar = Calendar(identifier: .gregorian)
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return nil }
        return (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }

    /// A week source card for a question the divider isn't showing. The divider carries a variant
    /// too but always stays, and with no divider (`shownVariant` nil) every week card shows.
    nonisolated static func isHiddenWeekCard(_ card: DeckCard, shownVariant: Int?) -> Bool {
        guard let shownVariant, card.type != .section, let variant = card.weekVariant else { return false }
        return variant != shownVariant
    }

    var currentPage: DeckPage? {
        let visible = visiblePages
        return visible.indices.contains(index) ? visible[index] : nil
    }

    /// The card on screen, for usage timing: a follow-ups page counts for its first card. Nil off the deck.
    var currentCardID: String? {
        switch currentPage {
        case .card(let card): card.id
        case .followUps(let cards): cards.first?.id
        case nil: nil
        }
    }

    /// Cards on this deck marked "Not for Me".
    var skippedCount: Int { cards.filter { visibility.dismissed.contains($0.id) }.count }

    /// Counts the cover photo's successful uploads; the photo view reloads when it changes.
    private(set) var weekPhotoVersion = 0
    private(set) var isUploadingWeekPhoto = false
    /// Why the last upload failed; the cover shows it under the photo, which keeps its previous image.
    private(set) var weekPhotoError: String?

    /// The last card marked "Not for Me" and its answer before that, for Undo.
    private(set) var lastDismissal: (card: DeckCard, previous: DeckAnswer?)?

    func answer(for card: DeckCard) -> DeckAnswer? { answers[card.id] }

    /// For a sealed weekly: whether the week's record exists, as listed when the deck opened or as the
    /// server confirmed by sealing it here. The server saves the answers before its filer runs, so
    /// answers alone can be a seal that failed.
    private(set) var hasWeekRecord = false

    /// Filed, or for a sealed weekly sealed: answers on file and, for a seal, the week's record.
    var isFiled: Bool { filedAnswers != nil && (!isSealedWeekly || hasWeekRecord) }

    /// Today's morning brief is on screen and filed: the Daily Brief notifications stop for today.
    var isTodayFiled: Bool { state == .ready && !isReview && date == today && isFiled }

    /// Today's morning brief has an answer in it: the reminder that it is waiting has nothing left to say.
    var isTodayStarted: Bool { state == .ready && !isReview && date == today && answeredCount > 0 }

    /// Whether the answers differ from what was filed (always true before the first filing).
    var hasChanges: Bool {
        guard isFiled, let filedAnswers else { return true }
        // What the pause hides isn't his to file now.
        return meaningful(toSend) != meaningful(filedAnswers) || Self.decided(signalsToSend) != Self.decided(filedSignals)
    }

    /// The signals the user chose (chips, pick, undo): reading a filed deck again changes its usage, not this.
    private static func decided(_ signals: DeckSignals) -> DeckSignals {
        var decided = signals
        decided.usage = [:]
        return decided
    }

    private func meaningful(_ answers: [String: DeckAnswer]) -> [String: DeckAnswer] {
        Dictionary(uniqueKeysWithValues: cards.compactMap { card in
            guard var answer = answers[card.id], answer.isMeaningful(for: card) else { return nil }
            answer.text = answer.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (card.id, answer)
        })
    }

    // MARK: What changed

    /// Feedback entries undone from a What changed card on this screen. Entry ids are the
    /// server's, so an undone row stays undone on any deck that lists it.
    private(set) var undoneChanges: Set<String> = []
    /// Each row's last Undo failure: the server's reason on a 409 ("The vault has uncommitted edits…").
    private(set) var changeErrors: [String: String] = [:]
    /// A row's note that isn't a failure: "Already undone" when a stale card's Undo finds the
    /// entry undone elsewhere.
    private(set) var changeNotices: [String: String] = [:]
    /// The row whose Undo is in flight. One at a time.
    private(set) var undoingChangeID: String?

    /// The row's state, with an Undo from this screen applied.
    func changeState(_ row: DeckChangeRow) -> DeckChangeRow.State {
        undoneChanges.contains(row.id) ? .reverted : row.state
    }

    /// Whether the row offers Undo: the server marked it undoable and it isn't undone yet.
    func canUndo(_ row: DeckChangeRow) -> Bool {
        feedback != nil && row.undoable == true && changeState(row) != .reverted
    }

    /// Posts the row's `undo` decision. The row shows Undone only once the server says so,
    /// including a 409 that finds it undone already (a stale card); a failure stays under the row.
    func undoChange(_ row: DeckChangeRow) async {
        guard let feedback, canUndo(row), undoingChangeID == nil else { return }
        undoingChangeID = row.id
        changeErrors[row.id] = nil
        defer { undoingChangeID = nil }
        do {
            _ = try await feedback.decide(id: row.id, .undo)
            undoneChanges.insert(row.id)
        } catch let conflict as APIError where FeedbackInboxViewModel.conflictStatus(conflict) == .reverted {
            undoneChanges.insert(row.id)
            changeNotices[row.id] = "Already undone"
        } catch let conflict as APIError where FeedbackInboxViewModel.isConflict(conflict) {
            changeErrors[row.id] = conflict.serverMessage ?? "This changed on the server. Check Feedback."
        } catch {
            guard !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            changeErrors[row.id] = "Couldn't undo that. Try again."
        }
    }

    // MARK: Loading

    /// When the deck on screen was last read from the server; nil before that, and for an offline copy.
    @ObservationIgnored private var lastRead: Date?
    /// The deck and answers files behind the deck on screen, so a revalidation that finds them unchanged
    /// leaves the screen alone.
    @ObservationIgnored private var shownFiles: (deck: String, answers: String?)?
    /// How long a deck on screen is trusted before the screen appearing reads it again.
    nonisolated static let revalidateAfter: TimeInterval = 5 * 60

    /// The screen appeared: the first time, coming back from a page pushed over it, or the app coming
    /// back. The first appear loads; later ones keep the deck, its page and its cards as they are,
    /// move to a new day's brief, and read the deck again in place once it is `revalidateAfter` old.
    func appeared() async {
        guard state == .ready else { return await load() }
        if await refreshDay() { return }
        guard filing != .filing, lastRead.map({ now().timeIntervalSince($0) >= Self.revalidateAfter }) ?? true else { return }
        await read(inPlace: true)
    }

    /// The screen's first frame: this device's copy of the deck, when it kept one, so an open with something
    /// saved never shows the placeholder (DESIGN.md § States, Loading). Call it before the first `appeared()`,
    /// which then reads the deck again in place. Does nothing once anything has loaded.
    func showKeptCopy() {
        guard state == .idle else { return }
        _ = openDeviceCopy(offline: false)
    }

    /// Whether `name`'s one-time entrance has played on the deck on screen.
    func hasPlayedEntrance(_ name: String) -> Bool { playedEntrances.contains(entranceKey(name)) }

    /// Records `name`'s entrance as played, so the card coming back doesn't play it again.
    func playedEntrance(_ name: String) { playedEntrances.insert(entranceKey(name)) }

    private func entranceKey(_ name: String) -> String { "\(date)|\(kind)|\(name)" }

    /// Finds the brief's folder, then opens the deck for `date` (today on first load). A deck this device
    /// kept (today's brief, once read) shows at once and is read again in place; any other shows the placeholder.
    func load() async {
        if openDeviceCopy(offline: false) {
            await read(inPlace: true)
        } else {
            await read(inPlace: false)
        }
    }

    /// Reload from the menu: reads everything again, the journal, sleep and spending too.
    func reload() async {
        savePlace()
        clearReadCaches()
        await load()
    }

    /// Reads the deck for `date`. A load shows the placeholder and falls back to the offline copy; `inPlace`
    /// keeps what's on screen while it reads, and on any failure (a device copy still waiting on this read
    /// becomes the offline copy).
    private func read(inPlace: Bool) async {
        saveDraft()
        if !inPlace {
            state = .loading
            isOfflineCopy = false
            isAwaitingLiveRead = false
        }
        let (date, kind) = (date, kind)
        let wasHeard = isHerPauseHeard, paused = isHerPaused, wasServed = isHerPauseServed
        do {
            guard let workspace = try await resolveWorkspace() else {
                isAwaitingLiveRead = false
                return
            }
            self.workspace = workspace
            let (sessionID, names) = try await sessionAndBriefs(workspace: workspace)
            self.sessionID = sessionID
            availableDates = Self.deckDates(in: names ?? [], kind: "morning")
            filedDates = Self.filedDates(in: names ?? [], kind: "morning")
            reviews = DeckReview.all(in: names ?? [])
            let opened = try await readDeck(names: names ?? [], sessionID: sessionID, date: date, kind: kind)
            // Another deck was opened while this one was read: it owns the screen.
            guard date == self.date, kind == self.kind else { return }
            // Read while the server still had the pause, it lacks them yet.
            if wasHeard, isHerPauseHeard, paused == isHerPaused { mayLackHerCards = false }
            isDeckWithoutHer = wasServed && isHerPauseServed && paused && isHerPaused
            if inPlace, isOfflineCopy == false, let opened, let shownFiles,
               shownFiles.deck == opened.deck, shownFiles.answers == opened.answers {
                lastRead = now()
            } else {
                open(opened, inPlace: inPlace)
            }
            await loadDiagrams(sessionID: sessionID)
        } catch is CancellationError {
            // A newer load owns the state.
        } catch {
            if inPlace {
                if isAwaitingLiveRead, date == self.date, kind == self.kind {
                    isAwaitingLiveRead = false
                    // "Offline copy" only when the server couldn't be reached; any other failure leaves the
                    // copy up unlabelled, as a failed revalidation does.
                    isOfflineCopy = Self.isUnreachable(error)
                }
                return
            }
            if !openDeviceCopy(offline: true) { state = .failed(error.localizedDescription) }
        }
    }

    /// Whether a read failed because the server couldn't be reached, not because it answered with an error.
    static func isUnreachable(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
                .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed, .secureConnectionFailed].contains(code)
    }

    /// Shows this device's copy of the deck asked for, when it has one (today's morning brief, once it has been
    /// read): the cards, the filed answers and any unsent ones. `offline` when the server couldn't be reached;
    /// otherwise it stands in while the server's deck is read, and File It waits for that read. It stands in
    /// only once a workspace is chosen, so changing the workspace never opens the last one's brief first.
    private func openDeviceCopy(offline: Bool) -> Bool {
        guard offline || store.workspace(for: server) != nil,
              let copy = store.deckCopy(for: server, date: date, kind: kind),
              let decoded = try? DailyDeck.decode(copy.deck)
        else { return false }
        filedAnswers = copy.answers.map(DeckAnswersFile.decodeAnswers)
        filedSignals = copy.answers.map(DeckAnswersFile.decodeSignals) ?? DeckSignals()
        filedNote = nil
        hasWeekRecord = false
        shownFiles = nil
        lastRead = nil
        isDeckWithoutHer = false
        show(decoded, inPlace: false)
        isOfflineCopy = offline
        isAwaitingLiveRead = !offline
        return true
    }

    /// Puts a decoded deck on screen with this device's unsent answers over the filed ones. `inPlace`
    /// (the same deck read again) stays on the page that was showing and keeps the intention draft.
    private func show(_ decoded: DailyDeck, inPlace: Bool) {
        saveDraft()
        let anchor = inPlace ? currentPage?.id : nil
        deck = decoded
        pages = DeckPage.pages(for: decoded.cards)
        let draft = store.answers(for: server, date: date, kind: kind)
        answers = draft.isEmpty ? (filedAnswers ?? [:]) : draft
        let drafted = store.signals(for: server, date: date, kind: kind)
        signals = drafted.isEmpty ? filedSignals : drafted
        if let anchor, let position = visiblePages.firstIndex(where: { $0.id == anchor }) {
            index = position
        } else if !inPlace, index == 0, !isFiled, let place = store.place(for: server, date: date, kind: kind),
                  let position = visiblePages.firstIndex(where: { $0.id == place }) {
            index = position  // back where he left it; a filed deck opens from the top to be reread
        } else {
            index = min(index, max(visiblePages.count - 1, 0))
        }
        if !inPlace {
            lastDismissal = nil
            resetIntention()
            // Card ids repeat from day to day, so nothing held or found for one deck may show on another.
            forgetLandings()
        }
        state = .ready
    }

    /// Rolls `today` forward when the app comes back on a new day. A screen left on the old
    /// today's brief moves to the new one; a past day or review the user opened stays. Returns
    /// whether it loaded the new day's brief.
    @discardableResult
    func refreshDay() async -> Bool {
        let day = DailyDeckPaths.day(now())
        guard day != today else { return false }
        let wasOnToday = date == today && kind == "morning"
        today = day
        clearReadCaches()  // a new day can bring a new journal month and another night's sleep
        guard wasOnToday else { return false }
        savePlace()
        saveDraft()
        showCard(nil)
        date = day
        index = 0
        await load()
        return true
    }

    /// Opens another deck: a past day's brief to reread or edit, or a review.
    func show(date: String, kind: String = "morning") async {
        if date != self.date || kind != self.kind || state != .ready {
            savePlace()
            saveDraft()
            showCard(nil)  // the card leaving keeps its time on the deck it belongs to
            self.date = date
            self.kind = kind
            index = 0
            weekPhotoError = nil
            await load()
        }
    }

    /// Reads this morning's brief onto the device ahead of the first open, so it opens from its copy at once.
    /// Quiet: nothing without a chosen workspace and a session to read through, nothing when the copy is
    /// already here, and a failure leaves the open to read it as before.
    static func prefetchToday(server: URL, client: any DailyDeckDataClient, store: DailyDeckStore = DailyDeckStore(),
                              now: Date = Date()) async {
        let day = DailyDeckPaths.day(now)
        guard let workspace = store.workspace(for: server), let session = store.latestSession(for: server)?.id,
              store.deckCopy(for: server, date: day, kind: "morning") == nil,
              let names = try? await client.entryNames(sessionID: session, path: DailyDeckPaths.directory),
              names.contains("\(day).morning.json"), !names.contains("\(day).morning.answers.json"),
              let content = try? await client.fileContent(sessionID: session, path: DailyDeckPaths.deck(date: day, kind: "morning")),
              (try? DailyDeck.decode(content)) != nil,
              !Task.isCancelled, store.workspace(for: server) == workspace,
              // Opened, and maybe filed, while this read was on its way: that copy is the newer one.
              store.deckCopy(for: server, date: day, kind: "morning") == nil
        else { return }
        store.setDeckCopy(DailyDeckStore.SavedDeck(date: day, kind: "morning", deck: content), for: server)
    }

    /// A deck as read from the server: its file, its decode, the filed answers file when there is
    /// one, and whether a sealed weekly's record exists.
    private struct ReadDeck {
        let deck: String
        let decoded: DailyDeck
        let answers: String?
        let hasWeekRecord: Bool
    }

    /// Reads the deck and, when it was filed, the filed answers, both at once; nil when the day has
    /// no deck. Changes nothing on screen.
    private func readDeck(names: [String], sessionID: String, date: String, kind: String) async throws -> ReadDeck? {
        guard names.contains(fileName(DailyDeckPaths.deck(date: date, kind: kind))) else { return nil }
        let client = client
        let filed = names.contains(fileName(DailyDeckPaths.answers(date: date, kind: kind)))
        async let deckFile = client.fileContent(sessionID: sessionID, path: DailyDeckPaths.deck(date: date, kind: kind))
        async let answersFile = Self.fileContent(filed ? DailyDeckPaths.answers(date: date, kind: kind) : nil,
                                                 sessionID: sessionID, client: client)
        let content = try await deckFile
        let decoded = try DailyDeck.decode(content)
        let answers = try await answersFile
        var hasWeekRecord = false
        if answers != nil, kind == "weekly", (decoded.version ?? 0) >= 2 {
            // An unreadable folder reads as unsealed: sealing again replaces the week whole.
            let records = try? await client.entryNames(sessionID: sessionID, path: WeeksModel.directory)
            hasWeekRecord = records?.contains(fileName(WeeksModel.recordPath(date))) ?? false
        }
        return ReadDeck(deck: content, decoded: decoded, answers: answers, hasWeekRecord: hasWeekRecord)
    }

    /// The file at `path`, or nil without a path.
    nonisolated private static func fileContent(_ path: String?, sessionID: String,
                                                client: any DailyDeckDataClient) async throws -> String? {
        guard let path else { return nil }
        return try await client.fileContent(sessionID: sessionID, path: path)
    }

    /// Puts a deck read from the server on screen, or `.noDeck` when there was none. Unsent edits on
    /// this device win over the filed copy, so leaving mid-edit loses nothing.
    private func open(_ read: ReadDeck?, inPlace: Bool) {
        isOfflineCopy = false
        isAwaitingLiveRead = false
        lastRead = now()
        guard let read else {
            deck = nil
            pages = []
            filedAnswers = nil
            signals = DeckSignals()
            filedSignals = DeckSignals()
            filedNote = nil
            hasWeekRecord = false
            shownFiles = nil
            state = .noDeck
            return
        }
        filedAnswers = read.answers.map(DeckAnswersFile.decodeAnswers)
        filedSignals = read.answers.map(DeckAnswersFile.decodeSignals) ?? DeckSignals()
        if !inPlace { filedNote = nil }
        hasWeekRecord = read.hasWeekRecord
        shownFiles = (read.deck, read.answers)
        // Today's brief is the one worth rereading without the server.
        if date == today, kind == "morning" {
            store.setDeckCopy(DailyDeckStore.SavedDeck(date: date, kind: kind, deck: read.deck, answers: read.answers), for: server)
        }
        show(read.decoded, inPlace: inPlace)
    }

    // MARK: Diagrams

    /// The vault's diagram index; empty until loaded, and when the vault has none.
    private(set) var diagrams: BriefDiagramIndex = .empty
    private var hasDiagramIndex = false
    private var diagramFragments: [String: String] = [:]

    /// The interactive diagram for a technical card, when the vault has one.
    func diagram(for card: DeckCard) -> BriefDiagramIndex.Entry? { diagrams.diagram(for: card) }
    func diagrams(for card: DeckCard) -> [BriefDiagramIndex.Entry] { diagrams.diagrams(for: card) }

    /// Reads the index once per screen, after the first deck is up. A missing index means no Diagram
    /// chips; a failed read leaves none for now and tries again on the next load.
    private func loadDiagrams(sessionID: String) async {
        guard !hasDiagramIndex,
              let content = try? await client.fileContent(sessionID: sessionID, path: BriefDiagramIndex.path)
        else { return }
        diagrams = BriefDiagramIndex.decode(content)
        hasDiagramIndex = true
    }

    /// A diagram's `atlas-ui` fragment, read from the vault once per screen.
    func diagramFragment(_ entry: BriefDiagramIndex.Entry) async throws -> String {
        if let cached = diagramFragments[entry.topic] { return cached }
        guard let sessionID else { throw CancellationError() }
        let fragment = try await client.fileContent(sessionID: sessionID, path: entry.fragmentPath)
        diagramFragments[entry.topic] = fragment
        return fragment
    }

    /// Days with `<date>.<kind>.answers.json`, the file the agent saves when a deck is filed.
    nonisolated static func filedDates(in names: [String], kind: String) -> Set<String> {
        let suffix = ".\(kind).answers.json"
        return Set(names.filter { $0.hasSuffix(suffix) }.map { String($0.dropLast(suffix.count)) })
    }

    /// `2026-10-05` from `2026-10-05.morning.json`, newest first.
    nonisolated static func deckDates(in names: [String], kind: String) -> [String] {
        let suffix = ".\(kind).json"
        return names.filter { $0.hasSuffix(suffix) }.map { String($0.dropLast(suffix.count)) }.sorted(by: >)
    }

    func chooseWorkspace(_ path: String) async {
        store.setWorkspace(path, for: server)
        await load()
    }

    /// Clears the chosen workspace so the next load asks again.
    func resetWorkspace() async {
        store.setWorkspace(nil, for: server)
        workspace = nil
        await load()
    }

    /// The stored workspace, or the server's only one. Sets `.needsWorkspace` and
    /// returns nil when the user has to choose.
    private func resolveWorkspace() async throws -> String? {
        if let stored = store.workspace(for: server) { return stored }
        let paths = try await client.workspacePaths()
        if paths.count == 1, let only = paths.first {
            store.setWorkspace(only, for: server)
            return only
        }
        state = .needsWorkspace(paths)
        return nil
    }

    /// A session to read `briefs/` through and the names in it (nil when the folder is missing). The
    /// server's file routes all need a session, so the stored one is reused day after day; a new one is
    /// made only when there is none, or the server lost it or made it under another profile (replaced once).
    private func sessionAndBriefs(workspace: String) async throws -> (String, [String]?) {
        if let stored = store.session(for: server, date: today) {
            do {
                return (stored, try await briefNames(sessionID: stored))
            } catch let error as APIError where error.isUnusableSession {
                // Fall through to a fresh session.
            }
        }
        let created = try await client.createSession(workspace: workspace)
        store.setSession(created, for: server, date: today)
        try? await client.renameSession(id: created, title: Self.readingSessionTitle)
        return (created, try await briefNames(sessionID: created))
    }

    private func briefNames(sessionID: String) async throws -> [String]? {
        do {
            return try await client.entryNames(sessionID: sessionID, path: DailyDeckPaths.directory)
        } catch let error as APIError where error.isNotFound && !error.isVanishedSession {
            return nil
        }
    }

    private func fileName(_ path: String) -> String { (path as NSString).lastPathComponent }

    /// The reading session's name: it serves every day's brief, so it names no day.
    static let readingSessionTitle = "Daily Brief"

    /// "Daily Brief · Oct 5" for the deck's day; reviews say which. The chat a brief is filed through on a
    /// server without a filer.
    static func sessionTitle(for day: String, kind: String = "morning") -> String {
        let name = kind == "weekly" ? "Weekly Review" : kind == "monthly" ? "Monthly Review" : "Daily Brief"
        return "\(name) · \(DailyDeckPaths.label(day))"
    }

    // MARK: Journal

    /// Days in `year`-`month` with a journal entry (`journal/YYYY/MM-Month/YYYY-MM-DD.md`).
    /// The month folder is found by its `MM-` prefix, whatever the month is spelled as.
    func journalDays(year: Int, month: Int) async -> Set<String> {
        guard let sessionID, let folder = await monthFolder(year: year, month: month, sessionID: sessionID),
              let names = try? await client.entryNames(sessionID: sessionID, path: folder)
        else { return [] }
        let prefix = String(format: "%04d-%02d-", year, month)
        return Set(names.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".md") }.map { String($0.dropLast(3)) })
    }

    /// That day's journal entry as Markdown, without machine markers.
    func journalEntry(for day: String) async throws -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard let sessionID, parts.count == 3,
              let folder = await monthFolder(year: parts[0], month: parts[1], sessionID: sessionID)
        else { throw DailyDeckJournalError.missing }
        let text = try await client.fileContent(sessionID: sessionID, path: "\(folder)/\(day).md")
        return DailyDeckJournal.readable(text)
    }

    /// How long a read of spending or sleep serves the sheets that open from the deck.
    nonisolated static let sideReadLifetime: TimeInterval = 2 * 60
    /// `journal/<year>`'s month folders, listed once per screen (until Reload or a new day).
    @ObservationIgnored private var journalMonths: [Int: [String]] = [:]
    @ObservationIgnored private var spendingRead: (at: Date, value: MoneySpending?)?
    @ObservationIgnored private var sleepRead: (at: Date, value: SleepHistory?)?

    private func clearReadCaches() {
        journalMonths = [:]
        spendingRead = nil
        sleepRead = nil
    }

    private func isFresh(_ at: Date) -> Bool { now().timeIntervalSince(at) < Self.sideReadLifetime }

    /// The money run's spending (`finance/data/money/spending.json`), or nil before Money is set up.
    func spending() async throws -> MoneySpending? {
        guard let sessionID else { return nil }
        if let spendingRead, isFresh(spendingRead.at) { return spendingRead.value }
        let value: MoneySpending?
        do {
            let text = try await client.fileContent(sessionID: sessionID, path: MoneyPaths.spending)
            value = try MoneySpending.decode(Data(text.utf8))
        } catch let error as APIError where error.isNotFound {
            value = nil
        }
        spendingRead = (now(), value)
        return value
    }

    /// Every night's sleep numbers (`data/sleep/history.json`), or nil before the vault has written it.
    func sleepHistory() async throws -> SleepHistory? {
        guard let sessionID else { return nil }
        if let sleepRead, isFresh(sleepRead.at) { return sleepRead.value }
        let value: SleepHistory?
        do {
            let text = try await client.fileContent(sessionID: sessionID, path: SleepHistoryPaths.history)
            value = try SleepHistory.decode(Data(text.utf8))
        } catch let error as APIError where error.isNotFound {
            value = nil
        }
        sleepRead = (now(), value)
        return value
    }

    private func monthFolder(year: Int, month: Int, sessionID: String) async -> String? {
        let base = "journal/\(year)"
        let names: [String]
        if let listed = journalMonths[year] {
            names = listed
        } else {
            guard let listed = try? await client.entryNames(sessionID: sessionID, path: base) else { return nil }
            journalMonths[year] = listed
            names = listed
        }
        guard let folder = names.first(where: { $0.hasPrefix(String(format: "%02d-", month)) }) else { return nil }
        return "\(base)/\(folder)"
    }

    // MARK: Answering

    func setText(_ text: String, for card: DeckCard) {
        update(card) { $0.text = text }
    }

    // MARK: Landing a written answer

    /// The writing sheet opened on `card`.
    func beginWriting(_ card: DeckCard) {
        writingHold = DeckWritingHold(card: card.id, answer: answers[card.id],
                                      wasAnswered: answers[card.id]?.isAnswer(for: card) == true)
    }

    /// The words `card` shows: the ones it had when its sheet opened, until the sheet closes.
    func shownText(for card: DeckCard) -> String? {
        if let writingHold, writingHold.card == card.id { return writingHold.answer?.text }
        return answers[card.id]?.text
    }

    /// The whole answer `card` shows, held the same way: a second look's steps move on when the sheet closes.
    func shownAnswer(for card: DeckCard) -> DeckAnswer? {
        if let writingHold, writingHold.card == card.id { return writingHold.answer }
        return answers[card.id]
    }

    /// Whether `card` counts as answered on screen: as it stood when its sheet opened, until the sheet closes.
    func showsAnswered(_ card: DeckCard) -> Bool {
        if let writingHold, writingHold.card == card.id { return writingHold.wasAnswered }
        return answers[card.id]?.isAnswer(for: card) == true
    }

    /// The writing sheet closed. New words land (true): the haptic's count goes up, the seal pops,
    /// and the server is asked what they connect to. Unchanged or emptied words land nothing.
    @discardableResult
    func endWriting(_ card: DeckCard, now: Date = Date()) -> Bool {
        guard let hold = writingHold, hold.card == card.id else { return false }
        writingHold = nil
        if card.look != nil {
            // Any step can land. A second look is private, so it is never sent to look for connections.
            let steps = { (answer: DeckAnswer?) in DeckLookStep.allCases.map { Self.landed($0.words(in: answer)) } }
            let old = steps(hold.answer), new = steps(answers[card.id])
            guard zip(old, new).contains(where: { $0 != $1 && !$1.isEmpty }) else { return false }
            landing.land(card.id, at: now)
            return true
        }
        let old = Self.landed(hold.answer?.text), new = Self.landed(answers[card.id]?.text)
        guard new != old else { return false }
        connectionLookups[card.id]?.cancel()
        connectionLookups[card.id] = nil
        connections[card.id] = nil
        guard !new.isEmpty else { return false }
        landing.land(card.id, at: now)
        findConnections(for: card, text: new)
        return true
    }

    /// Drops the hold, the lookups and what they found: another deck is on screen.
    private func forgetLandings() {
        writingHold = nil
        connectionLookups.values.forEach { $0.cancel() }
        connectionLookups = [:]
        if !connections.isEmpty { connections = [:] }
    }

    private static func landed(_ text: String?) -> String {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Asks the server what `text` touches. Only the newest answer's lookup may write, and only
    /// while those words are still the answer; a server without the route shows nothing.
    private func findConnections(for card: DeckCard, text: String) {
        guard !connectionsUnavailable else { return }
        let client = client, date = date, kind = kind
        connectionLookups[card.id] = Task { [weak self] in
            let answer = await Result { try await client.connections(text: text, date: date) }
            guard !Task.isCancelled, let self, self.date == date, self.kind == kind else { return }
            self.connectionLookups[card.id] = nil
            if case .failure(APIError.http(statusCode: 404, _)) = answer { self.connectionsUnavailable = true }
            // While the sheet is open again the card still shows the landed words, so they are what counts.
            guard Self.landed(self.shownText(for: card)) == text else { return }
            let found = ((try? answer.get()) ?? []).filter { !$0.id.isEmpty }
            self.connections[card.id] = found.isEmpty ? nil : DeckConnections(pages: found, at: Date())
        }
    }

    /// The lookup for `card`'s newest answer, for tests to wait on.
    func connectionLookup(for card: DeckCard) -> Task<Void, Never>? { connectionLookups[card.id] }

    /// Rates a sleep card (1-based into its scale); tapping the chosen rating again clears it.
    func rate(_ rating: Int, for card: DeckCard) {
        update(card) { $0.rating = $0.rating == rating ? nil : rating }
    }

    /// Scores one trait on a self-rating card (1–10); tapping its chosen score again clears it.
    /// The answer is rebuilt as text, so filing reads it like a typed one.
    func rateTrait(_ trait: String, _ score: Int, for card: DeckCard) {
        guard let traits = card.selfRatings else { return }
        update(card) { answer in
            var scores = DeckSelfRatings.scores(in: answer.text, traits: traits)
            scores[trait] = scores[trait] == score ? nil : score
            answer.text = DeckSelfRatings.text(scores, traits: traits)
        }
    }

    // The weekly review's answers, each keyed by the card's item ids (`DeckAnswer`).

    /// Sets one of a card's lists: the cover's kept "moments", the intention card's "accepted".
    /// An emptied list stays (as none), so filing doesn't fall back to the drafted chips.
    func setList(_ key: String, _ values: [String], for card: DeckCard) {
        update(card) { answer in
            var lists = answer.lists ?? [:]
            lists[key] = values
            answer.lists = lists
        }
    }

    /// A list as the card shows it: the answer's once he's touched it (even emptied), else `drafted`.
    func list(_ key: String, for card: DeckCard, drafted: [String]) -> [String] {
        answers[card.id]?.lists?[key] ?? drafted
    }

    /// Scores a value 1–10; tapping its chosen score again clears it. Other scores are ignored.
    func setScore(_ id: String, _ score: Int, for card: DeckCard) {
        guard (1...10).contains(score) else { return }
        update(card) { answer in
            var scores = answer.scores ?? [:]
            scores[id] = scores[id] == score ? nil : score
            answer.scores = scores.isEmpty ? nil : scores
        }
    }

    /// Grades an item: last week's intention held, partly, or didnt. Nil clears it.
    func setStatus(_ id: String, _ status: String?, for card: DeckCard) {
        update(card) { answer in
            var statuses = answer.statuses ?? [:]
            statuses[id] = status
            answer.statuses = statuses.isEmpty ? nil : statuses
        }
    }

    /// A line for an item: an intention field, or the words of a moment he added. An empty line
    /// clears it.
    func setNote(_ id: String, _ text: String, for card: DeckCard) {
        update(card) { answer in
            var notes = answer.notes ?? [:]
            notes[id] = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
            answer.notes = notes.isEmpty ? nil : notes
        }
    }

    /// The habit card's start time for today's plan, "HH:mm"; nil clears it.
    func setTime(_ time: String?, for card: DeckCard) {
        update(card) { $0.time = time }
    }

    /// A Tell a story card's written telling, in place of a recording. The words go where a recording's go
    /// (`notes["transcript"]`, which the vault files under the day's story's Transcript, `recorded: false`), and
    /// `statuses["told"] = "written"` tells the card to show them in place of a video. Emptied, both clear.
    func setWrittenTelling(_ text: String, for card: DeckCard) {
        setNote("transcript", text, for: card)
        setStatus("told", answers[card.id]?.notes?["transcript"] == nil ? nil : "written", for: card)
    }

    /// Hears a Tell a story telling back: sends its audio to the server and keeps the transcript and the one
    /// observation in the answer's notes (`transcript`, `observation`, `observationAt`), which the vault files.
    /// A retake clears the last take's first and cancels its listen, so neither an older take's words nor a
    /// failure ever sit on the new video; a written telling goes too (`told`), since the newer telling wins.
    /// A server without the route shows nothing.
    @discardableResult
    func listen(to video: URL, for card: DeckCard,
                audio: @escaping @Sendable (URL) async throws -> Data = StoryAudio.m4a) -> Task<Void, Never> {
        let key = "\(date)/\(card.id)"
        for note in ["transcript", "observation", "observationAt"] { setNote(note, "", for: card) }
        setStatus("told", nil, for: card)
        storyListens[key]?.task.cancel()
        storyListening[key] = .listening
        let token = UUID()
        let date = date, technique = answers[card.id]?.statuses?["technique"], question = question(for: card)
        let task = Task {
            let outcome: Result<StoryListen, Error>
            do {
                let sound = try await audio(video)
                outcome = .success(try await client.listenToStory(audio: sound, date: date, technique: technique, question: question))
            } catch {
                outcome = .failure(error)
            }
            guard !Task.isCancelled, storyListens[key]?.token == token else { return }
            storyListens[key] = nil
            guard self.date == date else { storyListening[key] = nil; return }
            switch outcome {
            case .success(let heard):
                setNote("transcript", heard.transcript ?? "", for: card)
                if let text = heard.observation?.text {
                    setNote("observation", text, for: card)
                    if let at = heard.observation?.at { setNote("observationAt", String(format: "%.1f", at), for: card) }
                }
                storyListening[key] = nil
            case .failure(APIError.http(statusCode: 404, _)):
                storyListenUnavailable = true
                storyListening[key] = nil
            case .failure(let error):
                storyListening[key] = .failed(StoryListenPhase.reason(for: error))
            }
        }
        storyListens[key] = (token, task)
        return task
    }

    /// Keeps the telling from `date` on the Mac: uploads its video, then records the pick (`statuses["kept"]`),
    /// which the vault files as `kept: true` on that day's story. Picking another day uploads it first and then
    /// takes the earlier one off the Mac, so there is never a moment with none kept. Until the upload lands the
    /// phone holds the video past its days (`StoryVideoStore.markKeeping`).
    @discardableResult
    func keepTelling(_ date: String, for card: DeckCard) -> Task<Void, Never> {
        let key = "\(self.date)/\(card.id)", deckDate = self.date
        let videos = StoryVideoStore(server: server)
        let previous = answers[card.id]?.statuses?["kept"]
        let token = UUID()
        storyKeepTokens[key] = token
        storyKeeping[key] = .saving(date)
        return Task {
            do {
                guard let video = videos.video(for: date) else { throw StoryKeepError.gone }
                videos.markKeeping(date)
                let data = try Data(contentsOf: video.url, options: .mappedIfSafe)
                try await client.keepStory(date: date, video: data)
                videos.unmarkKeeping(date)
                // The Mac holds one telling a week: the earlier pick comes off whatever the screen shows now.
                if let previous, previous != date {
                    do { try await client.unkeepStory(date: previous) } catch {
                        Self.log.error("story pick: couldn't take \(previous, privacy: .public) off the Mac")
                    }
                }
                guard storyKeepTokens[key] == token else { return }
                storyKeepTokens[key] = nil
                storyKeeping[key] = nil
                if self.date == deckDate { setStatus("kept", date, for: card) }
            } catch {
                guard storyKeepTokens[key] == token else { return }
                storyKeepTokens[key] = nil
                storyKeeping[key] = .failed(date, StoryKeepPhase.reason(for: error))
            }
        }
    }

    /// Takes the kept telling off the Mac and clears the pick (the video stays on the phone until its days end).
    /// While it runs the card shows Removing and offers nothing else, so a newer pick can't be erased by it.
    @discardableResult
    func unkeepTelling(for card: DeckCard) -> Task<Void, Never>? {
        guard let kept = answers[card.id]?.statuses?["kept"] else { return nil }
        let key = "\(date)/\(card.id)", deckDate = date
        let token = UUID()
        storyKeepTokens[key] = token
        storyKeeping[key] = .removing(kept)
        return Task {
            do {
                try await client.unkeepStory(date: kept)
                guard storyKeepTokens[key] == token else { return }
                storyKeepTokens[key] = nil
                storyKeeping[key] = nil
                if self.date == deckDate, answers[card.id]?.statuses?["kept"] == kept { setStatus("kept", nil, for: card) }
            } catch {
                guard storyKeepTokens[key] == token else { return }
                storyKeepTokens[key] = nil
                storyKeeping[key] = .removeFailed(kept, StoryKeepPhase.reason(for: error))
            }
        }
    }

    /// The Sunday pick's upload or removal on this deck's `card`, if one is running or failed.
    func storyKeep(for card: DeckCard) -> StoryKeepPhase? { storyKeeping["\(date)/\(card.id)"] }

    /// Clears a failed keep or removal once he moves on (picks another row).
    func clearStoryKeepFailure(for card: DeckCard) {
        let key = "\(date)/\(card.id)"
        switch storyKeeping[key] {
        case .failed, .removeFailed: storyKeeping[key] = nil
        default: break
        }
    }

    /// The listen state of today's telling on `card`.
    func storyListen(for card: DeckCard) -> StoryListenPhase? { storyListening["\(date)/\(card.id)"] }

    /// A self-rating card's scores so far, read from its answer text.
    func traitScores(for card: DeckCard) -> [String: Int] {
        DeckSelfRatings.scores(in: answers[card.id]?.text, traits: card.selfRatings ?? [])
    }

    /// Taps a sleep card's tag on or off.
    func toggleTag(_ tag: String, for card: DeckCard) {
        update(card) { answer in
            var tags = answer.tags ?? []
            if let index = tags.firstIndex(of: tag) { tags.remove(at: index) } else { tags.append(tag) }
            answer.tags = tags.isEmpty ? nil : tags
        }
    }

    /// When a Looking ahead message comes back: his pick, else the vault's default, a year.
    func returns(for card: DeckCard) -> String {
        answers[card.id]?.returns ?? DeckCard.defaultReturn
    }

    /// Picks when a Looking ahead message comes back; the default is stored as none.
    func setReturns(_ id: String, for card: DeckCard) {
        update(card) { $0.returns = id == DeckCard.defaultReturn ? nil : id }
    }

    /// Picks one of a dinner card's options; picking it again clears it. A note stays.
    func pick(_ option: String, for card: DeckCard) {
        update(card) { $0.action = $0.action == option ? nil : option }
    }

    /// Chooses a decision action; choosing the chosen one again clears it.
    func choose(_ action: DeckAction, for card: DeckCard) {
        update(card) { answer in
            answer.action = answer.action == action.id ? nil : action.id
            if !action.takesText { answer.text = nil }
        }
    }

    /// Records that the phone sent `action`'s message, so filing logs the contact. Only called
    /// after Messages reports the text went out; a cancelled sheet leaves the card as it was.
    /// The sheet doesn't say what was finally sent, so this records the words it opened with:
    /// `body` when given (edited on the card), else the suggestion.
    func markTexted(_ action: DeckAction, body: String? = nil, for card: DeckCard) {
        let body = (body ?? action.message?.body)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        update(card) { answer in
            answer.action = action.id
            answer.text = body.isEmpty ? nil : body
        }
    }

    /// The question on screen: the user's or a regenerated one, else the card's.
    func question(for card: DeckCard) -> String? {
        answers[card.id]?.question ?? card.question
    }

    /// Steps to the card's next question, wrapping back to its own.
    func regenerateQuestion(for card: DeckCard) {
        let options = Self.questionOptions(for: card)
        guard options.count > 1 else { return }
        let current = options.firstIndex(of: question(for: card) ?? "") ?? 0
        let next = options[(current + 1) % options.count]
        let anchor = currentPage?.id
        update(card) { $0.question = next == card.question ? nil : next }
        // The week's divider swaps the cards after it; stay on the page that was on screen.
        if let anchor, let position = visiblePages.firstIndex(where: { $0.id == anchor }) {
            index = position
        } else {
            index = min(index, max(visiblePages.count - 1, 0))
        }
    }

    nonisolated private static func questionOptions(for card: DeckCard) -> [String] {
        [card.question].compactMap { $0 } + card.altQuestions
    }

    /// Sets the note on why a question was chosen, kept exactly as typed (a leading space too);
    /// filing trims it, and a blank note files as none.
    func setNote(_ text: String, for card: DeckCard) {
        update(card) { $0.text = text.isEmpty ? nil : text }
    }

    /// Replaces the card's question with the user's own; an empty one restores the card's.
    func setOwnQuestion(_ text: String, for card: DeckCard) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        update(card) { $0.question = trimmed.isEmpty || trimmed == card.question ? nil : trimmed }
    }

    /// Marks a card "Not for Me": it leaves the deck and its feedback is filed with the answers.
    func dismiss(_ card: DeckCard, feedback: DeckFeedback) {
        lastDismissal = (card, answers[card.id])
        update(card) { $0.feedback = Self.tidied(feedback) }
        index = min(index, max(visiblePages.count - 1, 0))
    }

    /// Records feedback that keeps the card (More like this): filed with the answers, the card stays to
    /// answer. Nil takes the vote back.
    func vote(_ card: DeckCard, feedback: DeckFeedback?) {
        update(card) { $0.feedback = feedback.map(Self.tidied) }
    }

    private static func tidied(_ feedback: DeckFeedback) -> DeckFeedback {
        var feedback = feedback
        feedback.note = feedback.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        if feedback.note?.isEmpty == true { feedback.note = nil }
        return feedback
    }

    /// Puts the last dismissed card back where it was and shows it.
    func undoDismissal() {
        guard let (card, previous) = lastDismissal else { return }
        lastDismissal = nil
        update(card) { $0 = previous ?? DeckAnswer(card: card.id) }
        if let position = visiblePages.firstIndex(where: { $0.id == card.id }) { index = position }
    }

    func clearDismissal() { lastDismissal = nil }

    /// Brings back every card marked "Not for Me" on this deck, dropping their feedback.
    func restoreSkipped() {
        lastDismissal = nil
        for card in cards where answers[card.id]?.feedback?.dismissesCard == true {
            update(card) { $0.feedback = nil }
        }
    }

    private func update(_ card: DeckCard, _ change: (inout DeckAnswer) -> Void) {
        var answer = answers[card.id] ?? DeckAnswer(card: card.id)
        change(&answer)
        answers[card.id] = answer.isEmpty ? nil : answer
        scheduleDraftSave()
    }

    /// Remembers the page on screen so an unfiled deck reopens there: the screen is leaving or backgrounding,
    /// or another deck is opening. The first page and a filed deck leave nothing to come back to.
    private func savePlace() {
        guard state == .ready, deck != nil else { return }
        store.setPlace(isFiled || index == 0 ? nil : currentPage?.id, for: server, date: date, kind: kind)
    }

    /// The answers waiting to be written, with the deck they belong to.
    @ObservationIgnored private var pendingDraft: (date: String, kind: String, answers: [String: DeckAnswer])?
    /// Writes `pendingDraft` once the typing pauses for `draftDelay`.
    @ObservationIgnored private(set) var draftSave: Task<Void, Never>?

    /// Each keystroke and dictated word lands in `answers` at once; the store is written once it settles.
    private func scheduleDraftSave() {
        pendingDraft = (date, kind, answers)
        draftSave?.cancel()
        draftSave = Task { [weak self, draftDelay] in
            try? await Task.sleep(for: draftDelay)
            guard !Task.isCancelled else { return }
            self?.saveDraft()
        }
    }

    /// Writes the unsaved answers now: the screen is leaving or backgrounding, the deck is being
    /// filed, or another deck is opening.
    func saveDraft() {
        draftSave?.cancel()
        draftSave = nil
        guard let pending = pendingDraft else { return }
        pendingDraft = nil
        store.setAnswers(pending.answers, for: server, date: pending.date, kind: pending.kind)
    }

    // MARK: The v3 weekly review

    /// The cover's moment ids as kept: the answer's `lists["moments"]` once he swapped or removed
    /// one, else the card's own moments.
    private func keptMomentIDs(for card: DeckCard) -> [String] {
        answers[card.id]?.lists?["moments"] ?? card.moments.map(\.id)
    }

    /// The cover's moments as he keeps them, in order: the card's and its spares, and his own
    /// (`own-<n>`, its words in the answer's `notes`). An id with nothing to show is left out.
    func keptMoments(for card: DeckCard) -> [DeckMoment] {
        let pool = Dictionary((card.moments + card.spares).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let notes = answers[card.id]?.notes ?? [:]
        return keptMomentIDs(for: card).compactMap { id in
            if let moment = pool[id] { return moment }
            guard id.hasPrefix(Self.ownMomentPrefix), let line = notes[id] else { return nil }
            return DeckMoment(id: id, day: "", line: line, value: "")
        }
    }

    nonisolated static let ownMomentPrefix = "own-"

    /// Adds a moment of his own to the end of the cover, under the next free `own-<n>` id; blank
    /// words add nothing. Offered on a week the brief found no moments in.
    func addOwnMoment(_ line: String, for card: DeckCard) {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        let kept = keptMomentIDs(for: card)
        let taken = Set(kept).union((answers[card.id]?.notes ?? [:]).keys)
        var number = 1
        while taken.contains("\(Self.ownMomentPrefix)\(number)") { number += 1 }
        let id = "\(Self.ownMomentPrefix)\(number)"
        setNote(id, line, for: card)
        setList("moments", kept + [id], for: card)
    }

    /// Moment ids the cover has shown on this screen: its own moments, whatever he keeps, and every
    /// spare swapped in, so a spare he swapped or removed doesn't come back.
    private var shownMoments: [String: Set<String>] = [:]

    private func shownMomentIDs(for card: DeckCard) -> Set<String> {
        (shownMoments[card.id] ?? []).union(card.moments.map(\.id)).union(keptMomentIDs(for: card))
    }

    /// The first spare not shown yet: what Swap brings in.
    private func nextSpare(for card: DeckCard) -> DeckMoment? {
        let shown = shownMomentIDs(for: card)
        return card.spares.first { !shown.contains($0.id) }
    }

    /// Whether Swap has a spare left to bring in; when not, no row offers it.
    func canSwap(for card: DeckCard) -> Bool { nextSpare(for: card) != nil }

    /// Whether a moment can go: the cover keeps at least three it can show.
    func canRemove(for card: DeckCard) -> Bool { keptMoments(for: card).count > 3 }

    /// Whether moment `id` can go: one of his own always can, so a moment added by mistake comes
    /// back off; the brief's need at least three left.
    func canRemoveMoment(_ id: String, for card: DeckCard) -> Bool {
        id.hasPrefix(Self.ownMomentPrefix) || canRemove(for: card)
    }

    /// Puts the first spare not shown yet in moment `id`'s place; nothing without one.
    func swapMoment(_ id: String, for card: DeckCard) {
        var kept = keptMomentIDs(for: card)
        guard let index = kept.firstIndex(of: id), let spare = nextSpare(for: card) else { return }
        shownMoments[card.id] = shownMomentIDs(for: card).union([spare.id])
        kept[index] = spare.id
        setList("moments", kept, for: card)
    }

    /// Takes moment `id` off the cover; nothing once only three are left, unless it's his own.
    func removeMoment(_ id: String, for card: DeckCard) {
        guard canRemoveMoment(id, for: card) else { return }
        var kept = keptMomentIDs(for: card)
        guard let index = kept.firstIndex(of: id) else { return }
        shownMoments[card.id] = shownMomentIDs(for: card)
        kept.remove(at: index)
        setList("moments", kept, for: card)
        if id.hasPrefix(Self.ownMomentPrefix) { setNote(id, "", for: card) }  // his words go with it
    }

    /// The intention card's fields: "text" (the intention, the answer's `text`) and "thread",
    /// "obstacle" and "if_then" (its `notes`).
    nonisolated static let intentionKeys = ["text", "thread", "obstacle", "if_then"]

    /// The intention fields he has edited, which a draft never overwrites. A field already written
    /// when the deck opened counts as his.
    private(set) var intentionFieldsTouched: Set<String> = []
    /// Whether an intention draft is in flight.
    private(set) var isDraftingIntention = false
    /// The answers to the cards before the intention card when the last draft was asked; nil before the first.
    @ObservationIgnored private var intentionDraftedFrom: [DeckAnswer]?
    @ObservationIgnored private var intentionDraftGeneration = 0
    /// The draft in flight. The view model owns it, so leaving the intention card doesn't cancel it.
    @ObservationIgnored private var intentionDraftTask: Task<Void, Never>?

    /// One intention field as it stands; empty when unset.
    func intentionField(_ key: String, for card: DeckCard) -> String {
        let answer = answers[card.id]
        return (key == "text" ? answer?.text : answer?.notes?[key]) ?? ""
    }

    /// His edit to an intention field: "text" sets the answer's text, any other key its note.
    func setIntentionField(_ key: String, _ value: String, for card: DeckCard) {
        intentionFieldsTouched.insert(key)
        writeIntentionField(key, value, for: card)
    }

    private func writeIntentionField(_ key: String, _ value: String, for card: DeckCard) {
        if key == "text" { setText(value, for: card) } else { setNote(key, value, for: card) }
    }

    /// A newly opened deck starts with no draft asked for; fields already written stay his. A draft
    /// still in flight for the deck before is cancelled, and its answer dropped.
    private func resetIntention() {
        intentionDraftGeneration += 1
        intentionDraftTask?.cancel()
        intentionDraftTask = nil
        intentionDraftedFrom = nil
        isDraftingIntention = false
        shownMoments = [:]
        let card = cards.first { $0.type == .intention }
        intentionFieldsTouched = Set(Self.intentionKeys.filter { key in
            card.map { !intentionField(key, for: $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
        })
    }

    /// Asks the server to draft the intention from the answers so far, on an unfiled deck. It asks
    /// once; it asks again only while he hasn't touched a field and an earlier answer changed since.
    /// While a draft is in flight it asks nothing and returns that draft. The draft fills only the
    /// fields he hasn't touched, even when he typed while it was drafting. When the model gives
    /// nothing (or fails), the obstacle prefills from what got in the way last week, and the
    /// intention from last week's when it didn't hold. Returns the draft in flight, for a caller that
    /// waits for it to land; nil when none was asked.
    @discardableResult
    func intentionDraft() -> Task<Void, Never>? {
        if isDraftingIntention { return intentionDraftTask }
        guard let deck, let card = cards.first(where: { $0.type == .intention }), !isFiled else { return nil }
        let payload = DeckAnswersPayload(deck: deck, answers: toSend, completedAt: now())
        let earlier = Set(deck.cards.prefix { $0.id != card.id }.map(\.id))
        let from = payload.answers.filter { earlier.contains($0.card) }
        if let drafted = intentionDraftedFrom {
            guard intentionFieldsTouched.isEmpty, drafted != from else { return nil }
        } else if intentionFieldsTouched.isSuperset(of: Self.intentionKeys) {
            return nil  // nothing left to fill
        }
        intentionDraftedFrom = from
        intentionDraftGeneration += 1
        let generation = intentionDraftGeneration
        isDraftingIntention = true
        let task = Task { [weak self] in
            let draft = try? await self?.client.draftIntention(date: deck.date, answers: payload)
            self?.landIntentionDraft(draft, deck: deck, card: card, generation: generation)
        }
        intentionDraftTask = task
        return task
    }

    /// Applies a draft that came back, only to the deck that asked while it is on screen and unfiled.
    private func landIntentionDraft(_ draft: WeekIntentionDraft?, deck: DailyDeck, card: DeckCard, generation: Int) {
        guard generation == intentionDraftGeneration else { return }  // another deck opened
        isDraftingIntention = false
        intentionDraftTask = nil
        // Or another deck is loading, or failed to load: its answers aren't this deck's.
        guard state == .ready, date == deck.date, kind == deck.kind, self.deck?.date == deck.date else { return }
        guard !isFiled, filing != .filing else {
            intentionDraftedFrom = nil  // what was sent is what's filed; a failed filing may ask again
            return
        }
        if let draft, !draft.isEmpty {
            fillIntention("thread", draft.thread, for: card)
            fillIntention("text", draft.intention, for: card)
            fillIntention("obstacle", draft.obstacle, for: card)
            fillIntention("if_then", draft.ifThen, for: card)
        } else if let last = cards.first(where: { $0.type == .lastIntention }) {
            let answer = answers[last.id]
            let status = answer?.statuses?["last"]
            // What got in the way counts only while the card asks for it: a week since marked held
            // keeps those words in its answer, but they aren't this week's obstacle.
            if status == "partly" || status == "didnt" { fillIntention("obstacle", answer?.text, for: card, onlyIfEmpty: true) }
            if status != "held" { fillIntention("text", last.text, for: card, onlyIfEmpty: true) }
        }
    }

    /// The intention card's draft, asked for once he is on that card. The stack draws the card under
    /// the top one early, so drafting on appear would miss the last value's answer. Arriving again
    /// drafts again only under `intentionDraft`'s rules.
    @discardableResult
    func draftIntentionOnArrival() -> Task<Void, Never>? {
        guard let card = cards.first(where: { $0.type == .intention }), currentCardID == card.id else { return nil }
        return intentionDraft()
    }

    /// Writes a drafted value into a field he hasn't touched; a blank value changes nothing.
    private func fillIntention(_ key: String, _ value: String?, for card: DeckCard, onlyIfEmpty: Bool = false) {
        guard !intentionFieldsTouched.contains(key),
              let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty,
              !onlyIfEmpty || intentionField(key, for: card).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        writeIntentionField(key, value, for: card)
    }

    /// Goals whose coach change is being confirmed now.
    private(set) var acceptingChanges: Set<String> = []

    /// Whether the server confirmed this goal's change from this deck (`lists["accepted"]`).
    func isAccepted(_ change: DeckGoalChange, for card: DeckCard) -> Bool {
        answers[card.id]?.lists?["accepted"]?.contains(change.goal) == true
    }

    /// Confirms the coach's change for its goal's week, sending the Goals server's today as `as_of`
    /// like the week-ahead confirm. The goal joins `lists["accepted"]` only once the server confirmed
    /// it. Returns whether the change stands accepted.
    func acceptChange(_ change: DeckGoalChange, for card: DeckCard) async -> Bool {
        if isAccepted(change, for: card) { return true }
        guard !change.start.isEmpty, !acceptingChanges.contains(change.goal) else { return false }
        acceptingChanges.insert(change.goal)
        defer { acceptingChanges.remove(change.goal) }
        let (date, kind) = (date, kind)
        // The week is the deck's, which may have been read while pages about her were paused.
        let lacksHers = isHerPaused || mayLackHerCards
        do {
            let today = try await client.goalsToday()
            try await client.confirmWeek(GoalWeekRequest(slug: change.goal, start: change.start, asOf: today.day,
                                                         commitments: change.commitments,
                                                         herPaused: lacksHers || today.isHerPaused ? true : nil))
        } catch {
            return false
        }
        // The server has the week either way; the answer belongs to the deck it was accepted on.
        guard date == self.date, kind == self.kind else { return true }
        update(card) { answer in
            var lists = answer.lists ?? [:]
            lists["accepted", default: []].append(change.goal)
            answer.lists = lists
        }
        return true
    }

    // MARK: Style signals

    /// Taps a style chip on `card` on or off.
    func toggleStyle(_ chip: DeckStyleChip, on card: DeckCard) {
        updateSignals { signals in
            var mark = signals.style[card.id] ?? DeckStyleMark(chips: [])
            if let at = mark.chips.firstIndex(of: chip.rawValue) {
                mark.chips.remove(at: at)
            } else {
                mark.chips.append(chip.rawValue)
            }
            signals.style[card.id] = mark.chips.isEmpty ? nil : mark
        }
    }

    func styleChips(on card: DeckCard) -> Set<String> { Set(signals.style[card.id]?.chips ?? []) }

    /// Keeps the swipe-up note with `card`'s chips; only "Not my voice" files it. An empty note (the sheet reopened)
    /// keeps the words already there.
    func setStyleNote(_ note: String, on card: DeckCard) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, signals.style[card.id]?.chips.contains(DeckStyleChip.voice.rawValue) == true,
              signals.style[card.id]?.note != trimmed else { return }
        updateSignals { $0.style[card.id]?.note = trimmed }
    }

    /// The close card's pick between the day's variant faces ("a" or "b"); choosing the picked face again clears it.
    func choose(_ face: String, on card: DeckCard) {
        updateSignals { $0.pick = $0.pick == DeckPick(card: card.id, chose: face) ? nil : DeckPick(card: card.id, chose: face) }
    }

    /// Undoes a learned rule from the headline, or takes the undo back.
    func undoLearned(_ id: String) {
        updateSignals { signals in
            if let at = signals.undo.firstIndex(of: id) {
                signals.undo.remove(at: at)
            } else {
                signals.undo.append(id)
            }
        }
    }

    /// The card on screen is now `id` (nil: none, or a page that isn't a card); the one leaving keeps its time.
    func showCard(_ id: String?) {
        if let (card, seconds) = usageTracker.show(id, at: now()) { addSeconds(seconds, to: card) }
    }

    /// The app became active or left the foreground: only time in the foreground counts.
    func scenePhaseChanged(active: Bool) {
        sceneActive = active
        if !active {
            saveDraft()
            savePlace()
        }
        syncClock()
    }

    /// The deck, or a card opened full screen over it, appeared. Counted rather than flagged: the open card appears
    /// before the deck under it disappears, so the clock keeps running through the hand-off.
    func screenAppeared() {
        screensShowing += 1
        syncClock()
    }

    func screenDisappeared() {
        screensShowing = max(0, screensShowing - 1)
        saveDraft()
        savePlace()
        syncClock()
    }

    private func syncClock() {
        if sceneActive && screensShowing > 0 {
            usageTracker.resume(at: now())
        } else if let (card, seconds) = usageTracker.pause(at: now()) {
            addSeconds(seconds, to: card)
        }
    }

    /// The bottom of `card` is in view; counted only for the card on screen (the stack draws the next card under it,
    /// and a card view may report its end before the deck reports the swipe, so this checks the deck's index).
    func reachedEnd(_ card: String) {
        guard currentCardID == card, signals.usage[card]?.reachedEnd != true else { return }
        updateSignals { $0.usage[card, default: DeckUsage()].reachedEnd = true }
    }

    /// `what` ("map", "diagram" or "source") was opened from `card`; each counts once.
    func opened(_ what: String, on card: String) {
        guard signals.usage[card]?.opened.contains(what) != true else { return }
        updateSignals { $0.usage[card, default: DeckUsage()].opened.append(what) }
    }

    private func addSeconds(_ seconds: Double, to card: String) {
        guard seconds >= 1 else { return }  // a deck switch flushes first, so the card is this deck's
        updateSignals { $0.usage[card, default: DeckUsage()].seconds += seconds.rounded() }
    }

    private func updateSignals(_ change: (inout DeckSignals) -> Void) {
        change(&signals)
        store.setSignals(signals, for: server, date: date, kind: kind)
    }

    // MARK: Photo of the week

    /// Where the week's photo lives in the vault, read back through the workspace file route.
    var weekPhotoPath: String { "weekly-checkins/photos/\(date).jpg" }

    /// The photo at `path` (a `weekPhotoPath`), or nil when there is none yet or it cannot be read.
    func weekPhotoData(path: String) async -> Data? {
        guard let sessionID else { return nil }
        return try? await client.rawFile(sessionID: sessionID, path: path)
    }

    /// A Looking back card's photo, or nil when the server has none (an older webui, or the export was cleared).
    func deckPhotoData(id: String) async -> Data? {
        try? await client.photoData(id: id)
    }

    // MARK: Photo stories

    /// Photos he hid this session ("Not this one"); the deck still names them until tomorrow's build.
    private(set) var hiddenPhotos: Set<String> = []
    /// The card whose photo chat is starting, so its button shows the wait and can't start two.
    private(set) var startingPhotoChat: String?
    /// The last photo action that failed, under the card it came from.
    private(set) var photoError: (card: String, message: String)?

    /// Hides the card's photo for good, or (`hide` false) undoes that. The photo stays hidden on screen
    /// only once the server has it.
    func setPhotoHidden(_ hide: Bool, on card: DeckCard) async {
        guard let photo = card.photo else { return }
        photoError = nil
        do {
            try await client.setPhotoHidden(id: photo.id, hide)
            if hide { hiddenPhotos.insert(photo.id) } else { hiddenPhotos.remove(photo.id) }
        } catch {
            photoError = (card.id, hide ? "The photo wasn't hidden. Try again." : "The photo is still hidden. Try again.")
        }
    }

    /// Starts the photo-interview chat in a fresh session (never today's deck session) with the card's photo,
    /// question and his answer, and opens it. The answer stays on the card and files with the deck as usual.
    func tellPhotoStory(_ card: DeckCard) async {
        guard let photo = card.photo, startingPhotoChat == nil, let workspace,
              let answer = answer(for: card)?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty
        else { return }
        startingPhotoChat = card.id
        photoError = nil
        defer { startingPhotoChat = nil }
        let message = Self.photoStoryMessage(photo: photo, date: date, question: question(for: card), answer: answer)
        do {
            let sessionID = try await client.createSession(workspace: workspace)
            try? await client.renameSession(id: sessionID, title: "Photo · \(photo.when ?? "a memory")")
            try await client.startChat(sessionID: sessionID, message: message, workspace: workspace)
            openSession?(sessionID)
        } catch {
            photoError = (card.id, "The chat didn't start. Try again.")
        }
    }

    /// The photo chat's first message: what the `photo-interview` skill (vault) needs to run it and file it.
    nonisolated static func photoStoryMessage(photo: DeckPhoto, date: String, question: String?, answer: String) -> String {
        var lines = ["Use the photo-interview skill.", "",
                     "Photo \(photo.id)\(photo.when.map { ", taken \($0)" } ?? ""), from my Looking back card on \(date)."]
        if !photo.people.isEmpty { lines.append("Google Photos tagged: \(photo.people.joined(separator: ", ")).") }
        if let question { lines += ["", "The card asked: \(question)"] }
        lines += ["", "My answer:", answer]
        return lines.joined(separator: "\n")
    }

    /// The photo chat's first message as its bubble shows it: "About my photo from June 2021", then his answer.
    /// Nil for any other message, or one `photoStoryMessage` didn't write. Display-only; the stored and copied
    /// text keep the whole message, which the skill reads.
    nonisolated static func photoStoryDisplayText(_ content: String) -> String? {
        guard content.hasPrefix("Use the photo-interview skill.\n"),
              let answerStart = content.range(of: "\nMy answer:\n") else { return nil }
        let answer = content[answerStart.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return nil }
        let when = content.firstMatch(of: /, taken (.+?), from my Looking back card/).map { String($0.1) }
        return "About my photo\(when.map { " from \($0)" } ?? "")\n\n\(answer)"
    }

    /// The picked photo could not be read as an image; nothing was uploaded.
    func weekPhotoUnreadable() {
        weekPhotoError = "That photo couldn't be read. Pick another."
    }

    /// Uploads `jpeg` as this week's photo. Success reloads the cover's photo; failure sets
    /// `weekPhotoError` and leaves the version, so the slot keeps what it showed.
    func setWeekPhoto(_ jpeg: Data) async {
        guard !isUploadingWeekPhoto else { return }
        isUploadingWeekPhoto = true
        weekPhotoError = nil
        defer { isUploadingWeekPhoto = false }
        let weekEnding = date, path = weekPhotoPath, sessionID = sessionID
        do {
            try await client.uploadWeekPhoto(weekEnding: weekEnding, jpeg: jpeg)
            // The cache outlives this view model, whose version restarts at 0: drop the old image
            // so a reopened cover reads the new one.
            WeekPhotoCache.invalidate(server: server, sessionID: sessionID, path: path)
            weekPhotoVersion += 1
        } catch {
            weekPhotoError = WeekPhoto.errorMessage(error, removing: false)
        }
    }

    // MARK: Filing

    /// Whether File It can run: the server's deck has been read (a device copy shown first waits for it,
    /// since filing needs the workspace) and no filing is in flight.
    var canFile: Bool { deck != nil && workspace != nil && !isAwaitingLiveRead && filing != .filing }

    /// Files the answers. The server's filer does it without the model; when it leaves
    /// follow-ups for the agent, they go to a fresh session the caller opens. A server without
    /// the filer gets the whole filing as one message in a fresh session, as before. Filing
    /// again sends every answer; the server updates only what changed. Returns nil on failure.
    func file() async -> DailyDeckFilingResult? {
        if canFile, lacksHerCards {
            await reload()
            if canFile, lacksHerCards {
                filing = .failed("The brief couldn't be read again, so nothing was filed. Your answers are kept.")
                return nil
            }
        }
        guard canFile, let deck, let workspace else { return nil }
        filing = .filing
        saveDraft()
        // The card on screen keeps its time in what is filed, then the clock runs on.
        if let (card, seconds) = usageTracker.pause(at: now()) { addSeconds(seconds, to: card) }
        syncClock()
        // What is sent: the user can type or open another day while it's in flight.
        if !signals.usage.isEmpty {  // each read card's answer length, as filed
            updateSignals { signals in
                for id in signals.usage.keys {
                    signals.usage[id]?.answerChars = answers[id]?.text?.trimmingCharacters(in: .whitespacesAndNewlines).count ?? 0
                }
            }
        }
        let (date, kind, sent, sentSignals) = (date, kind, toSend, signalsToSend)
        let payload = DeckAnswersPayload(deck: deck, answers: sent, signals: sentSignals, completedAt: now())
        let refiling = isFiled
        let filed: BriefFileResponse?
        do {
            filed = try await client.fileBrief(BriefFileRequest(date: deck.date, kind: deck.kind, answers: payload))
        } catch {
            filing = .failed(error.localizedDescription)
            return nil
        }
        guard let filed else {
            // No filer on this server: the agent files it from the message.
            do {
                let sessionID = try await startSession(
                    message: try payload.message(refiling: refiling), title: Self.sessionTitle(for: date, kind: kind), workspace: workspace)
                markFiled(sent, sentSignals, deck: deck, date: date, kind: kind, confirmed: false, note: nil, payload: payload)
                return .openSession(sessionID)
            } catch {
                filing = .failed(error.localizedDescription)
                return nil
            }
        }
        if filed.ok == false {
            filing = .failed(filed.error ?? filed.summary ?? "The server couldn't file the brief.")
            return nil
        }
        // The answers are filed now (a seal's record written); a failure below only loses the follow-ups.
        markFiled(sent, sentSignals, deck: deck, date: date, kind: kind, confirmed: true, note: DailyDeckFiledNote(
            summary: Self.trimmed(filed.summary),
            failures: (filed.ran ?? []).filter { $0.ok == false }.map { step in
                [step.step, step.error].compactMap { $0 }.joined(separator: ": ")
            }), payload: payload)
        let steps = (filed.agentSteps ?? []).compactMap(Self.trimmed)
        guard !steps.isEmpty else { return .filed }
        do {
            return .openSession(try await startSession(
                message: payload.followUpMessage(steps: steps), title: Self.sessionTitle(for: date, kind: kind), workspace: workspace))
        } catch {
            filing = .failed("Filed, but the follow-ups didn't start: \(error.localizedDescription)")
            return nil
        }
    }

    private nonisolated static func trimmed(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// Records what `payload` carried as filed for its deck; `confirmed` when the server's filer did it (a seal's
    /// record now exists). The draft is cleared only if it still matches what was sent, so edits made while filing stay
    /// unsent; and only if all of it was sent: words on a card the deck no longer has (pages about her are paused) wait
    /// there, with the rest, until a deck that has the card is filed. Another deck on screen is left alone. This
    /// device's copy of the deck takes the answers, so the brief reopens filed (`showKeptCopy`) and not as the unfiled
    /// deck it was when last read.
    private func markFiled(_ sent: [String: DeckAnswer], _ sentSignals: DeckSignals, deck: DailyDeck, date: String, kind: String,
                           confirmed: Bool, note: DailyDeckFiledNote?, payload: DeckAnswersPayload) {
        saveDraft()  // edits made while filing count as unsent
        let shown = Set(deck.cards.map(\.id))
        let copy = store.deckCopy(for: server, date: date, kind: kind)
        let isOnScreen = date == self.date && kind == self.kind
        // What the server holds on to for cards it left out of the deck.
        let before = isOnScreen ? filedAnswers : copy?.answers.map(DeckAnswersFile.decodeAnswers)
        let hidden = (before ?? [:]).filter { !shown.contains($0.key) }
        if var copy, let file = try? payload.fileContent(keeping: hidden.values.sorted { $0.card < $1.card }) {
            copy.answers = file
            store.setDeckCopy(copy, for: server)
        }
        if store.answers(for: server, date: date, kind: kind) == sent, sent.filter({ !shown.contains($0.key) }) == hidden {
            store.setAnswers([:], for: server, date: date, kind: kind)
        }
        if store.signals(for: server, date: date, kind: kind) == sentSignals {
            store.setSignals(DeckSignals(), for: server, date: date, kind: kind)
        }
        filing = .idle
        if confirmed { landedFilings += 1 }
        guard isOnScreen else { return }
        filedAnswers = sent.filter { shown.contains($0.key) }.merging(hidden) { $1 }
        filedSignals = sentSignals
        filedNote = note
        if confirmed { hasWeekRecord = true }
    }

    /// A fresh session (so the chat holds only this filing, never an earlier stopped attempt)
    /// with `message` sent; it becomes today's session.
    private func startSession(message: String, title: String, workspace: String) async throws -> String {
        let sessionID = try await client.createSession(workspace: workspace)
        try? await client.renameSession(id: sessionID, title: title)
        store.setSession(sessionID, for: server, date: today)
        self.sessionID = sessionID
        try await client.startChat(sessionID: sessionID, message: message, workspace: workspace)
        return sessionID
    }
}

/// Wraps the `APIClient` actor in a `Sendable` value for the protocol.
struct APIClientDailyDeckAdapter: DailyDeckDataClient {
    let apiClient: APIClient

    func workspacePaths() async throws -> [String] {
        try await apiClient.workspaces().workspaces?.compactMap(\.path) ?? []
    }

    func createSession(workspace: String) async throws -> String {
        let response = try await apiClient.createSession(workspace: workspace, model: nil, modelProvider: nil, profile: nil)
        guard let id = response.session?.sessionId, !id.isEmpty else {
            throw DailyDeckSendError(message: "The server did not return a session.")
        }
        return id
    }

    func renameSession(id: String, title: String) async throws {
        _ = try await apiClient.renameSession(id: id, title: title)
    }

    func entryNames(sessionID: String, path: String) async throws -> [String] {
        let listing = path == DailyDeckPaths.directory
            ? try await apiClient.briefsListing(sessionID: sessionID)
            : try await apiClient.directoryList(sessionID: sessionID, path: path)
        return listing.entries?.compactMap(\.name) ?? []
    }

    func fileContent(sessionID: String, path: String) async throws -> String {
        let response = try await apiClient.file(sessionID: sessionID, path: path)
        guard let content = response.content else { throw APIError.http(statusCode: 404, body: response.error) }
        return content
    }

    func startChat(sessionID: String, message: String, workspace: String) async throws {
        let response = try await apiClient.startChat(sessionID: sessionID, message: message, workspace: workspace, model: nil)
        // The server accepted the turn only if it started a stream.
        guard response.streamId?.isEmpty == false else {
            throw DailyDeckSendError(message: response.error ?? "The server did not return a stream ID.")
        }
    }

    func fileBrief(_ request: BriefFileRequest) async throws -> BriefFileResponse? {
        try await apiClient.fileBrief(request)
    }

    func rawFile(sessionID: String, path: String) async throws -> Data {
        try await apiClient.rawFileData(sessionID: sessionID, path: path)
    }

    func uploadWeekPhoto(weekEnding: String, jpeg: Data) async throws {
        try await apiClient.uploadWeekPhoto(weekEnding: weekEnding, jpeg: jpeg)
    }

    func deleteWeekPhoto(weekEnding: String) async throws {
        try await apiClient.deleteWeekPhoto(weekEnding: weekEnding)
    }

    func listenToStory(audio: Data, date: String, technique: String?, question: String?) async throws -> StoryListen {
        try await apiClient.listenToStory(audio: audio, date: date, technique: technique, question: question)
    }

    func keepStory(date: String, video: Data) async throws {
        try await apiClient.keepStory(date: date, video: video)
    }

    func unkeepStory(date: String) async throws {
        try await apiClient.unkeepStory(date: date)
    }

    func photoData(id: String) async throws -> Data {
        try await apiClient.photoData(id: id)
    }

    func setPhotoHidden(id: String, _ hide: Bool) async throws {
        try await apiClient.setPhotoHidden(id: id, hide)
    }

    func draftIntention(date: String, answers: DeckAnswersPayload) async throws -> WeekIntentionDraft {
        try await apiClient.draftIntention(date: date, answers: answers)
    }

    func connections(text: String, date: String) async throws -> [BrainRef] {
        try await apiClient.briefConnections(text: text, date: date)
    }

    func goalsToday() async throws -> (day: String, isHerPaused: Bool) {
        let home = try await APIClientGoalsAdapter(apiClient: apiClient).home()
        return (home.today, home.isHerPaused)
    }

    func confirmWeek(_ request: GoalWeekRequest) async throws {
        _ = try await APIClientGoalsAdapter(apiClient: apiClient).confirmWeek(request)
    }
}

private struct DailyDeckSendError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// A card as it stood when its writing sheet opened (`DailyDeckViewModel.beginWriting`).
struct DeckWritingHold: Equatable {
    let card: String
    let answer: DeckAnswer?
    let wasAnswered: Bool
}

/// The newest written answer to land: how many have, which card, and when.
struct DeckLanding: Equatable {
    var count = 0
    var card: String?
    var at: Date?
    /// How many answers have landed on each card, so a card's seal pops again for its own next one only.
    private(set) var perCard: [String: Int] = [:]

    mutating func land(_ card: String, at: Date) {
        count += 1
        self.card = card
        self.at = at
        perCard[card, default: 0] += 1
    }

    /// Whether `card`'s answer landed within the last moment, so its seal pops rather than simply being there.
    func isFresh(for card: String, now: Date = Date()) -> Bool {
        guard self.card == card, let at else { return false }
        return now.timeIntervalSince(at) < DeckConnections.freshness
    }
}

/// The Brain pages a written answer touches, nearest first, and when the server found them.
struct DeckConnections: Equatable {
    /// How long after arriving something still counts as just arrived, so it lights up once and
    /// is simply there when its card is drawn again.
    static let freshness: TimeInterval = 1.5

    let pages: [BrainRef]
    let at: Date

    func isFresh(now: Date = Date()) -> Bool { now.timeIntervalSince(at) < Self.freshness }
}
