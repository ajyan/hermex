import SwiftUI

/// One habit on the habit card (the vault's `habits.card`): its name, the paper its dots wear, the week
/// holding yesterday as Monday–Sunday day states (`off` on a day it isn't due), what counts as kept on the day he
/// marks (`rule`) and its small version that still counts (`minimum`), what he said that day's hour was for
/// (`planned`), and a fixed daily reminder (`remind`, "HH:mm", on weekdays only when `remindDays` says so).
struct DeckHabit: Decodable, Equatable, Identifiable {
    let id: String
    let label: String
    let paper: String?
    let days: [DeckDay]
    let rule: String?
    let minimum: String?
    let planned: String?
    let remind: String?
    let remindDays: String?
    /// The server marks it while pages about her are paused, and the card, its plan and its reminders leave it out.
    let isAboutHer: Bool

    private enum CodingKeys: String, CodingKey { case id, label, paper, days, rule, minimum, planned, remind, remindDays, aboutHer }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        paper = Self.text(c, .paper)
        days = ((try? c.decodeIfPresent([Lossy<DeckDay>].self, forKey: .days)) ?? []).compactMap(\.value)
        rule = Self.text(c, .rule)
        minimum = Self.text(c, .minimum)
        planned = Self.text(c, .planned)
        remind = Self.text(c, .remind).flatMap { DeckClock.minutes($0) == nil ? nil : $0 }
        remindDays = Self.text(c, .remindDays)
        isAboutHer = (try? c.decodeIfPresent(Bool.self, forKey: .aboutHer)) ?? false
    }

    private static func text(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        (try? c.decodeIfPresent(String.self, forKey: key)).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The paper the habit's dots and chips wear: the vault's, never `opener` (amber means waiting on
    /// you), else Atlas's plain one.
    var habitPaper: HermexPaper {
        if let named = HermexPaper.named(paper), named != .opener { return named }
        return .plain
    }

    /// Whether the habit is due today, so a miss yesterday makes today count.
    var isDueToday: Bool { days.contains { $0.state == "today" } }
}

/// His own plan for the hard hour, shown under the habits when he has written one, and a daily notification at
/// `time` ("HH:mm") when it has one.
struct DeckHardHour: Decodable, Equatable {
    let text: String
    var time: String? = nil
}

/// "HH:mm" times on the habit card: the vault's reminder and start times, and the plan's start time he picks.
enum DeckClock {
    /// Minutes past midnight for "HH:mm", nil for anything else.
    static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]), (0..<24).contains(hour), (0..<60).contains(minute)
        else { return nil }
        return hour * 60 + minute
    }

    static func text(minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60)
    }

    /// The time on `day`, nil for a time that isn't one.
    static func date(_ text: String, on day: Date, calendar: Calendar = .current) -> Date? {
        guard let total = minutes(text) else { return nil }
        return calendar.date(bySettingHour: total / 60, minute: total % 60, second: 0, of: day)
    }

    /// "1:00 PM" in his locale's clock.
    static func label(_ text: String, calendar: Calendar = .current) -> String {
        date(text, on: calendar.startOfDay(for: Date()), calendar: calendar)?
            .formatted(.dateTime.hour().minute()) ?? text
    }

    /// The next whole hour after `now`, for Other's first pick, stepped past the times already offered.
    static func nextHour(after now: Date, avoiding offered: [String], calendar: Calendar = .current) -> String {
        var total = (calendar.component(.hour, from: now) + 1) * 60
        while offered.contains(text(minutes: total)) { total += 30 }
        return text(minutes: total)
    }
}

/// What the habit card shows for a mark he made on this deck, over what the deck was built with.
enum DeckHabitMarks {
    /// The day's dot: his mark on yesterday when he has made one, else the deck's own state.
    static func state(_ day: DeckDay, marked: String?, yesterday: String?) -> String {
        guard day.date == yesterday, let marked else { return day.state }
        return marked
    }

    /// A tap on yesterday's dot, like the tracker's check-in dot: done when it isn't, and cleared when it is.
    /// The minimum and a miss are said on purpose, from the dot's menu, so a second tap never records either.
    static func tap(on shown: String) -> String? {
        shown == "done" ? nil : "done"
    }

    /// Never miss twice: a habit missed yesterday and due today gets a "Today counts" chip.
    static func todayCounts(_ habit: DeckHabit, shown: String?) -> Bool {
        shown == "missed" && habit.isDueToday
    }

    /// "12:30 PM M–F", "8:30 PM daily": the chip under a habit with a fixed reminder, short enough for the
    /// name column.
    static func reminderChip(_ habit: DeckHabit) -> String? {
        reminderLabel(habit)?.replacingOccurrences(of: "weekdays", with: "M–F")
    }

    /// "12:30 PM weekdays", "8:30 PM daily": the reminder as VoiceOver says it.
    static func reminderLabel(_ habit: DeckHabit) -> String? {
        guard let remind = habit.remind else { return nil }
        return "\(DeckClock.label(remind)) \(habit.remindDays == "weekdays" ? "weekdays" : "daily")"
    }

    /// The line under the grid: tap for done, hold for the rest, and what a half dot means when one can show.
    static func hint(day: String, anyMinimum: Bool) -> String {
        anyMinimum
            ? "Tap \(day)'s ring if you kept it. Hold for Minimum or Missed. A half dot is the minimum."
            : "Tap \(day)'s ring if you kept it. Hold for Missed."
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

    /// "Wednesday", the day the card marks.
    static func dayName(_ habitsDay: String?) -> String? {
        habitsDay.flatMap { DailyDeckPaths.date(day: $0) }?.formatted(.dateTime.weekday(.wide))
    }

    /// The note under today's plan: after a miss, that today counts and the minimum is enough; with a start time,
    /// the one reminder; otherwise what counts on a hard day.
    static func planNote(missedDay: String?, time: String?, minimum: String?) -> String? {
        if let missedDay {
            return "\(missedDay) slipped, so today counts." + (minimum.map { " \($0) is enough." } ?? "")
        }
        let reminder = time.map { "One reminder at \(DeckClock.label($0)) starts the timer." }
        let hard = minimum.map { "On a hard day, \($0.prefix(1).lowercased() + $0.dropFirst()) counts." }
        let note = [reminder, hard].compactMap { $0 }.joined(separator: " ")
        return note.isEmpty ? nil : note
    }

    /// The row for VoiceOver: the habit, its rule and plan, the week's kept days and where yesterday stands.
    static func spoken(_ habit: DeckHabit, states: [String], yesterday: String?, todayCounts: Bool = false) -> String {
        let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        let done = zip(names, states).filter { $0.1 == "done" }.map(\.0)
        let small = zip(names, states).filter { $0.1 == "min" }.map(\.0)
        var week = done.isEmpty ? "none done this week" : "done \(done.joined(separator: ", "))"
        if !small.isEmpty { week += ", minimum \(small.joined(separator: ", "))" }
        let last: String? = switch yesterday {
        case "done": "yesterday done"
        case "min": "yesterday at its minimum"
        case "missed": "yesterday missed"
        case "ask": "yesterday not marked yet"
        case "off": "not due yesterday"
        default: nil
        }
        let planned = habit.planned.map { "planned: \($0)" }
        let reminder = reminderLabel(habit).map { "reminder \($0)" }
        return [habit.label, habit.rule, planned, todayCounts ? "today counts" : nil, reminder, week, last]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

/// The habit card: the week as the tracker's grid (a flexible name column, seven fixed day columns under the
/// weekday letters), a row per habit in its own paper with its chips under the name, a hairline between habits,
/// and yesterday's plan in one line under the week. He marks yesterday himself: a tap for done (again to clear),
/// a hold for Minimum or Missed; a miss asks, optionally, what got in the way. The marks file with the deck as
/// the answer's `statuses`, the reasons as its `notes`. Numbers are dots: the week is the count, no streak.
struct DeckHabitsCard: View {
    let card: DeckCard
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 44
    /// Bumped when a mark becomes done or the minimum, for the haptic; a miss or a clear is silent.
    @State private var kept = 0

    private var marks: [String: String] { viewModel.answer(for: card)?.statuses ?? [:] }
    private var why: [String: String] { viewModel.answer(for: card)?.notes ?? [:] }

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
            Text(verbatim: DeckHabitMarks.hint(day: day, anyMinimum: card.habits.contains { $0.minimum != nil }))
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
            if let time = card.hardHour?.time {
                HXChip(paper: .plain, symbol: "bell", label: "Comes back at \(DeckClock.label(time))")
                    .padding(.top, HXSpace.sm)
            }
        }
    }

    /// Whether any habit was due yesterday, so there is a ring to tap (on a Sunday, a weekdays habit has none).
    private var anyDueYesterday: Bool {
        card.habits.contains { habit in habit.days.contains { $0.date == card.habitsDay && $0.state != "off" } }
    }

    /// "Wednesday", the day he is marking.
    private var yesterdayName: String? { DeckHabitMarks.dayName(card.habitsDay) }

    private func row(_ habit: DeckHabit) -> some View {
        let paper = habit.habitPaper
        let marked = marks[habit.id]
        let days = Array(habit.days.prefix(DeckWeekGridLayout.dayCount))
        let states = days.map { DeckHabitMarks.state($0, marked: marked, yesterday: card.habitsDay) }
        // Yesterday's dot is a control only when the habit was due then.
        let index = days.firstIndex { $0.date == card.habitsDay && $0.state != "off" }
        let notDue = days.contains { $0.date == card.habitsDay && $0.state == "off" }
        let shown = index.map { states[$0] }
        let counts = DeckHabitMarks.todayCounts(habit, shown: shown)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: HXSpace.xxs) {
                    Text(verbatim: habit.label)
                        .font(AppFont.subheadline())
                        .foregroundStyle(Color.hxTextPrimary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)  // never cut the name at large text
                        .multilineTextAlignment(.leading)
                    if counts {
                        HXChip(paper: paper, label: "Today counts").padding(.top, HXSpace.xxs)
                    } else if let reminder = DeckHabitMarks.reminderChip(habit) {
                        HXChip(paper: paper, symbol: "bell", label: reminder, lines: 2).padding(.top, HXSpace.xxs)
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
            .accessibilityLabel(Text(verbatim: DeckHabitMarks.spoken(habit, states: states,
                                                                     yesterday: shown ?? (notDue ? "off" : nil),
                                                                     todayCounts: counts)))
            .accessibilityAddTraits(shown == nil ? [] : .isButton)
            .accessibilityAction { if let shown { mark(habit, DeckHabitMarks.tap(on: shown)) } }
            .accessibilityActions {
                if let shown {
                    if shown != "done" { Button("Mark yesterday done") { mark(habit, "done") } }
                    if shown != "min", habit.minimum != nil { Button("Mark yesterday at its minimum") { mark(habit, "min") } }
                    if shown != "missed" { Button("Mark yesterday missed") { mark(habit, "missed") } }
                    if ["done", "min", "missed"].contains(shown) { Button("Clear yesterday") { mark(habit, nil) } }
                }
            }
            if shown == "missed", !card.habitReasons.isEmpty {
                reasons(habit)
                    .transition(HXMotion.disclosureTransition(reduceMotion: reduceMotion))
            }
        }
        .animation(HXMotion.disclosure(reduceMotion: reduceMotion), value: shown == "missed")
    }

    /// What got in the way, asked under a habit he just marked missed: one optional pick, filed as the answer's
    /// `notes[habit]`; a second tap on the chosen one takes it back. Sunday's review reads them.
    private func reasons(_ habit: DeckHabit) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.sm) {
            Text(verbatim: "What got in the way\(yesterdayName.map { " on \($0)" } ?? "")?")
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(.hxSecondary)
            FlowRow(spacing: HXSpace.sm, rowSpacing: dynamicTypeSize.isAccessibilitySize ? HXSpace.sm : 0) {
                ForEach(card.habitReasons, id: \.self) { reason in
                    let chosen = why[habit.id] == reason
                    ChoiceButton(title: reason, isSelected: chosen) {
                        viewModel.setNote(habit.id, chosen ? "" : reason, for: card)
                    }
                }
            }
            Text(verbatim: "Optional. Sunday's review shows the pattern.")
                .font(AppFont.footnote())
                .foregroundStyle(.hxSecondary)
        }
        .padding(.top, HXSpace.xs)
        .padding(.bottom, HXSpace.md)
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
        if let minimum = habit.minimum {
            Button { mark(habit, "min") } label: {
                Text(verbatim: "Minimum")
                Text(verbatim: minimum)
                Image(systemName: "circle.lefthalf.filled")
            }
        }
        Button("Missed", systemImage: "xmark") { mark(habit, "missed") }
        if ["done", "min", "missed"].contains(shown) {
            Button("Clear", systemImage: "arrow.uturn.backward") { mark(habit, nil) }
        }
    }

    private func mark(_ habit: DeckHabit, _ status: String?) {
        withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) {
            viewModel.setStatus(habit.id, status, for: card)
            if status != "missed", why[habit.id] != nil { viewModel.setNote(habit.id, "", for: card) }
        }
        if status == "done" || status == "min" { kept += 1 }
    }
}
