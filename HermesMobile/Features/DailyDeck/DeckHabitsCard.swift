import SwiftUI

/// One habit on the habit card (the vault's `habits.card`): its name, the paper its dots wear, the week
/// holding yesterday as Monday–Sunday day states (`off` on a day it isn't due), the run of done days as the vault
/// counted it, what counts as kept on the day he marks (`rule`), and what he said that day's hour was for (`planned`).
struct DeckHabit: Decodable, Equatable, Identifiable {
    let id: String
    let label: String
    let paper: String?
    let days: [DeckDay]
    let streak: Int
    let rule: String?
    let planned: String?

    private enum CodingKeys: String, CodingKey { case id, label, paper, days, streak, rule, planned }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        paper = (try? c.decodeIfPresent(String.self, forKey: .paper)).flatMap { $0.isEmpty ? nil : $0 }
        days = ((try? c.decodeIfPresent([Lossy<DeckDay>].self, forKey: .days)) ?? []).compactMap(\.value)
        streak = (try? c.decodeIfPresent(Int.self, forKey: .streak)) ?? 0
        rule = (try? c.decodeIfPresent(String.self, forKey: .rule)).flatMap { $0.isEmpty ? nil : $0 }
        planned = (try? c.decodeIfPresent(String.self, forKey: .planned)).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The paper the habit's dots and streak chip wear: the vault's, never `opener` (amber means waiting on
    /// you), else Atlas's plain one.
    var habitPaper: HermexPaper {
        if let named = HermexPaper.named(paper), named != .opener { return named }
        return .plain
    }
}

/// His own plan for the hard hour, shown under the habits when he has written one.
struct DeckHardHour: Decodable, Equatable {
    let text: String
}

/// What the habit card shows for a mark he made on this deck, over what the deck was built with.
enum DeckHabitMarks {
    /// The day's dot: his mark on yesterday when he has made one, else the deck's own state.
    static func state(_ day: DeckDay, marked: String?, yesterday: String?) -> String {
        guard day.date == yesterday, let marked else { return day.state }
        return marked
    }

    /// A tap on yesterday's dot, like the tracker's check-in dot: done when it isn't, and cleared when it is.
    /// Missed is said on purpose, from the dot's menu, so a second tap never records a miss by accident.
    static func tap(on shown: String) -> String? {
        shown == "done" ? nil : "done"
    }

    /// The run of done days with his mark on yesterday counted in. The vault counted `built` with yesterday as
    /// `deckState`: while it was still unmarked the run ends the day before, so a done extends it and a miss
    /// ends it.
    static func streak(built: Int, deckState: String?, marked: String?) -> Int {
        guard let marked, marked != deckState else { return built }
        switch (deckState, marked) {
        case (_, "missed"): return 0
        case ("missed", "done"): return 1
        default: return built + 1
        }
    }

    /// "1 day in a row", "5 days in a row"; nil for no run.
    static func streakText(_ days: Int) -> String? {
        days > 0 ? "\(days) \(days == 1 ? "day" : "days") in a row" : nil
    }

    /// "Saturday's plan: ", the label before his words for the day he is marking; "Yesterday's plan: " when the
    /// day has no name.
    nonisolated static func planLabel(day: String?) -> String {
        "\(day ?? "Yesterday")'s plan: "
    }

    /// The line under the habit grid: "Saturday's plan: Work on the marathon set."
    nonisolated static func planLine(day: String?, planned: String) -> String {
        planLabel(day: day) + planned
    }

    /// The row for VoiceOver: the habit, its rule and plan, its run, the week's done days and where yesterday stands.
    static func spoken(_ habit: DeckHabit, states: [String], run: Int, yesterday: String?) -> String {
        let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        let done = zip(names, states).filter { $0.1 == "done" }.map(\.0)
        let week = done.isEmpty ? "none done this week" : "done \(done.joined(separator: ", "))"
        let last: String? = switch yesterday {
        case "done": "yesterday done"
        case "missed": "yesterday missed"
        case "ask": "yesterday not marked yet"
        case "off": "not due yesterday"
        default: nil
        }
        let planned = habit.planned.map { "planned: \($0)" }
        return [habit.label, habit.rule, planned, streakText(run), week, last].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The habit card: the week as the tracker's grid (a flexible name column, seven fixed day columns under the
/// weekday letters), a row per habit in its own paper with its run as a chip under the name, a hairline between
/// habits, and yesterday's plan in one line under the week. He marks yesterday himself: a tap for done (again
/// to clear), a hold for Missed. The marks file with the deck as the answer's `statuses`. Numbers are dots; the run is the one count, since it can outgrow the week's columns.
struct DeckHabitsCard: View {
    let card: DeckCard
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 44
    /// Bumped when a mark becomes done, for the haptic; a miss or a clear is silent.
    @State private var kept = 0

    private var marks: [String: String] { viewModel.answer(for: card)?.statuses ?? [:] }

    var body: some View {
        DeckKindLabel(symbol: palette.symbol, text: "Habits · yesterday", ink: palette.secondaryInk)
        Text(verbatim: card.title ?? "This week")
            .font(AppFont.display(style: .title2, weight: .semibold))
            .foregroundStyle(Color.hxTextPrimary)
            .padding(.top, HXSpace.md)
            .accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 0) {
            DeckWeekdayLetters(today: card.habits.first?.days.firstIndex { $0.state == "today" })
                .padding(.bottom, HXSpace.xxs)
            ForEach(Array(card.habits.enumerated()), id: \.element.id) { offset, habit in
                if offset > 0 { HXRowDivider() }
                row(habit)
            }
        }
        .padding(.top, HXSpace.md)
        .hxSensoryFeedback(.success, trigger: kept)
        if let planned = card.habits.lazy.compactMap(\.planned).first {
            // One plan a day: the deck asks about one habit (`ask_habit`), so only that habit carries one.
            // The label in the body face; only his own words from yesterday's deck in the serif.
            (Text(verbatim: DeckHabitMarks.planLabel(day: yesterdayName))
                .font(AppFont.footnote(weight: .semibold)).foregroundStyle(.hxSecondary)
                + Text(verbatim: planned).font(AppFont.serif(style: .footnote).italic()).foregroundStyle(Color.hxTextPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.md)
        }
        if let day = yesterdayName, anyDueYesterday {
            Text(verbatim: "Tap \(day)'s ring if you kept it. Hold for Missed.")
                .font(AppFont.footnote())
                .foregroundStyle(.hxSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.md)
        }
        if let plan = card.hardHour?.text, !plan.isEmpty {
            Rectangle().fill(Color.hxSeparator).frame(height: 0.5).padding(.top, HXSpace.lg)
            Text(verbatim: "Your plan for the hard hour")
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(.hxSecondary)
                .padding(.top, HXSpace.md)
            Text(verbatim: plan)
                .font(AppFont.serif().italic())
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.xs)
        }
    }

    /// Whether any habit was due yesterday, so there is a ring to tap (on a Sunday, a weekdays habit has none).
    private var anyDueYesterday: Bool {
        card.habits.contains { habit in habit.days.contains { $0.date == card.habitsDay && $0.state != "off" } }
    }

    /// "Wednesday", the day he is marking.
    private var yesterdayName: String? {
        card.habitsDay.flatMap { DailyDeckPaths.date(day: $0) }?.formatted(.dateTime.weekday(.wide))
    }

    private func row(_ habit: DeckHabit) -> some View {
        let paper = habit.habitPaper
        let marked = marks[habit.id]
        let days = Array(habit.days.prefix(DeckWeekGridLayout.dayCount))
        let states = days.map { DeckHabitMarks.state($0, marked: marked, yesterday: card.habitsDay) }
        // Yesterday's dot is a control only when the habit was due then.
        let index = days.firstIndex { $0.date == card.habitsDay && $0.state != "off" }
        let run = DeckHabitMarks.streak(built: habit.streak, deckState: index.map { days[$0].state }, marked: marked)
        let notDue = days.contains { $0.date == card.habitsDay && $0.state == "off" }
        let shown = index.map { states[$0] }
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: HXSpace.xxs) {
                Text(verbatim: habit.label)
                    .font(AppFont.subheadline())
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)  // never cut the name at large text
                    .multilineTextAlignment(.leading)
                if let text = DeckHabitMarks.streakText(run) {
                    HXChip(paper: paper, label: text, lines: 2).padding(.top, HXSpace.xxs)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, HXSpace.xs)
            .padding(.trailing, HXSpace.sm)
            ForEach(Array(days.enumerated()), id: \.element.date) { offset, day in
                if offset == index {
                    markDot(states[offset], habit: habit, ink: paper.glow)
                } else {
                    DeckDot(state: states[offset], ink: paper.glow)
                }
            }
        }
        .frame(minHeight: rowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: DeckHabitMarks.spoken(habit, states: states, run: run,
                                                                 yesterday: shown ?? (notDue ? "off" : nil))))
        .accessibilityAddTraits(shown == nil ? [] : .isButton)
        .accessibilityAction { if let shown { mark(habit, DeckHabitMarks.tap(on: shown)) } }
        .accessibilityActions {
            if let shown {
                if shown != "done" { Button("Mark yesterday done") { mark(habit, "done") } }
                if shown != "missed" { Button("Mark yesterday missed") { mark(habit, "missed") } }
                if shown == "done" || shown == "missed" { Button("Clear yesterday") { mark(habit, nil) } }
            }
        }
    }

    /// Yesterday's dot, the row's one control: tap for done (again to clear), hold for the menu, headed by what
    /// counts as kept when the habit has a rule. Its neighbors don't take touches, so its hit area reaches past
    /// its 26 pt column to a full 44.
    private func markDot(_ shown: String, habit: DeckHabit, ink: Color) -> some View {
        Menu {
            if let rule = habit.rule {
                Section { markButtons(shown, habit: habit) } header: { Text(verbatim: rule) }
            } else {
                markButtons(shown, habit: habit)
            }
        } label: {
            DeckDot(state: shown, ink: ink)
                .animation(HXMotion.pop(reduceMotion: reduceMotion), value: shown)
                .frame(height: rowHeight)
                .contentShape(Rectangle().inset(by: -(HXSpace.rowCompact - DeckDots.column) / 2))
        } primaryAction: {
            mark(habit, DeckHabitMarks.tap(on: shown))
        }
    }

    @ViewBuilder
    private func markButtons(_ shown: String, habit: DeckHabit) -> some View {
        Button("Done", systemImage: "checkmark") { mark(habit, "done") }
        Button("Missed", systemImage: "xmark") { mark(habit, "missed") }
        if shown == "done" || shown == "missed" {
            Button("Clear", systemImage: "arrow.uturn.backward") { mark(habit, nil) }
        }
    }

    private func mark(_ habit: DeckHabit, _ status: String?) {
        withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) {
            viewModel.setStatus(habit.id, status, for: card)
        }
        if status == "done" { kept += 1 }
    }
}
