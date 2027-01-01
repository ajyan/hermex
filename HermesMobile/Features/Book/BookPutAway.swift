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
            dropCopies(of: [draft])
        }
    }

    /// A question the paused Mac serves isn't about her, and stays so when the next book has another.
    private func noteServed() {
        for page in [BookPageKind.question, .us] {
            for draft in [drafts[page]].compactMap({ $0 }) + putAway.filter({ $0.page == page })
            where !draft.heedsPause && questions(on: page).contains(draft.question ?? "") {
                draft.heedsPause = true
                // The one from before may have quoted something about her.
                if page == .question { draft.lead = servedLead(over: draft.question) }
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

    /// Removes what the file still has of words that are on their page, or done.
    func dropCopies(of gone: [Draft]) {
        let lines = Set(gone.map(\.line)).subtracting(putAway.map(\.line))
        guard !lines.isEmpty else { return }
        try? store.changePutAway(for: server) { $0.removeAll { lines.contains($0.draft.line ?? "") } }
    }

    /// As they were when the app closed. The app may have stopped between the two files, so one that is on its page, or
    /// finished, is only a copy, and goes.
    func restorePutAway() {
        for kept in store.putAway(for: server) {
            guard let page = BookPageKind(rawValue: kept.page), !putAway.contains(where: { $0.line == kept.draft.line }) else { continue }
            let draft = restored(kept.draft, on: page)
            if drafts[page]?.line == draft.line || isFinished(draft) { dropCopies(of: [draft]) } else { putAway.append(draft) }
        }
    }
}

/// Words finished after another question has had its answer.
extension BookModel {
    /// Puts a page's words in the day. An answer has one question. Words for another become a line of their own, but a
    /// private page keeps them to itself, under theirs.
    func file(_ draft: Draft, _ text: String, in answers: inout BookAnswers) {
        guard let card = draft.page.card else { return }
        let answer = answers[card], original = draft.original ?? "", isFollowUp = draft.page == .followUp
        let there = isFollowUp ? answer?.followUp?.text ?? "" : answer?.text ?? ""
        let asked = isFollowUp ? answer?.followUp?.question : answer?.question
        let isForAnother = !there.isBlank && there != original && draft.question?.isBlank == false
            && asked?.isBlank == false && asked != draft.question
        var (words, question) = (text, draft.question ?? asked)
        if isForAnother {
            guard BookAnswers.ownFiles.contains(card) else { return fileApart(draft, text, in: &answers) }
            question = asked
            let before = BookMerge.underItsQuestion(draft.question, original), now = BookMerge.underItsQuestion(draft.question, text)
            if !original.isBlank, BookMerge.holds(there, before) {
                // The words he changed stand there under their question.
                let changed = "\n\n\(there)\n\n".replacingOccurrences(of: "\n\n\(before)\n\n", with: text.isBlank ? "\n\n" : "\n\n\(now)\n\n")
                answers.change(card) { $0.text = changed.trimmingCharacters(in: .newlines) }
                return
            }
            // Taking back words that aren't there takes out nothing.
            guard !text.isBlank else { return }
            words = now
        }
        words = BookMerge.text(mine: words, saved: there, confirmed: original)
        answers.change(card) {
            if isFollowUp {
                var followUp = $0.followUp ?? .init()
                (followUp.text, followUp.question) = (words, question)
                $0.followUp = followUp
            } else {
                ($0.text, $0.question) = (words, question)
            }
        }
    }

    /// Makes them a line of their own, or changes the one they already became when two phones' answers were joined.
    private func fileApart(_ draft: Draft, _ text: String, in answers: inout BookAnswers) {
        let before = apart(draft, draft.original ?? "").id
        answers.change("line") { answer in
            var lines = answer.lines ?? []
            if let index = lines.firstIndex(where: { $0.id == before }) {
                if text.isBlank { lines.remove(at: index) } else { lines[index].text = text }
            } else if !text.isBlank {
                var line = BookLine(id: draft.line, at: draft.at ?? minute(of: now()), text: text)
                line.question = draft.question
                lines = lines.filter { $0.id != line.id } + [line]
            }
            answer.lines = lines
        }
    }

    /// The line `BookMerge` makes of an answer.
    private func apart(_ draft: Draft, _ text: String) -> BookLine {
        BookLine(answer: text, to: draft.question, on: draft.page == .followUp ? "followUp" : draft.page.card ?? "", of: draft.date, at: "")
    }

    /// The day has these words: the app stopped before it let go of the draft.
    func isFinished(_ draft: Draft) -> Bool {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let answers = store.answers(for: server, date: draft.date) else { return false }
        let ids = [draft.line, apart(draft, text).id]
        if answers["line"]?.lines?.contains(where: { ids.contains($0.id) && $0.text == text }) == true { return true }
        guard draft.page != .close, let there = Self.words(on: draft.page, in: answers) else { return false }
        if there == text { return true }
        // Beside others. An edit that takes a paragraph out leaves the rest there too, and isn't done.
        guard draft.original?.isBlank != false else { return false }
        return [text, BookMerge.underItsQuestion(draft.question, text)].contains { BookMerge.holds(there, $0) }
    }
}
