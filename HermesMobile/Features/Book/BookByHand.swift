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
    /// The answers whose words changed since `before`, or went: his journal's lines, and the pages with a file of their
    /// own. New words are none of them.
    func changed(since before: BookAnswers?) -> (lines: Set<String>, pages: Set<String>) {
        let now = words, changed = Set((before?.words ?? [:]).filter { now[$0.key] != $0.value }.keys)
        let pages = changed.intersection(["letter", "us"])
        return (changed.subtracting(pages), pages)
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
    /// Whether to say on its page that the Mac left an answer as he had changed it there: a card, a quick line's id, or
    /// `followUp`.
    func wasLeftAsItIs(_ id: String) -> Bool { exchange.byHand.contains(id) }

    /// The answers a page shows, by those names.
    func answerIDs(on page: BookPageKind) -> [String] {
        switch page {
        case .oneLine: ["line"]
        case .close: ["line"] + exchange.byHand.filter { !["question", "followUp", "us", "letter"].contains($0) }
        case .question, .followUp: ["question", "followUp"]
        case .opening, .us, .letter: page.card.map { [$0] } ?? []
        }
    }
}

/// Said once, where he edited the line.
struct BookByHandNote: View {
    let palette: BookPalette

    var body: some View {
        Text("You changed this line on your Mac, so it was left as it is.")
            .font(AppFont.display(style: .subheadline))
            .foregroundStyle(palette.quiet.color())
            .fixedSize(horizontal: false, vertical: true)
    }
}
