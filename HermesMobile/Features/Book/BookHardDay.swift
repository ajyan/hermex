import Foundation

/// What a hard day changes.
extension BookModel {
    /// A hard morning: the day's book was made for one, or the Mac heard something hard in his answer.
    var isHardDay: Bool {
        day.isHard || (book?.date == date && book?.cards?.contains { $0.why == "hard" || $0.offerRest == true } == true)
    }

    /// The Mac heard something hard in the answer of a day. It may have another question for him now, and lets the
    /// letter wait.
    func heardHard(on asked: String) {
        store.markHard(asked, for: server)
        guard asked == date else { return }
        day.isHard = true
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
        return day.isHard || card(on: .letter)?.offerRest == true ? .offered : .none
    }

    /// What the letter's page asks. On a hard day, nothing until he wants to write.
    var letterQuestion: String? { letterRest == .none ? draft(on: .letter)?.question : nil }

    /// Not today. Only this phone knows, and only for the day. The page itself changes once it has turned (`turned`).
    func restLetter() { store.markLetterRests(date, for: server) }

    /// He writes to her after all.
    func openLetter() { held.insert(.letter) }
}
