import SwiftUI

/// One server's book: the day it is open on, what he wrote, and what the server has of it. His words are on the
/// phone before they are sent, and a day waits there until the server says it is saved.
@MainActor @Observable
final class BookModel {
    /// How long new words may wait before they are written down as a draft.
    static let draftDelay = Duration.seconds(1)

    /// Where the day's words are.
    enum Saving: Equatable {
        /// `waiting` for the Mac to be reached, `refused` when it answered and couldn't file them.
        case nothing, sending, waiting, refused, saved
    }

    /// The day the pages belong to. It changes only when the book is opened again, never under his hands.
    private(set) var date: String
    /// The phone itself couldn't write the last words down. They are still in the field.
    var couldNotKeep = false
    /// A morning is one line, spoken.
    var oneLineMode: Bool { didSet { settings.setOneLine(oneLineMode, for: server) } }

    var day: BookStore.Day
    /// Her room (`BookLetters.swift`): the letters only this phone has, where each object stands, and the new one.
    var ownLetters: [BookToday.Kept] = []
    var places: [String: Int] = [:]
    var colors: [String: Bool] = [:]
    var arrivingLetter: String?
    /// The new one has come in on this day.
    var hasLandedObject = false
    @ObservationIgnored var hasReadPlaces = false
    var drafts: [BookPageKind: Draft] = [:]
    /// Unfinished words that wait out of sight (`BookPutAway.swift`).
    var putAway: [Draft] = []
    /// Pages that hold unfinished words, until he turns them.
    var held: Set<BookPageKind> = []
    /// The question's page (`BookQuestion.swift`): the question that follows his answer is on its way.
    var followUpWait: BookFollowUpWait?
    /// The last one he didn't wait for.
    @ObservationIgnored var leftWait: BookFollowUpWait?
    @ObservationIgnored private(set) var isOpen = false
    /// The book is on screen.
    @ObservationIgnored var isUp = false
    @ObservationIgnored private(set) var draftSave: Task<Void, Never>?

    @ObservationIgnored let server: URL
    @ObservationIgnored let client: any BookServing
    @ObservationIgnored let exchange: BookExchange
    @ObservationIgnored let store: BookStore
    @ObservationIgnored private let settings: BookSettings
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored let now: () -> Date
    @ObservationIgnored let wait: (Duration) async throws -> Void

    init(
        server: URL, client: (any BookServing)? = nil, store: BookStore = BookStore(), settings: BookSettings = BookSettings(),
        calendar: Calendar = .autoupdatingCurrent, now: @escaping () -> Date = { Date() },
        wait: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.server = server
        let client = client ?? APIClient(baseURL: server)
        self.client = client
        exchange = BookExchange(server: server, client: client, store: store, settings: settings, now: now)
        (self.store, self.settings, self.calendar, self.now, self.wait) = (store, settings, calendar, now, wait)
        let date = Self.day(of: now(), in: calendar)
        self.date = date
        day = BookStore.Day(answers: BookAnswers(date: date))
        oneLineMode = settings.isOneLine(for: server)
        exchange.pageDate = { [weak self] in self?.date ?? date }
        exchange.minute = { [weak self] in self.map { $0.minute(of: $0.now()) } ?? "" }
        exchange.dayChanged = { [weak self] in self?.reload() }
        exchange.offerFields = { [weak self] in
            self?.settleRoom()
            self?.offerFields()
        }
    }

    // MARK: The server

    var book: BookToday? { exchange.book }
    var isSending: Bool { exchange.isSending }
    var savedCount: Int { exchange.savedCount }

    func sync() async {
        // Her room can be up without the book.
        exchange.open()
        settleRoom()
        await exchange.sync()
    }

    /// Launch, coming back to the app, and the network's return. A book that is off is read only while it is on screen
    /// or something depends on it.
    func returned() async {
        exchange.resume()
        settleRoom()
        if isUp || exchange.readsOnReturn { await sync() }
    }

    /// A screen is about to show something of the book, or that the pause hides. While the book is off, nothing else has
    /// asked the Mac.
    func syncIfOff() async {
        if !exchange.readsOnReturn { await sync() }
    }

    /// Goals came from the Mac with her part paused, which another phone may have asked for.
    func goalsSaidHerPaused(on server: URL) async {
        if server == self.server, !isHerPaused { await sync() }
    }

    func refresh() async { await exchange.refresh() }
    func sendWaiting() async { await exchange.sendWaiting() }
    func sendSwitch() async { await exchange.sendSwitch() }

    /// The server's screens are gone: the next server's sign-in must never carry this one's requests.
    func stop() {
        keepDrafts()
        stopListening()
        exchange.stop()
    }

    // MARK: Pages

    /// Whether the server has the book. Until it has answered once, only the opening page shows.
    var hasPages: Bool { book != nil }

    /// The pages in order.
    var pages: [BookPageKind] {
        guard hasPages else { return [.opening] }
        guard !oneLineMode else { return [.oneLine, .close] }
        return [.opening] + [.question, .us, .letter].filter(isInBook) + [.close]
    }

    /// A page is there when the day's book has its question, when he has answered it, or when it holds his words.
    private func isInBook(_ page: BookPageKind) -> Bool {
        if page == .letter, isHerPaused { return false }
        return !questions(on: page).isEmpty || held.contains(page) || page.card.flatMap { day.answers[$0] }?.hasWords == true
    }

    /// Words he hasn't finished wait on a page.
    private func holdsWords(_ page: BookPageKind) -> Bool {
        drafts.values.contains { $0.page.card == page.card && $0.isWriting && !isPutAway($0) }
    }

    /// Another page is up. One that was there only for unfinished words goes once they are finished.
    func turned(from page: BookPageKind) {
        if held.contains(page), !holdsWords(page) { held.remove(page) }
        if page == .letter { day.restsLetter = store.day(date, for: server)?.restsLetter ?? false }
        for id in answerIDs(on: page) { exchange.byHand[id] = nil }
    }

    /// What the day's book has for a page. Another day's book has nothing for this one.
    func card(on page: BookPageKind) -> BookToday.Card? {
        book?.date == date ? book?.cards?.first { $0.id == page.card } : nil
    }

    /// Until the Mac has heard of the pause, any question it wrote may be about her, and this phone can't tell.
    private var mayBeAboutHer: Bool { isHerPaused && book?.herPaused == false }

    /// The questions a page may ask, the day's own first.
    func questions(on page: BookPageKind) -> [String] {
        guard let card = card(on: page) else { return [] }
        if [.question, .us].contains(page), mayBeAboutHer { return [] }
        return ([card.question] + (page == .question ? card.altQuestions ?? [] : [])).compactMap { $0 }.filter { !$0.isBlank }
    }

    /// Where the book opens: on its last page once he has finished the morning.
    var startPage: BookPageKind {
        let isFinished = day.reachedClose && (day.isLit || day.answers.hasWords)
        return isFinished && pages.contains(.close) ? .close : pages[0]
    }

    /// The book was opened: its pages belong to today from here on. Words he hasn't finished keep their own day.
    func open() {
        let today = Self.day(of: now(), in: calendar)
        if !isOpen || date != today {
            date = today
            exchange.dayTurned()
            leaveQuestion()
            held = []
            hasLandedObject = false
            reload()
            store.clean(before: BookStore.weekBefore(today), for: server)
            for (page, draft) in drafts {
                // An empty field belongs to the day it is used, not the day it was opened. A question belongs to its day.
                if draft.isInHand, draft.text.isBlank, draft.original?.isEmpty != false, page.card != "question" {
                    draft.date = today
                } else if !(draft.isInHand && draft.original?.isEmpty == false) && (draft.text.isBlank || !draft.hasChanges) {
                    drafts[page] = nil
                }
            }
        }
        if !isOpen {
            isOpen = true
            exchange.open()
            restoreDrafts()
        }
        offerFields()
    }

    /// He signed out of a server or removed it. Signing out keeps a week of days: it is still his phone.
    static func forget(
        server: URL, keepsRecentDays: Bool, store: BookStore = BookStore(), now: Date = Date(), calendar: Calendar = .autoupdatingCurrent
    ) {
        BookExchange.signedOut(of: server)
        store.forget(for: server, keepingSince: keepsRecentDays ? BookStore.weekBefore(day(of: now, in: calendar)) : nil)
    }

    /// Shows the day as it is on disk.
    private func reload() {
        day = store.day(date, for: server) ?? BookStore.Day(answers: BookAnswers(date: date))
        settleRoom()
    }

    func reachedClose() {
        day.reachedClose = true
        store.markReachedClose(date, for: server)
    }

    /// A page makes its entrance once a day (`BookEntrance`).
    func hasEntered(_ page: BookPageKind) -> Bool { day.entered.contains(page.rawValue) }
    func entered(_ page: BookPageKind) {
        guard !hasEntered(page) else { return }
        day.entered.append(page.rawValue)
        store.markEntered(page, on: date, for: server)
    }

    /// Days with a lantern, this one included.
    var lanterns: Int {
        guard let book else { return isLit ? 1 : 0 }
        // A book from an earlier day counts the days before that one.
        let earlier = book.lanterns + (book.date != date && book.lit == true ? 1 : 0)
        return earlier + (isLit ? 1 : 0)
    }

    /// The server has something from this day.
    var isLit: Bool { day.isLit || (book?.date == date && book?.lit == true) }

    /// Today's lantern as the pages before the last one show it: only once he has seen it lit there.
    var hangsTodaysLantern: Bool { isLit && hasEntered(.close) }
    var lanternsHung: Int { hangsTodaysLantern || !isLit ? lanterns : lanterns - 1 }

    var saving: Saving {
        guard day.answers.hasWords || day.isLit else { return .nothing }
        if day.isSent { return .saved }
        // He emptied it, and the Mac has lost it.
        guard day.needsSending else { return .nothing }
        return isSending ? .sending : exchange.isRefused ? .refused : .waiting
    }

    // MARK: Words

    /// His one line for the day.
    var line: String { day.answers["line"]?.text ?? "" }
    var quickLines: [BookLine] { day.answers["line"]?.lines ?? [] }

    /// What he has saved on a page today.
    func words(on page: BookPageKind) -> String { Self.words(on: page, in: day.answers) ?? "" }

    static func words(on page: BookPageKind, in answers: BookAnswers?) -> String? {
        guard let answer = page.card.flatMap({ answers?[$0] }) else { return nil }
        return page == .followUp ? answer.followUp?.text : answer.text
    }

    /// He finished a page: his words are kept on the phone, then sent. Empty words take the answer back.
    func finish(_ page: BookPageKind, text: String) async {
        guard let card = page.card else { return }
        let question = question(on: page)
        guard keep(on: date, { $0.change(card) { ($0.text, $0.question) = (text, question ?? $0.question) } }) else { return }
        stopWriting(on: page)
        await send()
    }

    /// Adds a quick line to the day and minute it is now, whatever day the page is from.
    func addLine(_ text: String) async {
        let moment = now()
        let draft = Draft(
            page: .close, date: Self.day(of: moment, in: calendar), at: minute(of: moment), original: nil, text: text
        )
        await finish(draft)
    }

    /// Rewrites a quick line of this day, or with no words takes it out.
    func change(_ line: BookLine, to text: String) async {
        let kept = keep(on: date) {
            $0.change("line") { answer in
                guard let index = answer.lines?.firstIndex(where: { $0.id == line.id }) else { return }
                if text.isBlank { answer.lines?.remove(at: index) } else { answer.lines?[index].text = text }
            }
        }
        if kept { await send() }
    }

    func question(on page: BookPageKind) -> String? {
        page == .followUp ? day.followUp : questions(on: page).first
    }

    /// Writes a changed day to the phone. False when it couldn't, and then nothing has changed.
    func keep(on date: String, _ change: (inout BookAnswers) -> Void) -> Bool {
        do {
            let kept = try store.change(date, for: server, change)
            if date == self.date { day = kept }
            settleRoom()
            couldNotKeep = false
            return true
        } catch {
            couldNotKeep = true
            return false
        }
    }

    func send() async {
        await sendWaiting()
        await sendSwitch()
    }

    // MARK: Drafts

    func draft(on page: BookPageKind) -> Draft? { drafts[page] }

    /// Words he hasn't finished are on a page, or a field is in his hands.
    var isWriting: Bool { drafts.values.contains { $0.isWriting && !isPutAway($0) } }

    /// What the last page's field holds: a quick line, or the one line where the one-line page isn't there to.
    var closeDraft: Draft? {
        if let draft = drafts[.close] { return draft }
        guard let draft = drafts[.oneLine], draft.original != "" || draft.hasChanges,
              !pages.contains(.oneLine) || !line.isBlank else { return nil }
        return draft
    }

    /// He is still up and writing past midnight, so coming back to the app must not turn to the new day's page.
    var isUpLate: Bool { isWriting && calendar.component(.hour, from: now()) < 4 }

    /// Opens a page's field, on the words already there. Words he hasn't finished on it stay.
    func write(on page: BookPageKind, replacing line: BookLine? = nil) {
        if let draft = drafts[page], draft.isWriting { return }
        if let line {
            start(Draft(page: page, date: date, at: line.at, line: line.id, original: line.text, text: line.text))
        } else if let card = page.card {
            let text = words(on: page), answer = day.answers[card]
            // Words keep the question they answered.
            let answered = text.isBlank ? nil : page == .followUp ? answer?.followUp?.question : answer?.question
            let draft = Draft(page: page, date: date, original: text, question: answered ?? question(on: page), text: text)
            if page == .question, text.isBlank { draft.lead = servedLead(over: draft.question) }
            start(draft)
        } else {
            start(Draft(page: page, date: date, original: nil))
        }
    }

    func stopWriting(on page: BookPageKind) {
        if let draft = drafts[page] { dropCopies(of: [draft]) }
        drafts[page] = nil
        try? store.save(nil, on: page, for: server)
        offerFields()
    }

    /// Saves a field's words where they belong: the day he began them, and the line they change. Words that came to
    /// the same place meanwhile stay beside them. His first answer to the question asks for the one that follows it.
    func finish(_ draft: Draft) async {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines), original = draft.original ?? ""
        let isNewLetter = draft.page == .letter && !text.isBlank && !letters.contains { $0.date == draft.date }
        let isFirstAnswer = draft.page == .question && draft.date == date && !text.isBlank && questionStage == .asking
        let kept = keep(on: draft.date) { answers in
            guard draft.page == .close else {
                return file(draft, text, in: &answers)
            }
            answers.change("line") { answer in
                var lines = answer.lines ?? []
                if let index = lines.firstIndex(where: { $0.id == draft.line }) {
                    lines[index].text = BookMerge.text(mine: text, saved: lines[index].text, confirmed: original)
                    if lines[index].text.isBlank { lines.remove(at: index) }
                } else if !text.isBlank {
                    lines.append(BookLine(id: draft.line, at: draft.at ?? minute(of: now()), text: text))
                }
                answer.lines = lines
            }
        }
        guard kept else { return }
        if isNewLetter { arrivingLetter = draft.date }
        if isFirstAnswer, let question = draft.question, !question.isBlank { askFollowUp(question, text) }
        if drafts[draft.page] == nil || drafts[draft.page] === draft { stopWriting(on: draft.page) }
        // A line begun after midnight on yesterday's page: the page follows, once nothing else is being written.
        if draft.date > date, !isWriting { open() }
        await send()
    }

    /// Writes down unfinished words now: the app is leaving the screen, or a second has passed.
    func keepDrafts() {
        draftSave?.cancel()
        draftSave = nil
        do {
            var isKept = true
            for draft in putAway where !keepPutAway(draft) { isKept = false }
            for (page, draft) in drafts {
                try store.save(draft.hasChanges && !draft.text.isBlank ? draft.saved : nil, on: page, for: server)
            }
            // One that is back on its page and couldn't be removed then.
            if isOpen { dropCopies(of: Array(drafts.values)) }
            couldNotKeep = !isKept
        } catch {
            couldNotKeep = true
        }
    }

    private func start(_ draft: Draft) {
        follow(draft)
        drafts[draft.page] = draft
    }

    /// Writes its words down soon after they change.
    private func follow(_ draft: Draft) {
        draft.changed = { [weak self, weak draft] before in
            guard let self, let draft else { return }
            // A new quick line begins with its first words. A page's words stay with the page's day, but a one line
            // begun in the morning on last night's page is the morning's.
            if before.isBlank, !draft.text.isBlank, draft.original?.isEmpty != false {
                let moment = now(), today = Self.day(of: moment, in: calendar)
                let isMorning = draft.date < today && calendar.component(.hour, from: moment) >= 4
                if draft.page == .close || (draft.page == .oneLine && isMorning) { draft.date = today }
                draft.at = draft.date == today ? minute(of: moment) : nil
            }
            keepDraftsSoon()
        }
    }

    /// At most one wait at a time, so words that never stop changing are still written every second.
    private func keepDraftsSoon() {
        guard draftSave == nil else { return }
        draftSave = Task { [weak self, wait] in
            guard (try? await wait(Self.draftDelay)) != nil, !Task.isCancelled else { return }
            self?.keepDrafts()
        }
    }

    private func restoreDrafts() {
        for (name, saved) in store.drafts(for: server) {
            guard let page = BookPageKind(rawValue: name), drafts[page] == nil else { continue }
            let draft = restored(saved, on: page)
            // The app may have stopped between keeping the words and clearing the draft.
            if isFinished(draft) {
                try? store.save(nil, on: page, for: server)
                dropCopies(of: [draft])
            } else {
                drafts[page] = draft
            }
        }
        restorePutAway()
    }

    func restored(_ saved: BookStore.Draft, on page: BookPageKind) -> Draft {
        let draft = Draft(
            page: page, date: saved.date ?? date, at: saved.at, line: saved.line ?? UUID().uuidString,
            original: saved.original, question: saved.question, text: saved.text
        )
        (draft.lead, draft.heedsPause) = (saved.lead, saved.heedsPause == true)
        follow(draft)
        return draft
    }

    /// Each page has its field, once the book is open.
    func offerFields() {
        guard isOpen else { return }
        settlePutAway()
        offerTheLine()
        for page in [BookPageKind.question, .us, .letter] where page != .letter || !isHerPaused {
            if !held.contains(page), holdsWords(page) { held.insert(page) }
            offerField(on: page, isOpen: day.answers[page.card ?? ""]?.hasWords != true && !questions(on: page).isEmpty)
        }
        offerField(on: .followUp, isOpen: questionStage == .followUp)
    }

    /// Gives a page its empty field while it asks something, and takes it away once that is answered. An empty field
    /// follows the book when its question changes there, but not while it is in his hands.
    private func offerField(on page: BookPageKind, isOpen: Bool) {
        guard let draft = drafts[page] else {
            if isOpen { write(on: page) }
            return
        }
        guard draft.original == "", draft.text.isBlank, !draft.isInHand else { return }
        guard isOpen else { return drafts[page] = nil }
        let questions = page == .followUp ? [day.followUp].compactMap { $0 } : questions(on: page)
        if !questions.contains(draft.question ?? "") { draft.question = questions.first }
        guard page == .question else { return }
        let lead = servedLead(over: draft.question)
        if draft.lead != lead { draft.lead = lead }
    }

    /// The one-line page has a field to speak into while the day has no line, and none once it has.
    private func offerTheLine() {
        let draft = drafts[.oneLine]
        if line.isBlank, draft == nil { write(on: .oneLine) }
        if !line.isBlank, let draft, draft.original == "", !draft.isWriting { drafts[.oneLine] = nil }
    }

    func minute(of moment: Date) -> String {
        let time = calendar.dateComponents([.hour, .minute], from: moment)
        return String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
    }

    // MARK: Taking back

    /// Takes a page's words back, here and in the journal. His answer takes the one after it along, finished or not.
    func takeBack(_ page: BookPageKind) async {
        guard let card = page.card else { return }
        let kept = keep(on: date) {
            $0.change(card) {
                if page != .followUp { $0.text = "" }
                $0.followUp?.text = ""
                if page == .letter { $0.opens = nil }
            }
        }
        guard kept else { return }
        if page == .letter { exchange.letterTakenBack(on: date) }
        // It stays under his hands even when the day's book has no question for it.
        held.insert(page == .followUp ? .question : page)
        if page == .question {
            stopListening()
            if drafts[.followUp]?.date == date {
                drafts[.followUp] = nil
                try? store.save(nil, on: .followUp, for: server)
            }
            setFollowUp(nil, isLeft: false)
        }
        offerFields()
        await send()
    }

    private static func day(of date: Date, in calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let day = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }
}

/// Keeps a server's book in step while its screens are up: at launch, when he comes back, and when the network does.
struct BookSync: ViewModifier {
    let model: BookModel
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task { await model.returned() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await model.returned() } } else { model.keepDrafts() }
            }
            .onChange(of: NetworkPathMonitor.shared.changeCount) {
                if NetworkPathMonitor.shared.isSatisfied { Task { await model.returned() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: .goalsSaidHerPaused).receive(on: DispatchQueue.main)) { note in
                guard let server = note.object as? URL else { return }
                Task { await model.goalsSaidHerPaused(on: server) }
            }
            .onDisappear { model.stop() }
    }
}
