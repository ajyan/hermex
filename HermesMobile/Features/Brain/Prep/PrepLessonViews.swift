import SwiftUI

// The learn-first course's screens inside a run: a lesson (its example-first cards, or the idea, and one
// check), its graded check, a boss result without critique, and the end-of-day summary.
// Prep wears the `.prep` paper; reward marks (flame, crown, stars) use the opener glow as a
// symbol color only (DESIGN.md, "Reward gold").

/// The reward mark color: the opener glow, for symbols only.
private var prepRewardGold: Color { HermexPaper.opener.glow }

/// A section label inside a lesson, in the Prep paper's glow.
private struct PrepLessonLabel: View {
    let title: String

    var body: some View {
        Text(verbatim: title)
            .font(AppFont.display(style: .subheadline, weight: .semibold))
            .foregroundStyle(HermexPaper.prep.glow)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A lesson's teaching: its example-first cards when it has them, else the idea in Markdown (a coach re-teach),
/// and where it comes from. Never a script to say back.
struct PrepLessonBody: View {
    let lesson: PrepLesson

    var body: some View {
        VStack(alignment: .leading, spacing: BrainStyle.l) {
            Text(verbatim: lesson.title)
                .font(AppFont.display(style: .title3))
                .foregroundStyle(Color.hxTextPrimary)
                .accessibilityAddTraits(.isHeader)
            if lesson.isReteach {
                HXChip(paper: .prep, symbol: "arrow.triangle.2.circlepath", label: "Another way to see it") {
                    EmptyView()
                }
            }
            if let cards = lesson.cards {
                PrepLessonCardsView(title: lesson.title, cards: cards)
                if let diagram = lesson.diagram {
                    PrepLessonDiagramButton(diagram: diagram)
                }
            } else {
                VStack(alignment: .leading, spacing: BrainStyle.s) {
                    PrepLessonLabel(title: "The idea")
                    MarkdownRenderer(content: lesson.ideaMD)
                }
            }
            if let line = PrepCopy.sourceLine(lesson.sources) {
                Label {
                    Text(verbatim: line)
                } icon: {
                    Image(systemName: "quote.opening")
                }
                .brainText(.meta)
                .accessibilityLabel(Text(verbatim: "Source: \(line)"))
            }
        }
    }
}

/// The check's question, under its "Quick check" label.
struct PrepCheckPrompt: View {
    let check: PrepCheck

    var body: some View {
        VStack(alignment: .leading, spacing: BrainStyle.xs) {
            PrepLessonLabel(title: "Quick check")
            Text(verbatim: check.prompt)
                .font(AppFont.body(weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A lesson's check once graded: the right answer marked, why a wrong pick is wrong, and the
/// explanation. Never a critique of the user.
struct PrepCheckResult: View {
    let check: PrepCheck
    let result: PrepAttemptResult
    let chosenID: String?
    let typedAnswer: String

    private var correct: String? {
        if case let .choice(text)? = result.correct { return text }
        return nil
    }

    var body: some View {
        PrepCheckPrompt(check: check)
        if check.isCloze {
            PrepNoteCard {
                PrepLeadText(lead: result.verdict == "pass" ? "Right." : "Not quite.",
                             rest: "You wrote \u{201C}\(typedAnswer.trimmingCharacters(in: .whitespacesAndNewlines))\u{201D}. "
                                 + "The answer is \(correct ?? "").")
            }
        } else {
            PrepChoiceView(title: "Your answer", options: check.options.map { PrepOption(id: $0, title: $0) },
                           grading: .init(chosenID: chosenID, correctID: correct)) { _ in }
        }
        if result.why != nil || !result.feedback.isEmpty {
            PrepNoteCard {
                if let why = result.why {
                    PrepLeadText(lead: "Why not that one:", rest: why)
                }
                if !result.feedback.isEmpty {
                    Text(verbatim: result.feedback)
                        .font(BrainStyle.rowTitle)
                        .foregroundStyle(Color.hxTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// A unit check answer's result: the sitting (once complete), each key point hit or missed, the sample
/// answer, and the lessons that teach the misses.
struct PrepBossResultView: View {
    let result: PrepAttemptResult
    var isTestOut = false

    private var hits: [String] { result.judgment?.pointsHit.map(\.pointID) ?? [] }
    private var misses: [String] { result.judgment?.pointsMissed.map(\.pointID) ?? [] }

    var body: some View {
        if let sitting = result.sitting {
            VStack(spacing: BrainStyle.s) {
                Image(systemName: "crown")
                    .font(AppFont.display(style: .title2))
                    .foregroundStyle(prepRewardGold)
                    .accessibilityLabel(Text(verbatim: "Unit check"))
                Text(verbatim: PrepCopy.sittingHeadline(sitting))
                    .font(AppFont.display(style: .title3))
                    .foregroundStyle(HermexPaper.prep.glow)
                if let score = sitting.score {
                    Text(verbatim: PrepCopy.percent(score))
                        .font(AppFont.body(weight: .semibold))
                        .foregroundStyle(HermexPaper.prep.glow)
                        .monospacedDigit()
                }
                Text(verbatim: PrepCopy.unlockLine(sitting, testOut: isTestOut))
                    .font(BrainStyle.rowSubtitle)
                    .foregroundStyle(Color.hxTextPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(BrainStyle.l)
            .glowSurface(.prep, cornerRadius: HXRadius.xl)
        } else if result.isUngraded {
            PrepNoteCard {
                Text(verbatim: "Saved — Atlas will grade this tonight.")
                    .font(BrainStyle.rowTitle)
                    .foregroundStyle(Color.hxTextPrimary)
            }
        }
        if !hits.isEmpty || !misses.isEmpty {
            VStack(alignment: .leading, spacing: BrainStyle.s) {
                BrainSectionHeader(title: PrepCopy.keyPointsLine(hit: hits.count, total: hits.count + misses.count))
                SectionCard {
                    VStack(spacing: 0) {
                        ForEach(Array((hits.map { ($0, true) } + misses.map { ($0, false) }).enumerated()),
                                id: \.element.0) { offset, row in
                            if offset > 0 { PrepRowDivider() }
                            // A unit check scores the grader's own verdicts, so a miss here takes no "I had that".
                            PrepKeyPointRow(result: result, id: row.0, hit: row.1, canOverride: false,
                                            overrideMissed: { _ in })
                                .frame(maxWidth: .infinity, minHeight: BrainStyle.minTapTarget, alignment: .leading)
                        }
                    }
                }
            }
        }
        if !result.strongAnswer.isEmpty {
            VStack(alignment: .leading, spacing: BrainStyle.s) {
                BrainSectionHeader(title: "Sample answer")
                Text(inlineMarkdown(result.strongAnswer))
                    .brainText(.quote)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, BrainStyle.cardHorizontalPadding)
                    .padding(.vertical, BrainStyle.cardVerticalPadding)
                    .hxCard()
            }
        }
        if !result.revisit.isEmpty {
            VStack(alignment: .leading, spacing: BrainStyle.s) {
                BrainSectionHeader(title: "Where these are taught")
                FlowRow(spacing: BrainStyle.s) {
                    ForEach(result.revisit) { lesson in
                        NavigationLink(value: ShellPushDestination.brainRoute(.prep(.lesson(lesson.lessonID)))) {
                            HXChip(paper: .prep, symbol: "book", label: lesson.title) { EmptyView() }
                                .frame(minHeight: BrainStyle.minTapTarget)
                        }
                        .buttonStyle(.hxPress(.capsule))
                        .accessibilityLabel(Text(verbatim: "Revisit \(lesson.title)"))
                    }
                }
            }
        }
    }
}

/// The end of a course run: the day's ring, XP, streak, what was learned, and what comes next.
struct PrepDayCompleteView: View {
    let summary: PrepDaySummary
    var offersBonus = true
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openBrainRoute) private var openBrainRoute
    @State private var closed = false
    @ScaledMetric(relativeTo: .largeTitle) private var ring: CGFloat = 132

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BrainStyle.xl) {
                if summary.welcomeBack {
                    Text(verbatim: "Welcome back. Picking up right where you left off.")
                        .font(BrainStyle.rowTitle)
                        .foregroundStyle(Color.hxTextSecondary)
                }
                hero
                ForEach(Array(summary.milestones.enumerated()), id: \.offset) { _, milestone in
                    Label {
                        Text(verbatim: PrepCopy.milestoneTitle(milestone))
                            .font(AppFont.display(style: .headline))
                            .foregroundStyle(Color.hxTextPrimary)
                    } icon: {
                        Image(systemName: Self.symbol(milestone)).foregroundStyle(prepRewardGold)
                    }
                    .frame(maxWidth: .infinity, minHeight: BrainStyle.minTapTarget, alignment: .leading)
                    .padding(.horizontal, BrainStyle.cardHorizontalPadding)
                    .hxCard()
                }
                Label {
                    Text(verbatim: PrepCopy.streakTitle(days: summary.streak.days))
                } icon: {
                    Image(systemName: "flame").foregroundStyle(prepRewardGold)
                }
                .font(BrainStyle.rowTitle)
                .foregroundStyle(Color.hxTextPrimary)
                .frame(maxWidth: .infinity, minHeight: BrainStyle.minTapTarget, alignment: .leading)
                .padding(.horizontal, BrainStyle.cardHorizontalPadding)
                .hxCard()
                if !summary.learned.isEmpty || summary.reviews > 0 {
                    VStack(alignment: .leading, spacing: BrainStyle.s) {
                        BrainSectionHeader(title: "Today")
                        SectionCard {
                            VStack(spacing: 0) {
                                ForEach(Array(summary.learned.enumerated()), id: \.offset) { offset, title in
                                    if offset > 0 { PrepRowDivider() }
                                    Label {
                                        Text(verbatim: title).font(BrainStyle.rowTitle).foregroundStyle(Color.hxTextPrimary)
                                    } icon: {
                                        Image(systemName: "book").foregroundStyle(HermexPaper.prep.glow)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: BrainStyle.minTapTarget, alignment: .leading)
                                }
                                if summary.reviews > 0 || summary.missedChecks > 0 {
                                    if !summary.learned.isEmpty { PrepRowDivider() }
                                    BrainRow(title: PrepCopy.reviewLine(reviews: summary.reviews, missed: summary.missedChecks))
                                }
                            }
                        }
                    }
                }
                if let next = summary.nextUp {
                    VStack(alignment: .leading, spacing: BrainStyle.s) {
                        BrainSectionHeader(title: "Tomorrow")
                        SectionCard { BrainRow(title: next) }
                    }
                }
                VStack(spacing: BrainStyle.s) {
                    PrepPrimaryButton(title: "Done", action: done)
                    if offersBonus && openBrainRoute.isAvailable {
                        // Replaces this finished run, so Done on the bonus lands back on Prep, not on this screen.
                        Button { openBrainRoute.replaceTop(.prep(.bonus)) } label: {
                            Text(verbatim: "One more round")
                                .font(AppFont.body(weight: .semibold))
                                .foregroundStyle(HermexPaper.prep.glow)
                                .frame(maxWidth: .infinity, minHeight: BrainStyle.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.hxPress(.row))
                        .accessibilityHint(Text(verbatim: "Up to five more recalls"))
                    }
                }
            }
            .padding(BrainStyle.l)
            .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
        }
        .hxSensoryFeedback(.success, trigger: closed)
        .onAppear {
            withAnimation(HXMotion.draw(reduceMotion: reduceMotion)) { closed = true }
        }
    }

    /// The course's interview-ready share as a ring (ready of all lessons, drawn once), the count inside, and
    /// what became interview-ready today.
    private var hero: some View {
        PrepRunCard {
            VStack(spacing: BrainStyle.s) {
                ZStack {
                    Circle().stroke(HermexPaper.prep.wash, lineWidth: ring * 0.09)
                    Circle()
                        .trim(from: 0, to: closed ? PrepCopy.readyShare(ready: summary.readyCount, total: summary.lessonTotal) : 0)
                        .stroke(HermexPaper.prep.glow, style: StrokeStyle(lineWidth: ring * 0.09, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(verbatim: "\(summary.readyCount)")
                            .font(AppFont.display(style: .largeTitle))
                            .foregroundStyle(Color.hxTextPrimary)
                        Text(verbatim: "of \(summary.lessonTotal) ready")
                            .font(BrainStyle.meta)
                            .foregroundStyle(HermexPaper.prep.glow)
                    }
                }
                .frame(width: ring, height: ring)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: PrepCopy.readyLine(ready: summary.readyCount, total: summary.lessonTotal)))
                Text(verbatim: summary.readyGained.isEmpty ? "Day complete"
                     : "+\(summary.readyGained.count) interview-ready")
                    .font(AppFont.display(style: .title2))
                    .foregroundStyle(HermexPaper.prep.glow)
                if !summary.readyGained.isEmpty {
                    Text(verbatim: summary.readyGained.joined(separator: " · "))
                        .font(BrainStyle.rowSubtitle)
                        .foregroundStyle(Color.hxTextPrimary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private static func symbol(_ m: PrepMilestone) -> String {
        switch m {
        case .bossPassed: "crown"
        case .ready: "star"
        case .streak: "flame"
        }
    }
}

/// One lesson to re-read, pushed from a learned node or a revisit chip: the teaching and its
/// check with the answer shown.
struct PrepLessonView: View {
    @State private var viewModel: PrepLessonViewModel
    @State private var didLoad = false
    @State private var showsAnswer = false

    init(id: String, server: URL, onAPIError: @escaping (Error) -> Void) {
        _viewModel = State(initialValue: PrepLessonViewModel(
            id: id, client: APIClientPrepAdapter(apiClient: APIClient(baseURL: server)), onAPIError: onAPIError))
    }

    var body: some View {
        content
            .hxLoadSwap(viewModel.state.phase)
            .environment(\.prepDiagramLoader, viewModel.diagramLoader)
            .hxNavigationTitle(title)
            .background(Color.hxCanvas.ignoresSafeArea())
            .task {
                guard !didLoad else { return }
                didLoad = true
                await viewModel.load()
            }
    }

    /// The lesson's own title heads the page (PrepLessonBody), so the bar just says where you are.
    private var title: String { "Lesson" }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            PrepCardPlaceholder(label: "Loading lesson", title: true)
        case .unavailable:
            PrepUnavailableView()
        case .failed(let message):
            HXFailedView(title: "Couldn't load this lesson", message: message) {
                Task { await viewModel.load() }
            }
        case .loaded(let lesson):
            ScrollView {
                VStack(alignment: .leading, spacing: BrainStyle.xl) {
                    PrepLessonBody(lesson: lesson)
                    if lesson.hasRecall {
                        PrepPracticeLink(title: "Try it now", detail: "One question on this lesson, answered out loud",
                                         route: .lessonRun(lesson.id))
                    }
                    if !lesson.check.prompt.isEmpty {
                        PrepNoteCard {
                            PrepCheckPrompt(check: lesson.check)
                            if showsAnswer {
                                if let answer = lesson.check.answer {
                                    PrepLeadText(lead: "Answer:", rest: answer)
                                }
                                if let explain = lesson.check.explain {
                                    Text(verbatim: explain)
                                        .font(BrainStyle.rowTitle)
                                        .foregroundStyle(Color.hxTextSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            } else if lesson.check.answer != nil || lesson.check.explain != nil {
                                // Answer it in your head first; the answer waits a tap.
                                Button { showsAnswer = true } label: {
                                    Text(verbatim: "Show the answer")
                                        .font(BrainStyle.rowSubtitle)
                                        .foregroundStyle(HermexPaper.prep.glow)
                                        .frame(maxWidth: .infinity, minHeight: BrainStyle.minTapTarget, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.hxPress(.row))
                            }
                        }
                    }
                }
                .padding(BrainStyle.l)
                .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
            }
        }
    }
}
