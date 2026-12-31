import Foundation
import Observation

extension BookModel {
    /// Words being written on a page, in their own object so that typing redraws only the field. They belong to the
    /// day they were begun on, wherever the pages are by the time he finishes.
    @MainActor @Observable
    final class Draft: Identifiable {
        /// Where they will be saved: `.close` is a quick line.
        let page: BookPageKind
        var date: String
        /// The minute he began them.
        var at: String?
        /// The quick line they are, or would change.
        let line: String
        /// The words they change, nil for a new quick line.
        let original: String?
        /// The question they answer.
        var question: String? { didSet { if question != oldValue { (heedsPause, lead) = (false, nil) } } }
        /// What stood above it (`BookModel.lead(over:)`).
        var lead: Lead?
        /// The Mac asked it while pages about her were paused, so it isn't about her.
        var heedsPause = false
        var text: String {
            didSet {
                if text.isBlank == hasBegun { hasBegun = !text.isBlank }
                if text != oldValue { changed(oldValue) }
            }
        }
        /// It has words. Unlike `text`, a page may follow it without redrawing at every letter.
        private(set) var hasBegun: Bool
        /// The field has the keyboard or the microphone, so it must not go away.
        @ObservationIgnored var isInHand = false
        @ObservationIgnored var changed: (String) -> Void = { _ in }

        init(
            page: BookPageKind, date: String, at: String? = nil, line: String = UUID().uuidString, original: String? = "",
            question: String? = nil, text: String = ""
        ) {
            (self.page, self.date, self.at, self.line) = (page, date, at, line)
            (self.original, self.question, self.text, hasBegun) = (original, question, text, !text.isBlank)
        }

        /// He wrote something here that isn't saved.
        var hasChanges: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines) != (original ?? "") }
        var isWriting: Bool { isInHand || (hasChanges && !text.isBlank) }

        /// As it is written down.
        var saved: BookStore.Draft {
            .init(
                text: text, date: date, at: at, line: line, original: original, question: question, lead: lead,
                heedsPause: heedsPause ? true : nil
            )
        }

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
}
