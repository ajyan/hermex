import Foundation
import Observation

/// What passes between one server and this phone's days: it reads the book, sends the days that wait, and tells the
/// Mac where its switch is. The days themselves are in `BookStore`.
@MainActor @Observable
final class BookExchange {
    /// A day the Mac refused is left alone this long, unless he changes it.
    static let refusalRest: TimeInterval = 3600

    /// The last book it sent, or the one kept from before.
    private(set) var book: BookToday?
    private(set) var isSending = false
    /// Goes up each time the server takes something, for the haptic.
    private(set) var savedCount = 0
    /// Whether the Mac answered the last send, with a refusal.
    private(set) var isRefused = false
    /// The answers he changed that the Mac left as he had changed them there (`BookByHand.swift`), and whether his new
    /// words are there beside them. Until he turns their page, or changes one again.
    var byHand: [String: Bool] = [:]
    /// Everything about her is paused, by his choice here or on the Mac.
    private(set) var isHerPaused: Bool
    /// Choices of when a letter opens that the Mac hasn't heard, by the letter's day.
    private var choices: [String: BookStore.Choice] = [:]
    /// Ones it has heard since it last sent her room.
    private var heardChoices: [String: BookStore.Choice] = [:]
    @ObservationIgnored private var hasReadChoices = false
    @ObservationIgnored private var isSendingChoices = false
    @ObservationIgnored private var isSendingPause = false
    /// The days the Mac answered with a refusal since the app opened, as they were, and when.
    @ObservationIgnored private var refusals: [String: (answers: BookAnswers?, at: Date)] = [:]
    /// The server has no book right now, so there is nothing to send to. Every sync asks again.
    @ObservationIgnored private var isMissing = false
    /// Its screens are gone, perhaps for another server's: nothing more is asked for.
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var refreshing: (date: String, task: Task<Void, Never>)?
    /// Goes up as a filing leaves and as it ends, however it ends, and as a read is taken in. A read counts only if this
    /// stood still from its leaving to its answer, so an older state of the server never lands after a newer one.
    @ObservationIgnored private var exchanges = 0
    /// Goes up with each read that counted.
    @ObservationIgnored private var readsTaken = 0
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var sendAgain = false
    @ObservationIgnored private var isSendingSwitch = false

    /// The day the pages belong to.
    @ObservationIgnored var pageDate: () -> String = { "" }
    /// The minute it is, for words that become a line of their own.
    @ObservationIgnored var minute: () -> String = { "" }
    /// The page's day changed on disk.
    @ObservationIgnored var dayChanged: () -> Void = {}
    /// The book or the day may ask for something else now.
    @ObservationIgnored var offerFields: () -> Void = {}

    @ObservationIgnored private let server: URL
    @ObservationIgnored private let client: any BookServing
    @ObservationIgnored private let store: BookStore
    @ObservationIgnored private let settings: BookSettings
    @ObservationIgnored private let now: () -> Date
    /// The sign-in this book belongs to.
    @ObservationIgnored private let session: Int
    /// Counts the times each server was signed out of, so that nothing still under way writes for it afterwards.
    private static var signOuts: [URL: Int] = [:]

    init(server: URL, client: any BookServing, store: BookStore, settings: BookSettings, now: @escaping () -> Date) {
        (self.server, self.client, self.store, self.settings, self.now) = (server, client, store, settings, now)
        isHerPaused = settings.isHerPaused(for: server)
        session = Self.signOuts[server, default: 0]
    }

    private var date: String { pageDate() }

    /// Its screens are gone, or he signed out: nothing more is sent, and no late answer is written down.
    var isOver: Bool { isStopped || session != Self.signOuts[server, default: 0] }

    /// Nothing still under way writes for this server any more.
    static func signedOut(of server: URL) { signOuts[server, default: 0] += 1 }

    /// The book as it was kept, until the server answers.
    func open() {
        if book == nil { book = store.book(for: server) }
        if !hasReadChoices {
            hasReadChoices = true
            choices = store.openings(for: server)
        }
    }

    /// The pages are for another day, which the Mac has refused nothing of.
    func dayTurned() { (isRefused, byHand) = (false, [:]) }

    /// Whether coming back to the app reads the book: it is on, or something waits to be sent, or everything about her
    /// is paused, which the deck, goals and reminders follow until the Mac says otherwise.
    var readsOnReturn: Bool {
        settings.opensOnBook(for: server) || settings.switchToSend(for: server) != nil || isHerPaused
            || settings.herPausedToSend(for: server) != nil || !choices.isEmpty || !store.unsent(for: server).isEmpty
    }

    /// Its screens are there, and the server is asked again.
    func resume() {
        isStopped = false
        isMissing = false
        open()
    }

    /// Reads the book, then sends what waits.
    func sync() async {
        resume()
        await refresh()
        await sendWaiting()
        await sendChoices()
        await sendHerPause()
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

    /// Reads a day the Mac has just changed. A read already under way is from before, and one that a filing overtakes
    /// says nothing, so it is asked for until an answer counts, or none comes.
    func readAgain() async {
        while !isOver, !isMissing {
            if let sending { await sending.value }
            if let old = refreshing {
                await old.task.value
                if refreshing?.task == old.task { refreshing = nil }
            }
            let leaving = exchanges, taken = readsTaken
            await refresh()
            if readsTaken > taken || (exchanges == leaving && !isSending) { return }
        }
    }

    private func read(_ date: String) async {
        let leaving = exchanges
        do {
            var book = try await client.bookToday(date: date)
            guard !Task.isCancelled, !isOver, date == self.date else { return }
            let isCurrent = leaving == exchanges && !isSending
            guard isCurrent || self.book == nil else { return }
            book.date = date
            // Her room is only put away. It is there again the moment he resumes, with the Mac or without.
            if book.herPaused == true { book.room = self.book?.room }
            for letter in book.room ?? [] where isCurrent && book.herPaused != true { heardChoices[letter.date ?? ""] = nil }
            self.book = book
            store.save(book, for: server)
            if isCurrent { readsTaken += 1 }
            if isCurrent, let isPaused = book.herPaused {
                settings.macSaysHerPaused(isPaused, for: server)
                isHerPaused = settings.isHerPaused(for: server)
            }
            if isCurrent, case .known(let saved) = book.saved {
                exchanges += 1
                try store.adopt(saved, on: date, at: minute(), for: server)
                dayChanged()
            }
            offerFields()
        } catch APIError.http(statusCode: 404, _) {
            guard !Task.isCancelled, !isOver else { return }
            // It may be running something older for a while. The book it once gave stays, and his words wait.
            isMissing = true
            isRefused = false
        } catch {}
    }

    /// The days to send now, the newest first, so that today never waits behind one that is stuck. A day the Mac
    /// refused rests for an hour. One that found no Mac goes at every return.
    private var due: [String] {
        store.unsent(for: server).reversed().filter { day in
            guard let refusal = refusals[day.date], day.isSame(as: refusal.answers) else { return true }
            return !(0..<Self.refusalRest).contains(now().timeIntervalSince(refusal.at))
        }.map(\.date)
    }

    /// Sends the days that are due, one at a time. Words changed during a send go after it.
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
        guard !due.isEmpty else { return }
        isSending = true
        let task = Task { await sendAll() }
        sending = task
        await task.value
    }

    private func sendAll() async {
        let before = savedCount
        repeat {
            sendAgain = false
            for date in due where !isOver {
                let answers = store.answers(for: server, date: date)
                do {
                    refusals[date] = nil
                    try await send(date)
                    if date == self.date { isRefused = false }
                } catch let error where Self.isAway(error) {
                    if date == self.date { isRefused = false }
                    break
                } catch {
                    // This day waits; another may still go.
                    refusals[date] = (answers, now())
                    if date == self.date { isRefused = true }
                }
            }
        } while sendAgain && !isOver
        sending = nil
        isSending = false
        // A day that waited has its lantern now, and a hard line may have changed what the book asks.
        if savedCount > before, !isOver { await readAgain() }
    }

    /// Sends one day, joining it with the server's words first when those are new here.
    private func send(_ date: String) async throws {
        for _ in 0..<3 {
            guard let day = store.day(date, for: server), day.needsSending else { return }
            store.willSend(day.answers, for: server)
            exchanges += 1
            defer { exchanges += 1 }
            do {
                let revision = try await client.fileBook(day.answers, base: day.rev)
                guard !isOver else { return }
                store.confirm(day.answers, as: revision, isFiled: true, for: server)
                savedCount += 1
                if date == self.date {
                    dayChanged()
                    await hear(revision, of: day)
                }
                return
            } catch BookFileError.changed(let saved) {
                guard !isOver else { return }
                try store.adopt(saved, on: date, at: minute(), for: server)
                if date == self.date {
                    dayChanged()
                    offerFields()
                }
            } catch BookFileError.unfiled(let revision) {
                guard !isOver else { return }
                store.confirm(day.answers, as: revision, isFiled: false, for: server)
                if date == self.date { dayChanged() }
                throw BookFileError.unfiled(revision)
            }
        }
        throw BookFileError.changed(nil)
    }

    /// Finds which of the answers he changed the Mac left as he had changed them there. It counts the lines without
    /// saying which, one he isn't editing each time too, so it is asked once more: one he just changed isn't counted again.
    private func hear(_ revision: BookRevision, of day: BookStore.Day) async {
        let changed = day.answers.changed(since: day.confirmed)
        for id in changed.keys where byHand[id] != nil { byHand[id] = nil }
        guard let left = revision.byHand else { return }
        let lines = changed.filter { !BookAnswers.ownFiles.contains($0.key) }
        for (id, change) in changed where left.pages.contains(id) && change != .gone { byHand[id] = change == .reworded }
        guard left.lines > 0, !lines.isEmpty,
              let again = try? await client.fileBook(day.answers, base: revision.rev), !isOver, date == day.answers.date,
              left.lines - (again.byHand?.lines ?? 0) == lines.count else { return }
        for (id, change) in lines where change != .gone { byHand[id] = change == .reworded }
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
        guard book != nil, !isMissing, !isSendingSwitch else { return }
        isSendingSwitch = true
        defer { isSendingSwitch = false }
        while !isOver, let isOn = settings.switchToSend(for: server) {
            guard (try? await client.setBookOn(isOn)) != nil else { return }
            guard !isOver else { return }
            settings.macHas(isOn, for: server)
        }
    }

    // MARK: Her letters

    /// What he last chose for a letter, until a book from the Mac says it too.
    func choice(for date: String) -> BookStore.Choice? { choices[date] ?? heardChoices[date] }

    /// Keeps a choice for a letter the Mac has, for `sendChoices`. False when this phone couldn't write it down, and
    /// then nothing has changed.
    func keep(_ opens: BookOpening?, for date: String) -> Bool {
        open()
        var kept = choices
        kept[date] = .init(opens: opens)
        guard (try? store.save(openings: kept, for: server)) != nil else { return false }
        choices = kept
        return true
    }

    /// He took a day's letter back.
    func letterTakenBack(on date: String) {
        guard book?.room?.contains(where: { $0.date == date }) == true else { return }
        book?.room?.removeAll { $0.date == date }
        store.save(book, for: server)
    }

    /// Sends the choices the Mac hasn't heard, each once. One that fails waits for the next sync.
    func sendChoices() async {
        guard book != nil, !isMissing, !isSendingChoices else { return }
        isSendingChoices = true
        defer { isSendingChoices = false }
        var tried: [String: BookStore.Choice] = [:], hasSent = false
        while !isOver, let (date, choice) = choices.filter({ tried[$0.key] != $0.value }).max(by: { $0.key < $1.key }) {
            tried[date] = choice
            exchanges += 1
            do {
                defer { exchanges += 1 }
                let revision = try await client.setLetterOpening(date: date, opens: choice.opens)
                guard !isOver else { return }
                hasSent = true
                heardChoices[date] = choice
                drop(choice, for: date)
                if let rev = revision.rev, let day = store.day(date, for: server), day.rev != rev { await readBack(date) }
            } catch APIError.http(statusCode: 404, _) {
                // There is no such letter any more.
                guard !isOver else { return }
                drop(choice, for: date)
            } catch {
                if Self.isAway(error) { break }
            }
        }
        if hasSent, !isOver { await refresh() }
    }

    /// A choice made meanwhile stays, to be sent.
    private func drop(_ choice: BookStore.Choice, for date: String) {
        guard choices[date] == choice else { return }
        choices[date] = nil
        try? store.save(openings: choices, for: server)
    }

    /// The Mac gave a day this phone holds a new revision. It is taken with the day's words, never alone: another phone
    /// may have written some since, and the bare revision would let the next filing go over them. Words sent during the
    /// read are newer than its answer, so it is read again.
    private func readBack(_ date: String) async {
        while !isOver {
            let leaving = exchanges
            // A day being sent brings its own revision.
            guard let book = try? await client.bookToday(date: date), !isOver, !isSending else { return }
            guard leaving == exchanges else { continue }
            guard case .known(let saved?) = book.saved else { return }
            try? store.adopt(saved, on: date, at: minute(), for: server)
            if date == self.date { dayChanged() }
            return
        }
    }

    /// He paused or resumed the pages about her, which holds here from now on.
    func pauseHer(_ isPaused: Bool) {
        settings.pauseHer(isPaused, for: server)
        isHerPaused = isPaused
    }

    /// Tells the Mac about the pause, until it has heard the latest, and reads what it leaves.
    func sendHerPause() async {
        guard book != nil, !isMissing, !isSendingPause else { return }
        isSendingPause = true
        defer { isSendingPause = false }
        var hasSent = false
        while !isOver, let isPaused = settings.herPausedToSend(for: server) {
            exchanges += 1
            let isHeard = (try? await client.setHerPaused(isPaused)) != nil
            exchanges += 1
            guard isHeard, !isOver else { break }
            settings.macHasHerPaused(isPaused, for: server)
            hasSent = true
        }
        guard hasSent, !isOver else { return }
        await refresh()
        // A read already under way was from before.
        if book?.herPaused != isHerPaused, !isOver { await refresh() }
    }

    func stop() {
        isStopped = true
        sending?.cancel()
        refreshing?.task.cancel()
        refreshing = nil
    }
}
