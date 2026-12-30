import Foundation

/// Joins this phone's words with the server's when each has something the other hasn't. Only he takes words out.
enum BookMerge {
    /// - Parameters:
    ///   - confirmed: what both had last.
    ///   - sent: what this phone has sent since without hearing back, which the server may have stored.
    static func answers(mine: BookAnswers, saved: [BookAnswer], confirmed: BookAnswers?, sent: [BookAnswers]) -> BookAnswers {
        let theirs = BookAnswers(date: mine.date, answers: saved)
        let cards = saved.map(\.card) + mine.answers.map(\.card).filter { theirs[$0] == nil }
        return BookAnswers(date: mine.date, answers: cards.map { card in
            answer(card, mine[card], theirs[card], confirmed: confirmed?[card], sent: sent.map { $0[card] })
        })
    }

    private static func answer(
        _ card: String, _ mine: BookAnswer?, _ saved: BookAnswer?, confirmed: BookAnswer?, sent: [BookAnswer?]
    ) -> BookAnswer {
        let text = text(
            mine: mine?.text ?? "", saved: saved?.text ?? "", confirmed: confirmed?.text ?? "", sent: sent.map { $0?.text ?? "" }
        )
        // The question goes with the words that answer it.
        let isMine = mine != nil && text == mine?.text
        var answer = BookAnswer(
            card: card, text: text,
            question: isMine ? mine?.question ?? saved?.question : saved?.question ?? mine?.question,
            lines: lines(
                mine: mine?.lines ?? [], saved: saved?.lines ?? [], confirmed: confirmed?.lines ?? [], sent: sent.flatMap { $0?.lines ?? [] }
            )
        )
        if answer.lines?.isEmpty == true, mine?.lines == nil, saved?.lines == nil { answer.lines = nil }
        answer.followUp = followUp(mine?.followUp, saved?.followUp, confirmed: confirmed?.followUp, sent: sent.map { $0?.followUp })
        answer.extra = extra(
            mine: mine?.extra ?? [:], saved: saved?.extra ?? [:], confirmed: confirmed?.extra ?? [:], sent: sent.map { $0?.extra ?? [:] }
        )
        return answer
    }

    private static func followUp(
        _ mine: BookAnswer.FollowUp?, _ saved: BookAnswer.FollowUp?, confirmed: BookAnswer.FollowUp?, sent: [BookAnswer.FollowUp?]
    ) -> BookAnswer.FollowUp? {
        guard let either = mine ?? saved else { return nil }
        var joined = either
        joined.text = text(
            mine: mine?.text ?? "", saved: saved?.text ?? "", confirmed: confirmed?.text ?? "", sent: sent.map { $0?.text ?? "" }
        )
        let isMine = mine != nil && joined.text == mine?.text
        joined.question = isMine ? mine?.question ?? saved?.question : saved?.question ?? mine?.question
        joined.extra = extra(
            mine: mine?.extra ?? [:], saved: saved?.extra ?? [:], confirmed: confirmed?.extra ?? [:], sent: sent.map { $0?.extra ?? [:] }
        )
        return joined
    }

    /// One side changed: that side. Both did: both, the server's first.
    static func text(mine: String, saved: String, confirmed: String, sent: [String] = []) -> String {
        // The server has what this phone had once, so the change since is his.
        if saved == mine || saved == confirmed || sent.contains(saved) { return mine }
        if mine == confirmed || mine.isBlank { return saved }
        if saved.isBlank { return mine }
        let ours = mine.components(separatedBy: "\n\n"), theirs = saved.components(separatedBy: "\n\n")
        if ours.allSatisfy(theirs.contains) { return saved }
        if theirs.allSatisfy(ours.contains) { return mine }
        return saved + "\n\n" + mine
    }

    private static func lines(mine: [BookLine], saved: [BookLine], confirmed: [BookLine], sent sentLines: [BookLine]) -> [BookLine] {
        func texts(_ lines: [BookLine], _ id: String) -> [String] { lines.filter { $0.id == id }.map(\.text) }
        var lines: [BookLine] = saved.compactMap { theirs in
            let before = texts(confirmed, theirs.id), sent = texts(sentLines, theirs.id)
            guard let ours = mine.first(where: { $0.id == theirs.id }) else {
                // Gone here: he deleted it, unless the server's words are ones he hasn't seen here.
                return (before + sent).contains(theirs.text) ? nil : theirs
            }
            var line = theirs
            let sentExtra = sentLines.filter { $0.id == ours.id }.map(\.extra)
            line.text = text(mine: ours.text, saved: theirs.text, confirmed: before.first ?? "", sent: sent)
            line.extra = extra(mine: ours.extra, saved: theirs.extra, confirmed: confirmed.first { $0.id == ours.id }?.extra ?? [:], sent: sentExtra)
            return line
        }
        lines += mine.filter { ours in
            // Gone there: deleted there, unless he has changed it here since.
            !saved.contains { $0.id == ours.id } && texts(confirmed, ours.id).first != ours.text
        }
        return lines.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
    }

    /// Choices, such as when a letter opens: this phone's where he made one in this edit, else the server's.
    private static func extra(
        mine: [String: JSONValue], saved: [String: JSONValue], confirmed: [String: JSONValue], sent: [[String: JSONValue]]
    ) -> [String: JSONValue] {
        Set(mine.keys).union(saved.keys).reduce(into: [:]) { joined, key in
            let isMine = mine[key] != confirmed[key] || sent.contains { $0[key] == saved[key] }
            joined[key] = isMine ? mine[key] : saved[key]
        }
    }
}
