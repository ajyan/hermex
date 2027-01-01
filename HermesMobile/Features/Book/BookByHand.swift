import SwiftUI

/// What the Mac said it left as he had changed it there, from a filing's `summary`.
struct BookByHand: Equatable {
    /// How many lines of the journal.
    var lines = 0
    /// Of the pages with a file of their own, by their card.
    var pages: Set<String> = []
}

extension BookByHand {
    /// "… Changed by hand, so left as it is: 2 journal lines, the letter." (vault `brief_book.file`). Nil when it left nothing.
    init?(summary: String?) {
        guard let left = summary?.firstMatch(of: /Changed by hand, so left as it is: ([^.]*)/)?.1 else { return nil }
        lines = left.firstMatch(of: /(\d+) journal line/).flatMap { Int($0.1) } ?? 0
        if left.contains("the letter") { pages.insert("letter") }
        if left.contains("the Us page") { pages.insert("us") }
    }
}

extension BookAnswers {
    /// What became of an answer's words.
    enum Change {
        /// The Mac files them as other words, beside a line changed there.
        case reworded
        /// They are the same but for spaces and line breaks.
        case same
        case gone
    }

    /// The cards with a file of their own on the Mac. The others are lines of his journal.
    static let ownFiles: Set = ["letter", "us"]

    /// The answers that changed since `before`, by the name they are filed under. New ones are none of them.
    func changed(since before: BookAnswers?) -> [String: Change] {
        func plain(_ words: String) -> [Substring] { words.split(whereSeparator: \.isWhitespace) }
        let now = words
        return (before?.words ?? [:]).filter { now[$0.key] != $0.value }.reduce(into: [:]) { changes, old in
            changes[old.key] = now[old.key].map { plain($0) == plain(old.value) ? .same : .reworded } ?? .gone
        }
    }

    /// Every answer with words, by the name it is filed under: its card, a quick line's id, or `followUp`.
    private var words: [String: String] {
        var words: [String: String] = [:]
        for answer in answers {
            words[answer.card] = answer.text
            if let followUp = answer.followUp { words["followUp"] = followUp.text }
            for line in answer.lines ?? [] { words[line.id] = line.text }
        }
        return words.filter { !$0.value.isBlank }
    }
}

extension BookModel {
    /// What to say on its page when the Mac left an answer as he had changed it there: a card, a quick line's id, or
    /// `followUp`.
    func leftAsItIs(_ id: String) -> String? {
        guard let isAdded = exchange.byHand[id] else { return nil }
        guard isAdded else { return "You changed this line on your Mac, so it was left as it is." }
        return "You’d changed this line on your Mac. " + (BookAnswers.ownFiles.contains(id) ? "Both are there." : "Both are in your journal.")
    }

    /// He left the book, so nothing it said there is said again.
    func leftBook() { exchange.byHand = [:] }

    /// The answers a page shows, by those names.
    func answerIDs(on page: BookPageKind) -> [String] {
        switch page {
        case .oneLine: ["line"]
        case .close: ["line"] + exchange.byHand.keys.filter { !["question", "followUp", "us", "letter"].contains($0) }
        case .question, .followUp: ["question", "followUp"]
        case .opening, .us, .letter: page.card.map { [$0] } ?? []
        }
    }
}

/// Said once, where he edited the line (`BookModel.leftAsItIs`).
struct BookByHandNote: View {
    let text: String
    let palette: BookPalette

    var body: some View {
        Text(text)
            .font(AppFont.display(style: .subheadline))
            .foregroundStyle(palette.quiet.color())
            .fixedSize(horizontal: false, vertical: true)
    }
}
