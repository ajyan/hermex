import Foundation

/// Words he hasn't finished that are about her, or may be, while those pages are paused. They leave their page, so it
/// has a field for what comes next, and return when he resumes or the Mac says the question isn't about her.
extension BookModel {
    /// Whether words have to wait out of sight: a letter, and any on a question no paused Mac has served. A question he is
    /// answering at that moment stays: he leaves its page to pause.
    func isPutAway(_ draft: Draft) -> Bool {
        guard isHerPaused else { return false }
        switch draft.page {
        case .letter: return true
        case .followUp: return !isFollowUpHeeding(draft.question, on: draft.date)
        case .question, .us:
            // An edit is of words the page shows anyway.
            guard !draft.isInHand, draft.original?.isEmpty != false, draft.question?.isBlank == false else { return false }
            return !draft.heedsPause && !questions(on: draft.page).contains(draft.question ?? "")
        case .opening, .oneLine, .close: return false
        }
    }

    /// Whether a day's follow-up was asked for once the Mac had heard of the pause, so that it isn't about her.
    func isFollowUpHeeding(_ question: String?, on asked: String) -> Bool {
        guard let day = asked == date ? day : store.day(asked, for: server) else { return false }
        return day.followUpHeedsPause && day.followUp == question
    }

    /// Takes what has to wait off its page, and gives back what no longer has to, once its field is free.
    func settlePutAway() {
        if isHerPaused, book?.herPaused == true { noteServed() }
        for (page, draft) in drafts where isPutAway(draft) {
            drafts[page] = nil
            held.remove(page == .followUp ? .question : page)
            guard draft.hasChanges, !draft.text.isBlank else { continue }
            putAway.append(draft)
            // Written down there before it goes from here.
            if keepPutAway(draft) { try? store.save(nil, on: page, for: server) }
        }
        for draft in putAway.sorted(by: { $0.date < $1.date }) where !isPutAway(draft) && drafts[draft.page]?.isWriting != true {
            putAway.removeAll { $0 === draft }
            drafts[draft.page] = draft
            guard (try? store.save(draft.saved, on: draft.page, for: server)) != nil else { continue }
            try? store.changePutAway(for: server) { $0.removeAll { $0.draft.line == draft.line } }
        }
    }

    /// A question the paused Mac serves isn't about her, and stays so when the next book has another.
    private func noteServed() {
        for page in [BookPageKind.question, .us] {
            for draft in [drafts[page]].compactMap({ $0 }) + putAway.filter({ $0.page == page })
            where !draft.heedsPause && questions(on: page).contains(draft.question ?? "") {
                draft.heedsPause = true
                // The one from before may have quoted something about her.
                if page == .question { draft.lead = servedLead }
            }
        }
    }

    /// False when this phone couldn't write them down.
    @discardableResult
    func keepPutAway(_ draft: Draft) -> Bool {
        let kept = BookStore.PutAway(page: draft.page.rawValue, draft: draft.saved)
        do {
            try store.changePutAway(for: server) { all in
                all.removeAll { $0.draft.line == draft.line }
                all.append(kept)
            }
            return true
        } catch {
            couldNotKeep = true
            return false
        }
    }

    /// As they were when the app closed. One that came back to its page just before is there already.
    func restorePutAway() {
        for kept in store.putAway(for: server) {
            guard let page = BookPageKind(rawValue: kept.page), drafts[page]?.line != kept.draft.line,
                  !putAway.contains(where: { $0.line == kept.draft.line }) else { continue }
            putAway.append(restored(kept.draft, on: page))
        }
    }
}
