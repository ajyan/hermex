import SwiftUI

/// One server's book: the day it is open on, what he wrote, and what the server has of it. His words are on the
/// phone before they are sent, and a day waits there until the server says it is saved.
@MainActor @Observable
final class BookModel {
    /// How long new words may wait before they are written down as a draft.
    static let draftDelay = Duration.seconds(1)

    /// Words being written on a page, in their own object so that typing redraws only the field. They belong to the
    /// day they were begun on, wherever the pages are by the time he finishes.
    @MainActor @Observable
    final class Draft: Identifiable {
        /// Where they will be saved: `.close` is a quick line.
        let page: BookPageKind
        fileprivate(set) var date: String
        /// The minute he began them.
        fileprivate(set) var at: String?
        /// The quick line they are, or would change.
        let line: String
        /// The words they change, nil for a new quick line.
        let original: String?
        /// The question they answer.
        let question: String?
        var text: String { didSet { if text != oldValue { changed(oldValue) } } }
        /// The field has the keyboard or the microphone, so it must not go away.
        @ObservationIgnored var isInHand = false
        @ObservationIgnored fileprivate var changed: (String) -> Void = { _ in }

        fileprivate init(
            page: BookPageKind, date: String, at: String? = nil, line: String = UUID().uuidString, original: String? = "",
            question: String? = nil, text: String = ""
        ) {
            (self.page, self.date, self.at, self.line) = (page, date, at, line)
            (self.original, self.question, self.text) = (original, question, text)
        }

        /// He wrote something here that isn't saved.
        var hasChanges: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines) != (original ?? "") }
        fileprivate var isWriting: Bool { isInHand || (hasChanges && !text.isBlank) }

        /// "From yesterday, 11:50 PM" on a later day's page, else nil.
        func label(on today: String, locale: Locale = .current) -> String? {
            guard date < today else { return nil }
            let style = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
            guard let begun = try? Date(date, strategy: style) else { return nil }
            var words = Date.FormatStyle.dateTime.month(.wide).day().locale(locale)
            words.timeZone = .gmt
            let day = date == BookStore.dayBefore(today) ? "yesterday" : begun.formatted(words)
            return "From \(day)" + (at.map { ", \(BookLine(at: $0, text: "").time(locale: locale))" } ?? "")
        }
    }

    /// Where the day's words are.
    enum Saving: Equatable {
        /// `waiting` for the Mac to be reached, `refused` when it answered and couldn't file them.
        case nothing, sending, waiting, refused, saved
    }

    /// The day the pages belong to. It changes only when the book is opened again, never under his hands.
    private(set) var date: String
    private(set) var isSending = false
    /// The phone itself couldn't write the last words down. They are still in the field.
    private(set) var couldNotKeep = false
    /// Goes up each time the server takes something, for the haptic.
    private(set) var savedCount = 0
    /// A morning is one line, spoken.
    var oneLineMode: Bool { didSet { settings.setOneLine(oneLineMode, for: server) } }

    private var book: BookToday?
    private var day: BookStore.Day
    private var drafts: [BookPageKind: Draft] = [:]
    /// Whether the Mac answered the last send, with a refusal.
    private var isRefused = false
    /// The server has no book, so there is nothing to send to. Every sync asks again.
    @ObservationIgnored private var isMissing = false
    /// Its screens are gone, perhaps for another server's: nothing more is asked for.
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var refreshing: (date: String, task: Task<Void, Never>)?
    /// Goes up as a filing leaves and as it ends, however it ends, and as a read is taken in. A read counts only if this
    /// stood still from its leaving to its answer, so an older state of the server never lands after a newer one.
    @ObservationIgnored private var exchanges = 0
    /// The Mac has said where its switch is since the app opened.
    @ObservationIgnored private var hasHeardSwitch = false
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var sendAgain = false
    @ObservationIgnored private var isSendingSwitch = false
    @ObservationIgnored private(set) var draftSave: Task<Void, Never>?

    @ObservationIgnored private let server: URL
    @ObservationIgnored private let client: any BookServing
    @ObservationIgnored private let store: BookStore
    @ObservationIgnored private let settings: BookSettings
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let wait: (Duration) async throws -> Void
    /// The sign-in this book belongs to.
    @ObservationIgnored private let session: Int
    /// Counts the times each server was signed out of, so that nothing still under way writes for it afterwards.
    private static var signOuts: [URL: Int] = [:]

    init(
        server: URL, client: (any BookServing)? = nil, store: BookStore = BookStore(), settings: BookSettings = BookSettings(),
        calendar: Calendar = .autoupdatingCurrent, now: @escaping () -> Date = { Date() },
        wait: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.server = server
        self.client = client ?? APIClient(baseURL: server)
        (self.store, self.settings, self.calendar, self.now, self.wait) = (store, settings, calendar, now, wait)
        session = Self.signOuts[server, default: 0]
        let date = Self.day(of: now(), in: calendar)
        self.date = date
        day = BookStore.Day(answers: BookAnswers(date: date))
        oneLineMode = settings.isOneLine(for: server)
    }

    // MARK: Pages

    /// Whether the server has the book. Until it has answered once, only the opening page shows.
    var hasPages: Bool { book != nil }

    /// The pages in order.
    var pages: [BookPageKind] {
        guard hasPages else { return [.opening] }
        return [oneLineMode ? .oneLine : .opening, .close]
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
            isRefused = false
            reload()
            store.clean(before: BookStore.weekBefore(today), for: server)
            for (page, draft) in drafts {
                // An empty field belongs to the day it is used, not the day it was opened.
                if draft.isInHand, draft.text.isBlank, draft.original?.isEmpty != false, page != .question {
                    draft.date = today
                } else if !(draft.isInHand && draft.original?.isEmpty == false) && (draft.text.isBlank || !draft.hasChanges) {
                    drafts[page] = nil
                }
            }
        }
        if !isOpen {
            isOpen = true
            if book == nil, !isMissing { book = store.book(for: server) }
            restoreDrafts()
        }
        offerTheLine()
    }

    /// He signed out of a server or removed it. Signing out keeps a week of days: it is still his phone.
    static func forget(
        server: URL, keepsRecentDays: Bool, store: BookStore = BookStore(), now: Date = Date(), calendar: Calendar = .autoupdatingCurrent
    ) {
        signOuts[server, default: 0] += 1
        store.forget(for: server, keepingSince: keepsRecentDays ? BookStore.weekBefore(day(of: now, in: calendar)) : nil)
    }

    /// Its screens are gone, or he signed out: nothing more is sent, and no late answer is written down.
    private var isOver: Bool { isStopped || session != Self.signOuts[server, default: 0] }

    /// Shows the day as it is on disk.
    private func reload() {
        day = store.day(date, for: server) ?? BookStore.Day(answers: BookAnswers(date: date))
    }

    func reachedClose() {
        day.reachedClose = true
        store.markReachedClose(date, for: server)
    }

    /// He turned past the first page.
    func usedPages() async {
        settings.usedPages(for: server)
        await sendSwitch()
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

    var saving: Saving {
        guard day.answers.hasWords || day.isLit else { return .nothing }
        if day.isSent { return .saved }
        return isSending ? .sending : isRefused ? .refused : .waiting
    }

    // MARK: Words

    /// His one line for the day.
    var line: String { day.answers["line"]?.text ?? "" }
    var quickLines: [BookLine] { day.answers["line"]?.lines ?? [] }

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

    private func question(on page: BookPageKind) -> String? {
        book?.date == date ? book?.cards?.first { $0.id == page.card }?.question : nil
    }

    /// Writes a changed day to the phone. False when it couldn't, and then nothing has changed.
    private func keep(on date: String, _ change: (inout BookAnswers) -> Void) -> Bool {
        do {
            let kept = try store.change(date, for: server, change)
            if date == self.date { day = kept }
            couldNotKeep = false
            return true
        } catch {
            couldNotKeep = true
            return false
        }
    }

    /// He saved something, so the Mac hears that he uses the book.
    private func send() async {
        settings.usedPages(for: server)
        await sendWaiting()
        await sendSwitch()
    }

    // MARK: Drafts

    func draft(on page: BookPageKind) -> Draft? { drafts[page] }

    /// Words he hasn't finished are on a page, or a field is in his hands.
    var isWriting: Bool { drafts.values.contains(where: \.isWriting) }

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
            let text = day.answers[card]?.text ?? ""
            start(Draft(page: page, date: date, original: text, question: question(on: page), text: text))
        } else {
            start(Draft(page: page, date: date, original: nil))
        }
    }

    func stopWriting(on page: BookPageKind) {
        drafts[page] = nil
        try? store.save(nil, on: page, for: server)
        offerTheLine()
    }

    /// Saves a field's words where they belong: the day he began them, and the line they change. Words that came to
    /// the same place meanwhile stay beside them.
    func finish(_ draft: Draft) async {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines), original = draft.original ?? ""
        let kept = keep(on: draft.date) { answers in
            guard draft.page == .close else {
                guard let card = draft.page.card else { return }
                answers.change(card) {
                    $0.text = BookMerge.text(mine: text, saved: $0.text, confirmed: original)
                    $0.question = draft.question ?? $0.question
                }
                return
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
            for (page, draft) in drafts {
                let isKept = draft.hasChanges && !draft.text.isBlank
                try store.save(isKept ? BookStore.Draft(
                    text: draft.text, date: draft.date, at: draft.at, line: draft.line, original: draft.original,
                    question: draft.question
                ) : nil, on: page, for: server)
            }
            couldNotKeep = false
        } catch {
            couldNotKeep = true
        }
    }

    private func start(_ draft: Draft) {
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
        drafts[draft.page] = draft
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
            let draft = Draft(
                page: page, date: saved.date ?? date, at: saved.at, line: saved.line ?? UUID().uuidString,
                original: saved.original, question: saved.question, text: saved.text
            )
            // The app may have stopped between keeping the words and clearing the draft.
            let there = store.answers(for: server, date: draft.date)
            let isKept = page == .close ? there?["line"]?.lines?.contains { $0.id == draft.line && $0.text == draft.text } == true
                : page.card.flatMap { there?[$0]?.text } == draft.text
            if isKept { try? store.save(nil, on: page, for: server) } else { start(draft) }
        }
    }

    /// The one-line page has a field to speak into while the day has no line, and none once it has.
    private func offerTheLine() {
        guard isOpen else { return }
        let draft = drafts[.oneLine]
        if line.isBlank, draft == nil { write(on: .oneLine) }
        if !line.isBlank, let draft, draft.original == "", !draft.isWriting { drafts[.oneLine] = nil }
    }

    private func minute(of moment: Date) -> String {
        let time = calendar.dateComponents([.hour, .minute], from: moment)
        return String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
    }

    // MARK: The server

    /// Reads the book, then sends what waits. For launch, coming back to the app, and the network's return.
    func sync() async {
        isStopped = false
        isMissing = false
        await refresh()
        await sendWaiting()
        await sendSwitch()
    }

    /// Reads the day's book, once however many ask, and joins what the server has of it with what is here.
    func refresh() async {
        let date = date
        if let refreshing, refreshing.date == date { return await refreshing.task.value }
        guard !isMissing, !isOver else { return }
        refreshing?.task.cancel()
        let task = Task { await read(date) }
        refreshing = (date, task)
        await task.value
        if refreshing?.task == task { refreshing = nil }
    }

    private func read(_ date: String) async {
        let leaving = exchanges
        do {
            var book = try await client.bookToday(date: date)
            guard !Task.isCancelled, !isOver, date == self.date else { return }
            let isCurrent = leaving == exchanges && !isSending
            guard isCurrent || self.book == nil else { return }
            book.date = date
            self.book = book
            store.save(book, for: server)
            hasHeardSwitch = true
            if book.on != nil { settings.macIsSet(for: server) }
            if isCurrent, case .known(let saved) = book.saved {
                exchanges += 1
                try store.adopt(saved, on: date, for: server)
                reload()
                offerTheLine()
            }
        } catch APIError.http(statusCode: 404, _) {
            guard !Task.isCancelled, !isOver else { return }
            isMissing = true
            isRefused = true
            // The page he is writing on stays until he is done.
            guard !isWriting else { return }
            book = nil
            store.save(nil, for: server)
        } catch {}
    }

    /// Sends every day the server doesn't have, oldest first, one at a time. Words changed during a send go after it.
    func sendWaiting() async {
        guard !isMissing, !isOver else { return }
        while let sending {
            guard sending.isCancelled else {
                sendAgain = true
                return await sending.value
            }
            // Left over from screens that went away and are back.
            await sending.value
        }
        guard !store.unsent(for: server).isEmpty else { return }
        isSending = true
        let task = Task { await sendAll() }
        sending = task
        await task.value
    }

    private func sendAll() async {
        let before = savedCount
        repeat {
            sendAgain = false
            for date in store.unsent(for: server).map(\.date) where !isOver {
                do {
                    try await send(date)
                    if date == self.date { isRefused = false }
                } catch let error where Self.isAway(error) {
                    isRefused = false
                    break
                } catch {
                    // This day waits; another may still go.
                    if date == self.date { isRefused = true }
                }
            }
        } while sendAgain && !isOver
        sending = nil
        isSending = false
        // A day that waited has its lantern now.
        if savedCount > before, !isOver { await refresh() }
    }

    /// Sends one day, joining it with the server's words first when those are new here.
    private func send(_ date: String) async throws {
        for _ in 0..<3 {
            guard let day = store.day(date, for: server), day.needsSending else { return }
            store.willSend(day.answers, for: server)
            exchanges += 1
            defer { exchanges += 1 }
            do {
                let rev = try await client.fileBook(day.answers, base: day.rev)
                guard !isOver else { return }
                store.confirm(day.answers, rev: rev, isFiled: true, for: server)
                savedCount += 1
                if date == self.date { reload() }
                return
            } catch BookFileError.changed(let saved) {
                guard !isOver else { return }
                try store.adopt(saved, on: date, for: server)
                if date == self.date {
                    reload()
                    offerTheLine()
                }
            } catch BookFileError.unfiled(let rev) {
                guard !isOver else { return }
                store.confirm(day.answers, rev: rev, isFiled: false, for: server)
                if date == self.date { reload() }
                throw BookFileError.unfiled(rev: rev)
            }
        }
        throw BookFileError.changed(nil)
    }

    /// No Mac answered: the network failed, or a tunnel did in its place.
    private static func isAway(_ error: Error) -> Bool {
        switch error {
        case APIError.network: true
        case APIError.http(let status, _): status == 502 || (520...530).contains(status)
        default: false
        }
    }

    /// Tells the Mac whether the app opens on the book, until it has heard the latest.
    func sendSwitch() async {
        guard hasPages, !isSendingSwitch else { return }
        isSendingSwitch = true
        defer { isSendingSwitch = false }
        while !isOver, let isOn = settings.switchToSend(for: server, hasHeard: hasHeardSwitch) {
            guard (try? await client.setBookOn(isOn)) != nil else { return }
            guard !isOver else { return }
            settings.macHas(isOn, for: server)
        }
    }

    /// The server's screens are gone: the next server's sign-in must never carry this one's requests.
    func stop() {
        keepDrafts()
        isStopped = true
        sending?.cancel()
        refreshing?.task.cancel()
        refreshing = nil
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
            .task { await model.sync() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await model.sync() } } else { model.keepDrafts() }
            }
            .onChange(of: NetworkPathMonitor.shared.changeCount) {
                if NetworkPathMonitor.shared.isSatisfied { Task { await model.sync() } }
            }
            .onDisappear { model.stop() }
    }
}
