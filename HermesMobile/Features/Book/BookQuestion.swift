import Foundation

/// The question's page: one question, his answer, one follow-up, and the theme they are on.
extension BookModel {
    /// Where the question's page is. After one follow-up it rests.
    enum QuestionStage {
        /// He hasn't answered.
        case asking
        /// He has, and a question that follows may come.
        case waiting
        /// It came, and waits for him.
        case followUp
        case resting
    }

    var questionStage: QuestionStage {
        guard let answer = day.answers["question"], answer.hasWords else { return .asking }
        if followUpWait != nil { return .waiting }
        let isOpen = openFollowUp != nil && !day.leavesFollowUp && answer.followUp?.text.isBlank != false
        return isOpen ? .followUp : .resting
    }

    /// The follow-up he may be asked now. While pages about her are paused, one asked for before the Mac had heard may be
    /// about her, and stays away until he resumes.
    private var openFollowUp: String? { isHerPaused && !day.followUpHeedsPause ? nil : day.followUp }

    /// The one field the question's page shows: words from an earlier day first, then any he has begun, then his answer,
    /// then the follow-up.
    var questionDraft: Draft? {
        let open = [draft(on: .question), draft(on: .followUp)].compactMap { $0 }.filter { !isPutAway($0) }
        return open.first { $0.date < date } ?? open.first { $0.isWriting } ?? open.first
    }

    /// The words above a question: his own lines, or else the book's sentence and what it quotes from him.
    struct Lead: Codable, Equatable {
        var text: String
        var said: [String]
        /// Shown instead of `text`. Files from before there were any have none.
        var quotes: BookToday.Card.Quotes?
        /// What the page asks under them, where the question itself also holds the prose.
        var question: String?
    }

    /// What stands above the question he is answering. It stays when the book turns to another question meanwhile. While
    /// paused, only one that isn't about her.
    func lead(over draft: Draft) -> Lead? {
        if isHerPaused, !draft.heedsPause { return questions(on: .question).contains(draft.question ?? "") ? servedLead(over: draft.question) : nil }
        return draft.lead ?? (questions(on: .question).contains(draft.question ?? "") ? servedLead(over: draft.question) : nil)
    }

    /// The one in the day's book now. Another question has its own lines, or stands alone: its text says what it starts
    /// from, and the first one's lines don't.
    func servedLead(over question: String?) -> Lead? {
        guard let card = card(on: .question) else { return nil }
        if question != card.question, let other = card.alternate(question) { return Lead(text: "", said: [], quotes: other.quotes, question: other.question) }
        let text = card.lead ?? "", quotes = card.quotes.flatMap { $0.all.isEmpty ? nil : $0 }
        if question != card.question, quotes != nil { return nil }
        guard !text.isBlank || quotes != nil else { return nil }
        return Lead(text: text, said: (card.said ?? []).compactMap(\.quote), quotes: quotes)
    }

    /// A question as the page asks it. His answer goes out with the whole of it.
    func asks(_ draft: Draft) -> String {
        guard draft.page == .question else { return draft.question ?? "" }
        let served = draft.date == date ? card(on: .question)?.alternate(draft.question)?.question : nil
        return draft.lead?.question ?? served ?? draft.question ?? ""
    }

    /// A question as the page may show it, with what stands above it.
    struct Asking: Equatable {
        var lead: Lead?
        var question: String
    }

    /// Every question the page may ask today: the day's own, the others, and the one he has begun to answer when the book
    /// has turned from it.
    var askings: [Asking] {
        let served = questions(on: .question)
        var askings = served.map { question in
            let lead = servedLead(over: question)
            return Asking(lead: lead, question: lead?.question ?? question)
        }
        if let draft = draft(on: .question), draft.date == date, draft.original == "", !served.contains(draft.question ?? "") {
            askings.append(Asking(lead: lead(over: draft), question: asks(draft)))
        }
        return askings
    }

    /// The follow-up, once it is what the page shows. Another field on it keeps VoiceOver quiet.
    var followUpToSay: String? {
        guard let draft = draft(on: .followUp), questionDraft === draft, draft.date == date else { return nil }
        return draft.question
    }

    /// There is another question he may have instead, while his field is empty.
    var hasAnotherQuestion: Bool {
        guard let draft = draft(on: .question) else { return false }
        return draft.date == date && draft.original == "" && draft.text.isBlank && questions(on: .question).count > 1
    }

    /// Swaps the question for the next one there is, and after the last for the first.
    func askAnother() {
        guard hasAnotherQuestion, let draft = draft(on: .question) else { return }
        let questions = questions(on: .question)
        let next = (questions.firstIndex { $0 == draft.question } ?? -1) + 1
        draft.question = questions[next % questions.count]
        draft.lead = servedLead(over: draft.question)
    }

    /// The question is on a theme, which he can keep or leave. One for a hard morning isn't, whatever else is served.
    var hasTheme: Bool {
        book?.date == date && book?.theme?.title?.isBlank == false && card(on: .question)?.why != "hard"
    }
    /// Staying can be asked for from the theme's fourth day.
    var canStay: Bool { hasTheme && (book?.theme?.day ?? 0) >= 4 }
    var steer: BookSteer? { day.answers["question"]?.steer }

    /// Keeps the theme or leaves it from tomorrow on. It needs no answer, and the last choice of the day counts.
    func steer(_ choice: BookSteer) async {
        let shown = draft(on: .question).flatMap { $0.date == date ? $0.question : nil } ?? question(on: .question)
        let kept = keep(on: date) {
            $0.change("question") { ($0.steer, $0.question) = (choice, $0.question ?? shown) }
        }
        if kept { await send() }
    }

    /// Asks the Mac for the one question that follows `answer`, which is already on the phone.
    func askFollowUp(_ question: String, _ answer: String) {
        stopListening()
        let heedsPause = isHerPaused && isHerPauseHeard
        let wait = BookFollowUpWait(clock: wait) { [client, date] in
            try await client.bookFollowUp(date: date, question: question, answer: answer)
        } heard: { [weak self] reply in
            self?.hear(reply, heedsPause: heedsPause)
        } heardHard: { [weak self, date] in
            guard let self, !exchange.isOver else { return }
            heardHard(on: date)
        }
        followUpWait = wait
    }

    /// The Mac's follow-up, or the one written that morning when there is none. With neither, the page rests, and so it
    /// does after something hard when the Mac has nothing to ask: the morning's own was written before it.
    private func hear(_ reply: BookFollowUp?, heedsPause: Bool) {
        (leftWait, followUpWait) = (followUpWait, nil)
        guard !exchange.isOver else { return }
        let isHard = reply?.hard == true
        if isHard { heardHard(on: date) }
        let question = [reply?.question, isHard ? nil : card(on: .question)?.followUp].compactMap { $0 }.first { !$0.isBlank }
        if let question { setFollowUp(question, isLeft: false, heedsPause: heedsPause) }
    }

    /// He turned away from the question's page. A follow-up still on its way is not waited for, or shown. Whether the Mac
    /// heard something hard still counts.
    func leaveQuestion() {
        guard let wait = followUpWait else { return }
        wait.leave()
        (leftWait, followUpWait) = (wait, nil)
    }

    /// Nothing that may come yet counts: the answer is gone, or the screens are.
    func stopListening() {
        followUpWait?.stop()
        leftWait?.stop()
        (followUpWait, leftWait) = (nil, nil)
    }

    /// He has begun to answer the follow-up.
    var hasBegunFollowUp: Bool {
        draft(on: .followUp).map { $0.date == date && $0.hasChanges && !$0.text.isBlank } ?? false
    }

    /// A follow-up he let be, which he can still answer.
    var leftFollowUp: String? {
        day.leavesFollowUp && day.answers["question"]?.followUp?.text.isBlank != false ? openFollowUp : nil
    }

    func letFollowUpBe(_ isLeft: Bool) { setFollowUp(day.followUp, isLeft: isLeft, heedsPause: day.followUpHeedsPause) }

    func setFollowUp(_ question: String?, isLeft: Bool, heedsPause: Bool = false) {
        do {
            day = try store.setFollowUp(question, isLeft: isLeft, heedsPause: heedsPause, on: date, for: server)
            couldNotKeep = false
        } catch {
            couldNotKeep = true
        }
        offerFields()
    }

    /// Both questions and both answers, as the draft of a chat. Nothing from any other page, and while pages about her are
    /// paused no follow-up that may be.
    var keepGoing: String {
        guard let answer = day.answers["question"] else { return "" }
        func said(_ asked: String, _ question: String?, _ text: String?) -> String? {
            guard let text, !text.isBlank else { return nil }
            guard let question, !question.isBlank else { return text }
            return "\(asked): “\(question)”\nI said: \(text)"
        }
        let followUp = isHerPaused && !isFollowUpHeeding(answer.followUp?.question, on: date) ? nil : answer.followUp
        return [
            said("You asked", answer.question, answer.text),
            said("Then you asked", followUp?.question, followUp?.text),
        ].compactMap { $0 }.joined(separator: "\n\n")
    }
}
