import SwiftUI

/// One server's book: the day it is open on, what he wrote, and what the server has of it. His words are on the
/// phone before they are sent, and a day waits there until the server says it is saved.
@MainActor @Observable
final class BookModel {
    /// How long new words may wait before they are written down as a draft.
    static let draftDelay = Duration.seconds(1)

    /// Words being written on a page, in their own object so that typing redraws only the field.
    @MainActor @Observable
    final class Draft: Identifiable {
        /// Where they will be saved: `.close` is a quick line.
        let page: BookPageKind
        /// The quick line they replace.
        let replacing: BookLine?
        var text: String { didSet { if text != oldValue { changed() } } }
        @ObservationIgnored fileprivate var changed: () -> Void = {}

        init(page: BookPageKind, replacing: BookLine? = nil, text: String = "") {
            (self.page, self.replacing, self.text) = (page, replacing, text)
        }
    }

    /// Where the day's words are.
    enum Saving: Equatable {
        case nothing, sending, waiting, saved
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
    /// The server has no book, so there is nothing to send to until the next launch.
    @ObservationIgnored private var isMissing = false
    /// Its screens are gone, perhaps for another server's: nothing more is asked for.
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var refreshing: String?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var sendAgain = false
    @ObservationIgnored private var isSendingSwitch = false
    @ObservationIgnored private var draftSave: Task<Void, Never>?

    @ObservationIgnored private let server: URL
    @ObservationIgnored private let client: any BookServing
    @ObservationIgnored private let store: BookStore
    @ObservationIgnored private let settings: BookSettings
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let now: () -> Date

    init(
        server: URL, client: (any BookServing)? = nil, store: BookStore = BookStore(), settings: BookSettings = BookSettings(),
        calendar: Calendar = .autoupdatingCurrent, now: @escaping () -> Date = { Date() }
    ) {
        self.server = server
        self.client = client ?? APIClient(baseURL: server)
        (self.store, self.settings, self.calendar, self.now) = (store, settings, calendar, now)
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

    /// The book was opened: its pages belong to today from here on.
    func open() {
        let today = Self.day(of: now(), in: calendar)
        if !isOpen || date != today {
            date = today
            day = store.day(today, for: server) ?? BookStore.Day(answers: BookAnswers(date: today))
            store.clean(before: today, for: server)
        }
        if !isOpen {
            isOpen = true
            if book == nil, !isMissing { book = store.book(for: server) }
            restoreDrafts()
        }
        offerTheLine()
    }

    func reachedClose() {
        day.reachedClose = true
        store.markReachedClose(date, for: server)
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
        return isSending ? .sending : .waiting
    }

    // MARK: Words

    /// His one line for the day.
    var line: String { day.answers["line"]?.text ?? "" }
    var quickLines: [BookLine] { day.answers["line"]?.lines ?? [] }

    /// He finished a page: his words are kept on the phone, then sent. Empty words take the answer back.
    func finish(_ page: BookPageKind, text: String) async {
        guard let card = page.card else { return }
        let asked = book?.date == date ? book?.cards?.first { $0.id == card }?.question : nil
        guard keep({ $0.change(card) { ($0.text, $0.question) = (text, asked ?? $0.question) } }) else { return }
        stopWriting(on: page)
        await sendWaiting()
    }

    /// Adds a quick line to the day and minute it is now, whatever day the page is from.
    func addLine(_ text: String) async {
        let moment = now(), today = Self.day(of: moment, in: calendar)
        let time = calendar.dateComponents([.hour, .minute], from: moment)
        let line = BookLine(at: String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0), text: text)
        guard keep(on: today, { $0.change("line") { $0.lines = ($0.lines ?? []) + [line] } }) else { return }
        stopWriting(on: .close)
        // The page it was added on was yesterday's.
        if today != date, !isWriting { open() }
        await sendWaiting()
    }

    /// Rewrites a quick line of this day, or with no words takes it out.
    func change(_ line: BookLine, to text: String) async {
        let kept = keep {
            $0.change("line") { answer in
                guard let index = answer.lines?.firstIndex(where: { $0.id == line.id }) else { return }
                if text.isBlank { answer.lines?.remove(at: index) } else { answer.lines?[index].text = text }
            }
        }
        guard kept else { return }
        stopWriting(on: .close)
        await sendWaiting()
    }

    /// Writes a changed day to the phone. False when it couldn't, and then nothing has changed.
    private func keep(on date: String? = nil, _ change: (inout BookAnswers) -> Void) -> Bool {
        let date = date ?? self.date
        let before = date == self.date ? day.answers : store.answers(for: server, date: date) ?? BookAnswers(date: date)
        var after = before
        change(&after)
        couldNotKeep = false
        guard after != before else { return true }
        do {
            try store.save(after, for: server)
        } catch {
            couldNotKeep = true
            return false
        }
        if date == self.date {
            day.answers = after
            day.isSent = false
        }
        return true
    }

    // MARK: Drafts

    func draft(on page: BookPageKind) -> Draft? { drafts[page] }

    /// Words he hasn't finished are on a page.
    var isWriting: Bool { drafts.values.contains { !$0.text.isBlank } }

    /// He is still up and writing past midnight, so coming back to the app must not turn to the new day's page.
    var isUpLate: Bool { isWriting && calendar.component(.hour, from: now()) < 4 }

    /// Opens a page's field, on the words already there.
    func write(on page: BookPageKind, replacing line: BookLine? = nil) {
        start(Draft(page: page, replacing: line, text: line?.text ?? page.card.flatMap { day.answers[$0]?.text } ?? ""))
    }

    func stopWriting(on page: BookPageKind) {
        drafts[page] = nil
        store.save(nil, on: page, for: server)
        offerTheLine()
    }

    /// Saves a field's words where they belong.
    func finish(_ draft: Draft) async {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.page != .close {
            await finish(draft.page, text: text)
        } else if let line = draft.replacing, quickLines.contains(where: { $0.id == line.id }) {
            await change(line, to: text)
        } else {
            await addLine(text)
        }
    }

    /// Writes down unfinished words now: the app is leaving the screen.
    func keepDrafts() {
        draftSave?.cancel()
        draftSave = nil
        for (page, draft) in drafts {
            let isEmpty = draft.text.isBlank
            store.save(isEmpty ? nil : BookStore.Draft(text: draft.text, replacing: draft.replacing), on: page, for: server)
        }
    }

    private func start(_ draft: Draft) {
        draft.changed = { [weak self] in self?.keepDraftsSoon() }
        drafts[draft.page] = draft
    }

    /// At most one wait at a time, so words that never stop changing are still written every second.
    private func keepDraftsSoon() {
        guard draftSave == nil else { return }
        draftSave = Task { [weak self] in
            try? await Task.sleep(for: Self.draftDelay)
            guard !Task.isCancelled else { return }
            self?.keepDrafts()
        }
    }

    private func restoreDrafts() {
        for (name, saved) in store.drafts(for: server) {
            guard let page = BookPageKind(rawValue: name), drafts[page] == nil else { continue }
            let line = saved.replacing.flatMap { old in quickLines.first { $0 == old } }
            // The app may have stopped between keeping the words and clearing the draft.
            let isKept = page == .close ? quickLines.contains { $0.text == saved.text }
                : page.card.flatMap { day.answers[$0]?.text } == saved.text
            if isKept { store.save(nil, on: page, for: server) } else {
                start(Draft(page: page, replacing: line, text: saved.text))
            }
        }
    }

    /// The one-line page always has a field to speak into while it has no line.
    private func offerTheLine() {
        if isOpen, line.isBlank, drafts[.oneLine] == nil { write(on: .oneLine) }
    }

    // MARK: The server

    /// Reads the book, then sends what waits. For launch, coming back to the app, and the network's return.
    func sync() async {
        isStopped = false
        await refresh()
        await sendWaiting()
        await sendSwitch()
    }

    func refresh() async {
        let date = date
        guard !isMissing, !isStopped, refreshing != date else { return }
        refreshing = date
        defer { if refreshing == date { refreshing = nil } }
        do {
            var book = try await client.bookToday(date: date)
            guard !Task.isCancelled, !isStopped, date == self.date else { return }
            book.date = date
            self.book = book
            store.save(book, for: server)
        } catch APIError.http(statusCode: 404, _) {
            guard !Task.isCancelled, !isStopped else { return }
            isMissing = true
            book = nil
            store.save(nil, for: server)
        } catch {}
    }

    /// Sends every day the server doesn't have, oldest first, one at a time. Words changed during a send go after it.
    func sendWaiting() async {
        guard !isMissing, !isStopped else { return }
        if let sending {
            sendAgain = true
            return await sending.value
        }
        guard !store.unsent(for: server).isEmpty else { return }
        isSending = true
        let task = Task { await sendAll() }
        sending = task
        await task.value
    }

    private func sendAll() async {
        var hasSent = false
        repeat {
            sendAgain = false
            for day in store.unsent(for: server) {
                do {
                    try await client.fileBook(day)
                    // Even after a cancel: the server has it.
                    store.markSent(day, for: server)
                    hasSent = true
                    savedCount += 1
                    if day.date == date, let kept = store.day(date, for: server) {
                        (self.day.isSent, self.day.isLit) = (kept.isSent, kept.isLit)
                    }
                } catch APIError.network {
                    break
                } catch {
                    // This day waits; another may still go.
                }
                if Task.isCancelled { break }
            }
        } while sendAgain && !Task.isCancelled
        sending = nil
        isSending = false
        // A day that waited has its lantern now.
        if hasSent, !Task.isCancelled { await refresh() }
    }

    /// Tells the Mac whether the app opens on the book, until it has heard the latest.
    func sendSwitch() async {
        guard hasPages, !isSendingSwitch else { return }
        isSendingSwitch = true
        defer { isSendingSwitch = false }
        while !isStopped, let isOn = settings.switchToSend(for: server) {
            guard (try? await client.setBookOn(isOn)) != nil else { return }
            settings.macHas(isOn, for: server)
        }
    }

    /// The server's screens are gone: the next server's sign-in must never carry this one's requests.
    func stop() {
        keepDrafts()
        isStopped = true
        sending?.cancel()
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
