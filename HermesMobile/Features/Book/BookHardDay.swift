import Foundation

/// What a hard day changes, and what is put away while pages about her are paused.
extension BookModel {
    /// A hard morning: the day's book was made for one, or the Mac heard something hard in his answer.
    var isHardDay: Bool {
        day.isHard || (book?.date == date && book?.cards?.contains { $0.why == "hard" || $0.offerRest == true } == true)
    }

    /// The Mac heard something hard. It may have another question for him now, and lets the letter wait.
    func heardHard() {
        day.isHard = true
        store.markHard(date, for: server)
        Task { await exchange.readAgain() }
    }

    // MARK: Not today

    enum LetterRest {
        /// The page asks for the letter, or has it.
        case none
        /// It asks, and not writing is the first thing offered.
        case offered
        /// He chose that today. The page is there, and asks nothing.
        case taken
    }

    /// On a hard day the letter may wait, until he opens it or has words on it.
    var letterRest: LetterRest {
        guard let draft = draft(on: .letter), draft.date == date, draft.original == "", !held.contains(.letter) else { return .none }
        if day.restsLetter { return .taken }
        return card(on: .letter)?.offerRest == true ? .offered : .none
    }

    /// Not today. Only this phone knows, and only for the day. The page itself changes once it has turned (`turned`).
    func restLetter() { store.markLetterRests(date, for: server) }

    /// He writes to her after all.
    func openLetter() { held.insert(.letter) }

    // MARK: Paused

    /// Words waiting where he can't see them: on her letter, or on a follow-up that may be about her.
    func isPutAway(_ draft: Draft) -> Bool {
        guard isHerPaused else { return false }
        return draft.page == .letter || (draft.page == .followUp && !heedsPause(draft.date))
    }

    private func heedsPause(_ asked: String) -> Bool {
        asked == date ? day.followUpHeedsPause : store.day(asked, for: server)?.followUpHeedsPause == true
    }
}
