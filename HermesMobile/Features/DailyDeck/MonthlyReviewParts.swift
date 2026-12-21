import SwiftUI

// The monthly review's sleep, question, and close cards, and the pieces its cards share: his own
// words behind a card, his advisors' read, and the month's highlights as tiles.

// MARK: Shared pieces

/// "In your words": the journal lines and answers behind a card, in the saved-words serif, each with
/// its day and what it answered. A drawer that starts open on the first two; the rest wait
/// behind "Show n more".
struct MonthSnippets: View {
    var title = "In your words"
    let snippets: [DeckMonth.Snippet]
    let palette: DeckPalette
    let revealed: Bool
    var delay: Double = 0.2

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsAll = false

    /// How many show before "Show n more".
    static let shownFirst = 2

    var body: some View {
        let shown = showsAll ? snippets : Array(snippets.prefix(Self.shownFirst))
        ReviewDrawer(title: title, note: "\(snippets.count)",
                     spokenNote: snippets.count == 1 ? "1 entry" : "\(snippets.count) entries",
                     palette: palette, startsOpen: true) {
            ReviewDrawerMark(symbol: "quote.opening", palette: palette)
        } peek: {
            if let first = snippets.first {
                Text(verbatim: "\u{201C}\(first.text)\u{201D}")
                    .font(AppFont.serif(style: .subheadline))
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(2)
            }
        } content: {
            VStack(alignment: .leading, spacing: HXSpace.md) {
                ForEach(Array(shown.enumerated()), id: \.offset) { index, snippet in
                    if index > 0 { WeekHairline(palette: palette) }
                    VStack(alignment: .leading, spacing: HXSpace.xs) {
                        Text(verbatim: "\u{201C}\(snippet.text)\u{201D}")
                            .font(AppFont.serif(style: .body))
                            .foregroundStyle(Color.hxTextPrimary)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let line = Self.source(snippet) {
                            // One line: the day, then the start of what it answered.
                            Text(verbatim: line)
                                .font(AppFont.caption(weight: .medium))
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if snippets.count > Self.shownFirst {
                    Button {
                        withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { showsAll.toggle() }
                    } label: {
                        Text(verbatim: showsAll ? "Show fewer" : "Show \(snippets.count - Self.shownFirst) more")
                            .font(AppFont.footnote(weight: .semibold))
                            .foregroundStyle(palette.ink)
                            .frame(minHeight: HXSpace.rowCompact)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.hxPress(.row))
                }
            }
        }
        .opacity(revealed ? 1 : 0.35)
        .offset(y: revealed ? 0 : 10)
        .animation(HXMotion.reveal(reduceMotion: reduceMotion, delay: min(delay, 0.25)), value: revealed)
    }

    /// "Oct 22 · on “What is one thing…”", or just the day.
    static func source(_ snippet: DeckMonth.Snippet) -> String? {
        let asked = snippet.asked.flatMap { WeekLastIntentionCard.nonBlank($0) }.map { "on \u{201C}\($0)\u{201D}" }
        let parts = [snippet.day, asked].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// "From your advisors": a drawer named for the first advisor, with their pull line as its taste;
/// open, each advisor's read in full under their name.
struct MonthAdvisors: View {
    /// What a lone advisor is to the card, beside their name.
    var role = "advisor"
    let notes: [DeckMonth.AdvisorNote]
    let palette: DeckPalette

    var body: some View {
        let first = notes.first
        ReviewDrawer(title: first?.name ?? "Your advisor",
                     note: notes.count > 1 ? "+\(notes.count - 1) more" : role,
                     palette: palette) {
            ReviewDrawerMark(text: Self.initials(first?.name ?? ""), palette: palette)
        } peek: {
            if let first {
                // Whole sentences, so the taste never stops mid-thought.
                Text(verbatim: ReviewText.lead(first.text, maxWords: 20))
                    .font(AppFont.subheadline())
                    .foregroundStyle(Color.hxTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } content: {
            VStack(alignment: .leading, spacing: HXSpace.md) {
                ForEach(Array(notes.enumerated()), id: \.offset) { index, note in
                    if index > 0 { WeekHairline(palette: palette) }
                    VStack(alignment: .leading, spacing: 3) {
                        if notes.count > 1 {
                            Text(verbatim: note.name)
                                .font(AppFont.footnote(weight: .semibold))
                                .foregroundStyle(palette.ink)
                        }
                        Text(verbatim: note.text)
                            .font(AppFont.subheadline())
                            .foregroundStyle(Color.hxTextPrimary)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    static func initials(_ name: String) -> String {
        String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
    }
}

/// The month's highlights as tiles, two to a row: a number that rolls up (or a few words), what it
/// was, and when. They pop in one after another.
struct MonthHighlights: View {
    let tiles: [DeckMonth.Tile]
    let palette: DeckPalette
    let revealed: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .topLeading),
                            GridItem(.flexible(), spacing: 10, alignment: .topLeading)], alignment: .leading, spacing: 10) {
            ForEach(Array(tiles.enumerated()), id: \.offset) { index, tile in
                tileView(tile, delay: 0.1 + Double(index) * HXMotion.rowStagger)
                    .scaleEffect(revealed ? 1 : 0.9)
                    .opacity(revealed ? 1 : 0.35)
                    .animation(HXMotion.pop(reduceMotion: reduceMotion, delay: 0.1 + Double(index) * HXMotion.rowStagger),
                               value: revealed)
            }
        }
    }

    private func tileView(_ tile: DeckMonth.Tile, delay: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let value = tile.value {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    MonthCountUp(value: value, revealed: revealed, delay: delay)
                    if let unit = tile.unit { Text(verbatim: unit).font(AppFont.headline()) }
                }
                .font(AppFont.display(style: .title, weight: .bold))
                .foregroundStyle(palette.ink)
            } else if let text = tile.text {
                Text(verbatim: text)
                    .font(AppFont.display(style: .title3, weight: .bold))
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: tile.label)
                .font(AppFont.footnote(weight: .medium))
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let day = tile.day {
                Text(verbatim: day)
                    .font(AppFont.caption())
                    .foregroundStyle(palette.secondaryInk)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(palette.colors.wash, in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// "From your second brain": quotes and highlights he saved that speak to the card, each whole in
/// the saved-words serif (the size of "In your words") with where it's from. A fixed section, not
/// a drawer: there are only ever a few, and he reads them in full.
struct MonthLibrary: View {
    let quotes: [DeckMonth.LibraryQuote]
    let palette: DeckPalette

    var body: some View {
        ReviewDrawer(title: "From your second brain", note: "\(quotes.count)",
                     spokenNote: quotes.count == 1 ? "1 quote" : "\(quotes.count) quotes", palette: palette,
                     collapsible: false) {
            ReviewDrawerMark(symbol: "books.vertical", palette: palette)
        } peek: {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: HXSpace.md) {
                ForEach(Array(quotes.enumerated()), id: \.offset) { index, quote in
                    if index > 0 { WeekHairline(palette: palette) }
                    VStack(alignment: .leading, spacing: HXSpace.xs) {
                        Text(verbatim: Self.quoted(quote.text))
                            .font(AppFont.serif(style: .body))
                            .foregroundStyle(Color.hxTextPrimary)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let source = quote.source {
                            Text(verbatim: source)
                                .font(AppFont.caption(weight: .semibold))
                                .foregroundStyle(palette.ink)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// `text` in one pair of curly quotes. Marks that already wrap the whole text are dropped, and
    /// a quote inside it turns single (“‘a thousand people…’ paid to keep you there”), so it never
    /// opens on two marks. Blank text gives an empty pair.
    nonisolated static func quoted(_ text: String) -> String {
        let doubles: Set<Character> = ["\"", "\u{201C}", "\u{201D}"]
        var body = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        let marks = body.filter { doubles.contains($0) }.count
        if marks == 1, let first = body.first, doubles.contains(first) {
            body = body.dropFirst() // opened and never closed
        } else if marks == 1, let last = body.last, doubles.contains(last) {
            body = body.dropLast() // closed and never opened
        } else if body.count >= 2, let first = body.first, let last = body.last,
                  doubles.contains(first), doubles.contains(last), balanced(body.dropFirst().dropLast()) {
            body = body.dropFirst().dropLast()
        } else if body.count >= 2, let first = body.first, let last = body.last,
                  "\u{2018}'".contains(first), "\u{2019}'".contains(last), marks == 0 {
            body = body.dropFirst().dropLast()
        }
        var inner = ""
        for character in body {
            switch character {
            case "\u{201C}": inner.append("\u{2018}")
            case "\u{201D}": inner.append("\u{2019}")
            case "\"":
                let opens = inner.last.map { $0.isWhitespace || "([{".contains($0) } ?? true
                inner.append(opens ? "\u{2018}" : "\u{2019}")
            default: inner.append(character)
            }
        }
        return "\u{201C}\(inner.trimmingCharacters(in: .whitespacesAndNewlines))\u{201D}"
    }

    /// Whether every quote mark in `text` closes one it opened, so the marks around it wrap it whole.
    private nonisolated static func balanced(_ text: Substring) -> Bool {
        var depth = 0
        var straightOpen = false
        for character in text {
            switch character {
            case "\u{201C}": depth += 1
            case "\u{201D}":
                depth -= 1
                if depth < 0 { return false }
            case "\"": straightOpen.toggle()
            default: break
            }
        }
        return depth == 0 && !straightOpen
    }
}

/// "What kept coming up": the month's themes from his entries as titles in the card's ink. A
/// title opens to its line on where it showed; they rise in one after another.
struct MonthThemes: View {
    var title = "What kept coming up"
    let themes: [DeckMonth.Theme]
    let palette: DeckPalette
    let revealed: Bool
    var delay: Double = 0.15

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The open themes, by title, so a refreshed deck keeps them.
    @State private var open: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: title)
                .font(AppFont.subheadline(weight: .semibold))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, HXSpace.xs)
            ForEach(Array(themes.enumerated()), id: \.offset) { index, theme in
                let isOpen = open.contains(theme.title)
                VStack(alignment: .leading, spacing: 0) {
                    if index > 0 { WeekHairline(palette: palette) }
                    if theme.line == nil {
                        themeTitle(theme.title)
                            .frame(minHeight: HXSpace.rowCompact)
                    } else {
                        Button {
                            withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) {
                                if isOpen { open.remove(theme.title) } else { open.insert(theme.title) }
                            }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: HXSpace.sm) {
                                themeTitle(theme.title)
                                Spacer(minLength: HXSpace.sm)
                                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                    .font(AppFont.caption(weight: .semibold))
                                    .foregroundStyle(palette.ink)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: HXSpace.rowCompact)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.hxPress(.row))
                        .accessibilityValue(Text(verbatim: isOpen ? "Expanded" : "Collapsed"))
                    }
                    if isOpen, let line = theme.line {
                        Text(verbatim: line)
                            .font(AppFont.subheadline())
                            .foregroundStyle(Color.hxTextPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, HXSpace.md)
                            .transition(HXMotion.disclosureTransition(reduceMotion: reduceMotion))
                    }
                }
                .opacity(revealed ? 1 : 0.35)
                .offset(y: revealed ? 0 : 10)
                .animation(HXMotion.reveal(reduceMotion: reduceMotion, delay: min(delay, 0.2) + Double(index) * HXMotion.rowStagger), value: revealed)
            }
        }
    }

    private func themeTitle(_ title: String) -> some View {
        Text(verbatim: title)
            .font(AppFont.display(style: .headline, weight: .semibold))
            .foregroundStyle(palette.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Value

/// A value's month, read only: the value as the title, the themes his entries kept returning to,
/// one advisor's read of them, the weekly scores, and his own words.
struct MonthValueCard: View {
    let card: DeckCard
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel

    @ScaledMetric(relativeTo: .body) private var clearance: CGFloat = 30
    @State private var revealed = false

    var body: some View {
        let month = card.month
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: card.name ?? WeekValues.shortName(card.valueID ?? "") ?? "")
                .font(AppFont.display(style: .largeTitle, weight: .bold))
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, clearance)
                .accessibilityAddTraits(.isHeader)
            if month?.scored == true, month?.inputFirst == true { scoreRow.padding(.top, 16) }
            // Cared for my body carries the workouts: the week on the weekly review, the month on the monthly.
            if let week = month?.bodyWeek { ReviewBodyWeek(week: week).padding(.top, 20) }
            if let body = month?.bodyMonth {
                ReviewBodyMonth(month: body, firstWeekday: month?.firstWeekday ?? 0,
                                daysInMonth: month?.daysInMonth ?? 31, revealed: revealed, paper: palette.colors)
                    .padding(.top, 18)
            }
            if let stat = month?.stat {
                // Becoming a dad carries the letters: how many, and the days written.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    MonthCountUp(value: stat.value, revealed: revealed, delay: 0.1)
                        .font(AppFont.display(style: .largeTitle, weight: .heavy))
                        .foregroundStyle(palette.ink)
                    Text(verbatim: stat.label)
                        .font(AppFont.subheadline(weight: .medium))
                        .foregroundStyle(palette.secondaryInk)
                }
                .accessibilityElement(children: .combine)
                .padding(.top, 14)
                if let month, !month.days.isEmpty {
                    MonthDayStrip(days: Set(month.days), marked: [], count: month.daysInMonth ?? 31,
                                  revealed: revealed, paper: palette.colors)
                        .padding(.top, 10)
                }
            }
            if let themes = month?.themes, !themes.isEmpty {
                MonthThemes(themes: themes, palette: palette, revealed: revealed).padding(.top, 20)
            }
            if let advisors = month?.advisors, !advisors.isEmpty {
                MonthAdvisors(notes: advisors, palette: palette)
                    .padding(.top, HXSpace.md)
            }
            if let scores = month?.weekScores, scores.contains(where: { $0 != nil }) {
                MonthWeekScores(scores: scores, palette: palette).padding(.top, 22)
            }
            if let snippets = month?.snippets, !snippets.isEmpty {
                MonthSnippets(snippets: snippets, palette: palette, revealed: revealed, delay: 0.7).padding(.top, HXSpace.md)
            }
            if let library = month?.library, !library.isEmpty {
                MonthLibrary(quotes: library, palette: palette).padding(.top, HXSpace.md)
            }
            if month?.scored == true, month?.inputFirst != true { scoreRow.padding(.top, 24) }
        }
        .monthReveal(card, viewModel, $revealed)
    }

    /// The weekly review's 1–10 for the value; the monthly's value cards are read only.
    private var scoreRow: some View {
        let valueID = card.valueID ?? card.id
        return WeekScoreRow(title: "How you lived it this week", score: viewModel.answer(for: card)?.scores?[valueID],
                            palette: palette) { viewModel.setScore(valueID, $0, for: card) }
    }
}

// MARK: Body

/// The week on the weekly review's "Cared for my body" card, drawn as Body home draws it: a row of
/// day dots each for lifting, runs, walks and yoga, then the active minutes, and "Enough for this
/// week" when it was. The review is frozen when it is built, so this is the week as it stood then.
/// The vault never sends a "today" for it, since the card is read on later days too, and everything
/// takes the card's paper.
struct ReviewBodyWeek: View {
    let week: DeckMonth.BodyWeekStrip

    @Environment(\.hxPaper) private var paper

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                // A section title on a review card wears the card's ink, as "In your words" does.
                Text(verbatim: "Your week")
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle((paper ?? .training).glow)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if week.enough {
                    Text(verbatim: "Enough for this week")
                        .font(AppFont.caption())
                        .foregroundStyle(.hxSecondary)
                }
            }
            BodyWeekDots(title: "Lifted", subtitle: week.liftedLabel, states: week.lifted, showsWeekdays: true,
                         closed: true)
            BodyWeekDots(title: "Ran", subtitle: week.ranLabel, states: week.ran, closed: true)
            if !week.walked.isEmpty {
                BodyWeekDots(title: "Walked", subtitle: "8,000 steps or more", states: week.walked, closed: true)
            }
            if !week.yoga.isEmpty {
                BodyWeekDots(title: "Yoga", subtitle: week.yogaLabel, states: week.yoga, closed: true)
            }
            if let active = week.active {
                HulcherRule()
                BodyActivePips(active: active)
            }
        }
    }
}

/// The month on the monthly review's "Cared for my body" card: a pip per week (filled when the
/// week had two lifting days and its active minutes), then a calendar each for the days he lifted,
/// ran, walked and did yoga.
struct ReviewBodyMonth: View {
    let month: DeckMonth.BodyMonth
    let firstWeekday: Int
    let daysInMonth: Int
    let revealed: Bool
    let paper: HermexPaper

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !month.weeks.isEmpty { weeks }
            if !month.weeks.isEmpty, !month.rows.isEmpty { HulcherRule() }
            if !month.rows.isEmpty {
                MonthCalendarGrid(rows: month.rows, firstWeekday: firstWeekday, daysInMonth: daysInMonth,
                                  revealed: revealed, paper: paper)
            }
        }
    }

    private var weeks: some View {
        VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "Weeks with enough")
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                Text(verbatim: "2 lifting days and 150 active minutes")
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                ForEach(Array(month.weeks.enumerated()), id: \.offset) { _, state in
                    BodySetPip(state: ReviewBodyCopy.pip(state), size: 14)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Weeks with enough"))
        .accessibilityValue(Text(verbatim: ReviewBodyCopy.weeksValue(month.weeks)))
    }
}

/// The words and marks the review's Body card composes from the vault's values.
enum ReviewBodyCopy {
    /// A week's pip: filled when it had enough, a glow ring when it ended without, a quiet ring for
    /// the week still running and the ones to come.
    static func pip(_ state: BodyDayState) -> LiftPip {
        switch state {
        case .done: .hit
        case .off: .short
        case .today, .ahead, .unknown: .notDone
        }
    }

    /// What VoiceOver reads in place of the pips: "3 of 4 weeks. 2 lifting days and 150 active
    /// minutes." A week still running or ahead is not counted.
    static func weeksValue(_ weeks: [BodyDayState]) -> String {
        let ended = weeks.filter { $0 == .done || $0 == .off }.count
        let enough = weeks.filter { $0 == .done }.count
        let count = ended == 0 ? "No week has ended yet" : "\(enough) of \(ended) weeks"
        return "\(count). 2 lifting days and 150 active minutes."
    }
}

// MARK: Sleep

/// The month's sleep, read like a monthly check-up: the average score against last month, every
/// night as a dot by how it scored, HRV status night by night, the month's numbers as tiles, the
/// sleep coach's read, and his own words about being tired.
struct MonthSleepCard: View {
    let card: DeckCard
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel

    @ScaledMetric(relativeTo: .body) private var clearance: CGFloat = 30
    @ScaledMetric(relativeTo: .body) private var dot: CGFloat = 20
    @State private var revealed = false

    var body: some View {
        let month = card.month
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: card.title ?? "Your sleep")
                .font(AppFont.display(style: .largeTitle, weight: .bold))
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, clearance)
                .accessibilityAddTraits(.isHeader)
            if let body = WeekLastIntentionCard.nonBlank(card.body) {
                Text(verbatim: body)
                    .font(AppFont.body())
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
            if let month, !month.rows.isEmpty, month.daysInMonth == 7 {
                MonthWeekDots(rows: month.rows, labels: month.labels, revealed: revealed, paper: palette.colors)
                    .padding(.top, 20)
                ForEach(month.pips) { row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: row.label)
                            .font(AppFont.subheadline(weight: .semibold))
                            .foregroundStyle(Color.hxTextPrimary)
                        Spacer()
                        MonthCountUp(value: row.count, revealed: revealed, delay: 0.3)
                            .font(AppFont.subheadline(weight: .bold))
                            .foregroundStyle(palette.ink)
                    }
                    .padding(.top, 12)
                    .accessibilityElement(children: .combine)
                }
                Text(verbatim: "Sleep")
                    .font(AppFont.title3(weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .padding(.top, 26)
            }
            if let sleep = month?.sleep {
                score(sleep).padding(.top, 14)
                nights(sleep, firstWeekday: month?.firstWeekday ?? 0, count: month?.daysInMonth ?? 31).padding(.top, 18)
                hrv(sleep, count: month?.daysInMonth ?? 31).padding(.top, 20)
                MonthNumberTiles(tiles: sleep.tiles, palette: palette).padding(.top, 20)
                if let coach = sleep.coach {
                    MonthAdvisors(role: "sleep coach", notes: [coach], palette: palette).padding(.top, HXSpace.md)
                }
            }
            if let snippets = month?.snippets, !snippets.isEmpty {
                MonthSnippets(snippets: snippets, palette: palette, revealed: revealed, delay: 0.2).padding(.top, HXSpace.md)
            }
            if let library = month?.library, !library.isEmpty {
                MonthLibrary(quotes: library, palette: palette).padding(.top, HXSpace.md)
            }
        }
        .monthReveal(card, viewModel, $revealed)
    }

    private func score(_ sleep: DeckMonth.Sleep) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            MonthCountUp(value: sleep.score, revealed: revealed, delay: 0.1)
                .font(AppFont.display(style: .largeTitle, weight: .heavy))
                .foregroundStyle(palette.ink)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "average sleep score")
                    .font(AppFont.subheadline(weight: .medium))
                    .foregroundStyle(Color.hxTextPrimary)
                if let delta = sleep.delta {
                    Text(verbatim: delta == 0 ? "same as last \(span)" : "\(delta > 0 ? "+" : "−")\(abs(delta)) on last \(span)")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(palette.ink)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// A week's calendar runs Monday to Sunday (the deck's `labels`); a month's Sunday to Saturday.
    private var isWeek: Bool { card.month?.labels.count == 7 }
    private var span: String { isWeek ? "week" : "month" }
    private var columnLetters: [String] { isWeek ? card.month?.labels ?? [] : ["S", "M", "T", "W", "T", "F", "S"] }

    /// The HRV strip's ends: "Mon" and "Sun" for a week, the month's first and last day for a month.
    private var stripEnds: (String, String) {
        if isWeek { return ("Mon", "Sun") }
        let month = DailyDeckPaths.date(day: viewModel.date)?.formatted(.dateTime.month(.abbreviated)) ?? ""
        return ("\(month) 1", "\(month) \(card.month?.daysInMonth ?? 31)")
    }

    /// The month as a calendar of nights: full for 80+, half for the 70s, a ring under 70.
    private func nights(_ sleep: DeckMonth.Sleep, firstWeekday: Int, count: Int) -> some View {
        let tiers = Dictionary(sleep.nights.map { ($0.day, $0.tier) }, uniquingKeysWith: { a, _ in a })
        let cells: [Int?] = Array(repeating: nil, count: max(0, min(6, firstWeekday))) + (1...max(1, count)).map { $0 }
        let weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                ForEach(Array(columnLetters.enumerated()), id: \.offset) { _, letter in
                    Text(verbatim: letter)
                        .font(AppFont.caption2(weight: .semibold))
                        .foregroundStyle(palette.secondaryInk)
                        .frame(maxWidth: .infinity)
                }
            }
            VStack(spacing: dot * 0.6) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            Group {
                                if column < week.count, let day = week[column] {
                                    TierDot(tier: tiers[day], revealed: revealed, delay: 0.3 + Double(day) * 0.025,
                                            paper: palette.colors, size: dot)
                                } else {
                                    Color.clear.frame(width: dot, height: dot)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            HStack(spacing: 14) {
                legend("good", "80+")
                legend("fair", "70s")
                legend("rough", "under 70")
            }
            .font(AppFont.caption(weight: .medium))
            .foregroundStyle(palette.secondaryInk)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Nights: \(sleep.nights.filter { $0.tier == "good" }.count) scored 80 or more, "
            + "\(sleep.nights.filter { $0.tier == "fair" }.count) in the 70s, \(sleep.nights.filter { $0.tier == "rough" }.count) under 70"))
    }

    private func legend(_ tier: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            TierDot(tier: tier, revealed: true, delay: 0, paper: palette.colors, size: 9)
            Text(verbatim: label)
        }
    }

    /// HRV night by night: full when balanced, half when unbalanced, a ring when low.
    private func hrv(_ sleep: DeckMonth.Sleep, count: Int) -> some View {
        let status = Dictionary(sleep.hrv.map { ($0.day, $0.tier) }, uniquingKeysWith: { a, _ in a })
        let tier: (Int) -> String? = { day in
            switch status[day] {
            case "balanced": "good"
            case "unbalanced": "fair"
            case "low": "rough"
            default: nil
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "HRV, night by night")
                .font(AppFont.subheadline(weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
            HStack(spacing: 0) {
                ForEach(1...max(1, count), id: \.self) { day in
                    TierDot(tier: tier(day), revealed: revealed, delay: 0.9 + Double(day) * 0.02, paper: palette.colors, size: 7)
                        .frame(maxWidth: .infinity)
                }
            }
            HStack {
                Text(verbatim: stripEnds.0)
                Spacer()
                Text(verbatim: stripEnds.1)
            }
            .font(AppFont.caption2(weight: .medium))
            .foregroundStyle(palette.secondaryInk)
            HStack(spacing: 14) {
                legend("good", "balanced")
                legend("fair", "unbalanced")
                legend("rough", "low")
            }
            .font(AppFont.caption(weight: .medium))
            .foregroundStyle(palette.secondaryInk)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "HRV: \(sleep.hrv.filter { $0.tier == "balanced" }.count) balanced nights"))
    }
}

/// Numbers as tiles, two to a row: a label in the card's ink, the value, and a note under it. The sleep
/// card's numbers and the training card's week and lifts that went up.
struct MonthNumberTiles: View {
    let tiles: [DeckMonth.Sleep.NumberTile]
    let palette: DeckPalette

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .topLeading),
                            GridItem(.flexible(), spacing: 10, alignment: .topLeading)], alignment: .leading, spacing: 10) {
            ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: tile.label)
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text(verbatim: tile.value)
                        .font(AppFont.display(style: .title3, weight: .semibold))
                        .foregroundStyle(Color.hxTextPrimary)
                    if let note = tile.note {
                        Text(verbatim: note)
                            .font(AppFont.caption())
                            .foregroundStyle(palette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(palette.colors.wash, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A night or a day by tier: `good` full, `fair` half-strength, `rough` a ring, none a faint dot.
private struct TierDot: View {
    let tier: String?
    let revealed: Bool
    let delay: Double
    let paper: HermexPaper
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = revealed ? tier : nil
        Circle()
            .fill(shown == "good" ? paper.glow : shown == "fair" ? paper.glow.opacity(0.45) : Color.clear)
            .overlay(Circle().strokeBorder(paper.glow.opacity(shown == "rough" ? 0.9 : shown == nil ? 0.25 : 0),
                                           lineWidth: shown == "rough" ? 1.5 : 1))
            .frame(width: size, height: size)
            .scaleEffect(tier == nil ? 0.5 : shown == nil ? 0.72 : 1)
            .animation(HXMotion.pop(reduceMotion: reduceMotion, delay: delay), value: revealed)
    }
}

// MARK: Question

/// A reflection question with what led to it: the month's highlights, his own words, and his
/// advisors' read first, then the question and his answer.
struct MonthQuestionCard: View {
    let card: DeckCard
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel

    @ScaledMetric(relativeTo: .body) private var clearance: CGFloat = 30
    @State private var revealed = false
    @State private var isEditing = false

    var body: some View {
        let month = card.month
        let answer = viewModel.answer(for: card)?.text ?? ""
        VStack(alignment: .leading, spacing: 0) {
            // A weekly pattern names where it sits ("Pattern 1 of 2") above its title.
            if let kicker = card.lines.first { WeekKicker(text: kicker, palette: palette) }
            if let title = card.title {
                // The same header as the month's insight and sleep cards.
                Text(verbatim: title)
                    .font(AppFont.display(style: .largeTitle, weight: .bold))
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, clearance)
                    .padding(.bottom, WeekLastIntentionCard.nonBlank(card.body) == nil ? 18 : 10)
                    .accessibilityAddTraits(.isHeader)
            }
            // A weekly pattern's one line on what kept showing up.
            if let line = WeekLastIntentionCard.nonBlank(card.body) {
                Text(verbatim: line)
                    .font(AppFont.body())
                    .foregroundStyle(Color.hxTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 20)
            }
            if month?.inputFirst == true {
                answerBlock(answer).padding(.bottom, 24)
            }
            if let tiles = month?.tiles, !tiles.isEmpty {
                MonthHighlights(tiles: tiles, palette: palette, revealed: revealed).padding(.bottom, 20)
            }
            if let themes = month?.themes, !themes.isEmpty {
                MonthThemes(themes: themes, palette: palette, revealed: revealed,
                            delay: month?.tiles.isEmpty == false ? 0.6 : 0.15)
                    .padding(.bottom, 22)
            }
            if let advisors = month?.advisors, !advisors.isEmpty {
                MonthAdvisors(notes: advisors, palette: palette).padding(.bottom, HXSpace.md)
            }
            if let snippets = month?.snippets, !snippets.isEmpty {
                if card.id == Self.threadID {
                    DeckPartsList(parts: Self.folded(snippets), palette: palette, folded: true, title: "In your words")
                        .padding(.bottom, 22)
                } else {
                    MonthSnippets(snippets: snippets, palette: palette, revealed: revealed, delay: 0.9)
                        .padding(.bottom, HXSpace.md)
                }
            }
            if let library = month?.library, !library.isEmpty {
                MonthLibrary(quotes: library, palette: palette).padding(.bottom, HXSpace.md)
            }
            if month?.inputFirst != true { answerBlock(answer) }
        }
        .monthReveal(card, viewModel, $revealed)
        .sheet(isPresented: $isEditing) {
            WeekEditorSheet(title: card.title ?? "Reflect", subtitle: viewModel.question(for: card), placeholder: "In your words", serif: true,
                            palette: palette, initial: answer) { viewModel.setText($0, for: card) }
        }
    }

    /// The weekly review's "The thread this week" card: its answers fold under their questions (db80acc02dd6).
    static let threadID = "through"

    /// Each answer as a folded row: the question it answered (or its day) opens to his words.
    static func folded(_ snippets: [DeckMonth.Snippet]) -> [(label: String?, text: String, quote: String?)] {
        snippets.map { snippet in
            let asked = snippet.asked.flatMap { WeekLastIntentionCard.nonBlank($0) }
            return (label: asked ?? snippet.day ?? "Your answer", text: "", quote: snippet.text)
        }
    }

    private func answerBlock(_ answer: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // A question that is already the card's title isn't asked twice.
            // The one he swapped in with Regenerate or his own shows instead.
            if let question = viewModel.question(for: card), question != card.title {
                WeekCardHeading(title: question, palette: palette)
            }
            WeekWordsBox(text: answer, placeholder: "In your words", palette: palette) { isEditing = true }
        }
    }
}

// MARK: Close

/// The month's close: the year as a ring of twelve months, drawn round to this one, which lights up
/// with its title in the middle; then how many answers wait to be filed. The ring draws and its mark lands
/// once per deck, when he first reaches the close: the card coming back (the stack keeps only its top cards,
/// and the open card is a second copy) shows them as they ended.
struct MonthCloseHero: View {
    let month: DeckMonth
    let title: String?
    let palette: DeckPalette
    let answered: Int
    let filed: Bool
    /// Whether the close is the card on top; the ring draws only once he reaches it.
    let isOnTop: Bool
    /// Moments he starred this week (the weekly cover's `lists["stars"]`).
    var stars = 0
    /// The entrance already played on this deck (`DailyDeckViewModel.hasPlayedEntrance`).
    var hasPlayed = false
    /// Called as the entrance starts, so the deck remembers it.
    var onPlayed: () -> Void = {}

    /// The entrance's name in the deck's record of played entrances.
    static let entrance = "close.ring"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var ring: CGFloat = 250
    /// The ring is drawn round to this month, with the title in its middle.
    @State private var drawn = false
    /// This month's mark is lit.
    @State private var landed = false

    private var current: Int? { month.months.lastIndex { $0.title != nil } }

    /// "3 moments starred · 7 answers to keep", leaving out what's zero.
    private var summary: String {
        let answers = max(0, answered - (stars > 0 ? 1 : 0))
        let parts = [stars > 0 ? "\(stars) \(stars == 1 ? "moment" : "moments") starred" : nil,
                     answers > 0 ? "\(answers) \(answers == 1 ? "answer" : "answers") to keep" : nil].compactMap { $0 }
        return parts.isEmpty ? "Nothing written yet." : parts.joined(separator: " · ")
    }

    var body: some View {
        let count = max(1, month.months.count)
        let reach = Double((current ?? -1) + 1) / Double(count)
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .stroke(palette.colors.wash, lineWidth: 1.5)
                Circle()
                    .trim(from: 0, to: drawn ? reach : 0)
                    .stroke(palette.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                ForEach(Array(month.months.enumerated()), id: \.element.id) { index, item in
                    let angle = Angle.degrees(Double(index) / Double(count) * 360 - 90)
                    let isCurrent = index == current
                    let r = ring / 2
                    ZStack {
                        if isCurrent {
                            Circle().fill(palette.colors.wash).frame(width: 40, height: 40)
                                .scaleEffect(landed ? 1 : 0.2)
                        }
                        Circle()
                            .fill(item.title != nil ? palette.ink : palette.paper)
                            .overlay(Circle().strokeBorder(palette.ink.opacity(item.title != nil ? 0 : 0.35), lineWidth: 1))
                            .frame(width: isCurrent ? 16 : (count > 12 ? 6 : 9), height: isCurrent ? 16 : (count > 12 ? 6 : 9))
                            .scaleEffect(isCurrent && !landed ? 0.2 : 1)
                    }
                    .offset(x: cos(angle.radians) * r, y: sin(angle.radians) * r)
                    // A ring of weeks labels only the first week of each month.
                    Text(verbatim: String(item.month.prefix(month.months.count > 12 ? 3 : 1)))
                        .font(AppFont.caption2(weight: isCurrent ? .bold : .medium))
                        .foregroundStyle(isCurrent ? palette.ink : palette.secondaryInk)
                        .offset(x: cos(angle.radians) * (r + 22), y: sin(angle.radians) * (r + 22))
                }
                VStack(spacing: 6) {
                    Text(verbatim: month.name ?? current.map { month.months[$0].month } ?? "")
                        .font(AppFont.display(style: .largeTitle, weight: .bold))
                        .foregroundStyle(palette.ink)
                    if let title {
                        Text(verbatim: title)
                            .font(AppFont.serif(style: .title3).italic())
                            .foregroundStyle(Color.hxTextPrimary)
                            .multilineTextAlignment(.center)
                    }
                    if let year = month.year {
                        Text(verbatim: String(year))
                            .font(AppFont.footnote(weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryInk)
                    }
                }
                .frame(width: ring * 0.7)
                .opacity(drawn ? 1 : 0)
            }
            .frame(width: ring, height: ring)
            .padding(.vertical, 26)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(month.name ?? "This month"), \(title ?? ""), in your year"))
            Text(verbatim: filed ? "Sealed. \(month.name ?? "This month") is part of your year now." : summary)
                .font(AppFont.subheadline(weight: .medium))
                .foregroundStyle(palette.secondaryInk)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .onChange(of: isOnTop, initial: true) {
            guard !drawn else { return }
            if hasPlayed {
                withoutAnimation {
                    drawn = true
                    landed = true
                }
            } else if isOnTop {
                onPlayed()
                withAnimation(HXMotion.draw(reduceMotion: reduceMotion, delay: HXMotion.settle)) { drawn = true }
                // The mark lands once the ring has reached it.
                withAnimation(HXMotion.pop(reduceMotion: reduceMotion, delay: HXMotion.settle + HXMotion.drawDuration)) {
                    landed = true
                }
            }
        }
    }
}
