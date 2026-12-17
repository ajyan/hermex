import Charts
import SwiftUI

/// A Month section of Spending, named for `MoneySpendingView.monthSections`.
enum MoneySpendingSection: String, Identifiable {
    case headline, worth, whereItWent = "where", payday, weeks, log, ask
    var id: String { rawValue }
}

/// Spending, opened from Money's spending card. Month steps back through each month the log
/// covers, in `monthSections` order: the total against the usual and its pace, Worth a look, where
/// it went (with Needs a group and Your fixes), and every transaction; this month adds what's left
/// before payday (the rest of the next 30 days' bills behind Show all) and the weeks. Year sums up
/// the year so far, interest included. Questions start a chat with Atlas, which
/// answers from the same `spending.json`. Amounts follow Money's eye button.
struct MoneySpendingView: View {
    enum Span: String, CaseIterable, Identifiable {
        case month = "Month", year = "Year"
        var id: String { rawValue }
    }

    /// The Month view, top to bottom. A section with nothing to show for a month is left out.
    static let monthSections: [MoneySpendingSection] = [
        .headline, .worth, .whereItWent, .payday, .weeks, .log, .ask,
    ]

    let viewModel: MoneyViewModel
    let ask: (String) -> Void
    @State private var span = Span.month
    @State private var monthIndex = 0
    @State private var picked: String?
    @State private var showsAllWorth = false
    @State private var openWorth: String?
    @State private var showsAllLog = false
    @State private var showsAllBills = false
    @State private var fixModel: MoneyFixModel
    /// The charge Fix group is open for, with Spending as it stood when it opened.
    @State private var fixing: MoneyFixTarget?
    @State private var showsQueue = false
    @State private var showsFixes = false
    @State private var showsGuessed = false
    @State private var showsPaybacks = false
    /// The queue's end asked for Your fixes: pushed once the sheet is down.
    @State private var opensFixesAfterQueue = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The payday card's day column, wide enough for "Nov 18" at every text size.
    @ScaledMetric(relativeTo: .subheadline) private var billDayWidth: CGFloat = 50

    init(viewModel: MoneyViewModel, ask: @escaping (String) -> Void, span: Span = .month, monthIndex: Int = 0,
         picked: String? = nil, openWorth: String? = nil, showsAllBills: Bool = false) {
        self.viewModel = viewModel
        self.ask = ask
        _span = State(initialValue: span)
        _monthIndex = State(initialValue: monthIndex)
        _picked = State(initialValue: picked)
        _openWorth = State(initialValue: openWorth)
        _showsAllBills = State(initialValue: showsAllBills)
        _fixModel = State(initialValue: MoneyFixModel(client: viewModel.fixClient, reload: { [viewModel] in
            await viewModel.reloadSpending()
        }))
    }

    var body: some View {
        ScrollView {
            if let spending = viewModel.spending {
                VStack(alignment: .leading, spacing: 22) {
                    if viewModel.spendingError != nil {
                        Text(verbatim: "Couldn't refresh spending; showing the last read.")
                            .font(AppFont.caption())
                            .foregroundStyle(.hxSecondary)
                    }
                    if spending.year != nil { spanPicker }
                    if span == .year, let year = spending.year {
                        MoneySpendingYearSections(spending: spending, year: year, hidden: hidden, ask: ask)
                        yourFixes(spending)
                        questions
                    } else if let index = monthIndex(spending) {
                        month(spending, index: index)
                    } else {
                        yourFixes(spending)
                        questions
                    }
                    footer(spending)
                }
                // Month and Year trade places in place, as stepping between months does.
                .animation(HXMotion.swap(reduceMotion: reduceMotion), value: span)
                .padding(16)
                .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
            }
        }
        // Pinned over the foot, so it shows wherever the fixed row was.
        .safeAreaInset(edge: .bottom) {
            VStack {
                if let note = fixModel.note {
                    MoneyFixNote(note: note, model: fixModel)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
                }
            }
            .animation(HXMotion.panel(reduceMotion: reduceMotion), value: fixModel.note?.key)
        }
        // On this screen, which stays under the fix sheets: one haptic as the server takes a fix.
        .hxSensoryFeedback(.success, trigger: fixModel.landedFixes)
        .sheet(item: $fixing) { target in
            MoneyFixSheet(target: target, hidden: hidden, model: fixModel)
        }
        .sheet(isPresented: $showsQueue, onDismiss: {
            if opensFixesAfterQueue {
                opensFixesAfterQueue = false
                showsFixes = true
            }
        }) {
            if let spending = viewModel.spending {
                MoneyFixQueueSheet(spending: spending, hidden: hidden, model: fixModel) { opensFixesAfterQueue = true }
            }
        }
        .navigationDestination(isPresented: $showsFixes) {
            MoneyYourFixesView(viewModel: viewModel, model: fixModel)
        }
        .navigationDestination(isPresented: $showsGuessed) {
            MoneyGuessedView(viewModel: viewModel, model: fixModel)
        }
        .navigationDestination(isPresented: $showsPaybacks) {
            MoneyPaybacksView(viewModel: viewModel, model: fixModel)
        }
        .background(Color.hxCanvas.ignoresSafeArea())
        .hxNavigationTitle("Spending", subtitle: subtitle)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) { viewModel.toggleReveal() } } label: {
                    Image(systemName: viewModel.isHidden ? "eye" : "eye.slash")
                }
                .accessibilityLabel(Text(verbatim: viewModel.isHidden ? "Show amounts" : "Hide amounts"))
            }
        }
        .hidesMoneyOnResign(viewModel)
    }

    private var hidden: Bool { viewModel.isHidden }

    private var subtitle: String? {
        guard let spending = viewModel.spending else { return nil }
        let updated = spending.asOf.map { "Updated " + MoneyView.relativeTime($0) }
        return [viewModel.isFixture ? "Fixtures" : nil, updated].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Month and year

    /// The system segmented control, like Money's range: a control, so it wears the tint.
    private var spanPicker: some View {
        Picker(selection: $span) {
            ForEach(Span.allCases) { Text(verbatim: $0.rawValue).tag($0) }
        } label: {
            Text(verbatim: "Span")
        }
        .pickerStyle(.segmented)
    }

    /// The month on screen, or nil when the file has none.
    private func monthIndex(_ spending: MoneySpending) -> Int? {
        let count = spending.monthDetails.count
        return count == 0 ? nil : min(monthIndex, count - 1)
    }

    private func month(_ spending: MoneySpending, index: Int) -> some View {
        let months = spending.monthDetails
        let detail = months[index]
        return MoneySpendingMonthSections(
            spending: spending, detail: detail, hidden: hidden,
            older: index + 1 < months.count ? { step(to: index + 1) } : nil,
            newer: index > 0 ? { step(to: index - 1) } : nil,
            picked: $picked, showsAllWorth: $showsAllWorth, openWorth: $openWorth, showsAllLog: $showsAllLog, ask: ask,
            fix: spending.canFix && !fixModel.unsupported ? { fixing = MoneyFixTarget(row: $0, spending: spending) } : nil,
            placeUnplaced: spending.canFix && !spending.unplaced.isEmpty && !fixModel.unsupported ? { showsQueue = true } : nil,
            openFixes: fixCount(spending).map { _ in { showsFixes = true } },
            openGuessed: spending.canFix && !spending.guessed.isEmpty && !fixModel.unsupported ? { showsGuessed = true } : nil,
            openPaybacks: spending.canFix && !spending.paybacks.isEmpty && !fixModel.unsupported ? { showsPaybacks = true } : nil
        ) { id in
            section(id, spending, detail)
        }
    }

    private func step(to index: Int) {
        withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) {
            monthIndex = index
            picked = nil
            showsAllWorth = false
            openWorth = nil
            showsAllLog = false
            showsAllBills = false
        }
    }

    /// The sections the screen owns, this month's own (`detail` current): Before payday, the weeks and Ask Atlas.
    @ViewBuilder
    private func section(_ id: MoneySpendingSection, _ spending: MoneySpending, _ detail: MoneySpending.MonthDetail?) -> some View {
        let current = detail?.current == true
        switch id {
        case .payday:
            if current, let payday = spending.payday {
                beforePayday(payday, spending)
            } else if current, !spending.due.isEmpty {
                comingUp(spending)
            }
        case .weeks:
            if current, spending.weeks.count > 1 { weeks(spending.weeks) }
        case .ask:
            questions
        case .headline, .worth, .whereItWent, .log:
            EmptyView()
        }
    }

    // MARK: Your fixes

    /// How many fixes are saved, or nil when there are none or they can't be changed here.
    private func fixCount(_ spending: MoneySpending) -> Int? {
        guard spending.canFix, !fixModel.unsupported, let fixes = spending.fixes, !fixes.isEmpty else { return nil }
        return fixes.count
    }

    /// The way to every fix saved, on its own card where there's no Where it went (the year).
    @ViewBuilder
    private func yourFixes(_ spending: MoneySpending) -> some View {
        if let count = fixCount(spending) {
            MoneyYourFixesRow(count: count) { showsFixes = true }
                .hxCard()
        }
    }

    // MARK: Questions

    /// The questions Personal Finance answers, each starting a chat with Atlas.
    private var questions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Ask Atlas")
            // Wrapped, so every question shows whole.
            FlowRow(spacing: 8) {
                ForEach(MoneyQuestions.all, id: \.self) { question in
                    MoneyAskChip(question: question) { ask(question) }
                }
            }
        }
    }

    // MARK: Before payday

    /// The days to payday as dots, the bills before it and what's left after them; Show all adds the
    /// rest of the next 30 days' bills, with their account, so there's one look ahead.
    private func beforePayday(_ payday: MoneySpending.Payday, _ spending: MoneySpending) -> some View {
        let days = MoneySpendingCopy.daysUntil(payday, today: spending.month?.end)
        return VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Before payday", trailing: MoneySpendingCopy.weekdayLabel(payday.next))
            VStack(alignment: .leading, spacing: 10) {
                if !days.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(days, id: \.day) { day in
                            DeckDot(state: day.state, ink: HermexPaper.money.glow)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: MoneySpendingCopy.dotsLabel(days)))
                }
                // Payday's bills all come out of the account the Left line names.
                ForEach(payday.due) { billRow($0, account: nil) }
                if let left = payday.left {
                    Divider().overlay(HermexPaper.money.edge)
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: MoneySpendingCopy.leftLabel(payday, spending))
                            .font(AppFont.subheadline(weight: .semibold))
                            .foregroundStyle(Color.hxTextPrimary)
                        Spacer()
                        Text(verbatim: MoneyFormat.cents(left, hidden: hidden))
                            .font(AppFont.display(style: .title3, weight: .semibold))
                            .foregroundStyle(left < 0 ? Color.hxDanger : HermexPaper.money.glow)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
                laterBills(spending)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hxCardSurface(.wash(.money))
        }
    }

    /// The rest of the next 30 days behind Show all, in the card's color (a control on Money's paper).
    @ViewBuilder
    private func laterBills(_ spending: MoneySpending) -> some View {
        let later = MoneySpendingCopy.laterBills(spending)
        if !later.isEmpty {
            if showsAllBills {
                Divider().overlay(HermexPaper.money.edge) // design-drift: allow the paper's edge hairline, like the Left line's above (HXRowDivider is a neutral card's)
                Text(verbatim: "Also due in the next 30 days")
                    .font(AppFont.caption(weight: .medium))
                    .foregroundStyle(.hxSecondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(later) { billRow($0, account: spending.account($0.account)?.label) }
            }
            // The 44 pt target reaches into the card's padding, so the words keep the card's margins.
            MoneyShowAllButton(title: MoneySpendingCopy.laterBillsToggle(later.count, showsAll: showsAllBills),
                               showsAll: $showsAllBills, inset: 0)
                .tint(HermexPaper.money.glow)
                .padding(.top, -6)
                .padding(.bottom, -12)
        }
    }

    /// A bill on the payday card: its day in a fixed column so the names line up (the header names
    /// payday's weekday and the dots carry the days), the name over its account when it isn't the
    /// pay account, and the amount, "about" when estimated, never wrapped.
    private func billRow(_ bill: MoneySpending.Due, account: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: MoneyPoint.label(day: bill.day))
                .foregroundStyle(.hxSecondary)
                .frame(width: billDayWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                // Two lines at large text, so a name keeps more than its first letters.
                Text(verbatim: bill.name).foregroundStyle(Color.hxTextPrimary).lineLimit(2)
                if let account {
                    Text(verbatim: account).font(AppFont.caption()).foregroundStyle(.hxSecondary).lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            Text(verbatim: (bill.estimate ? "about " : "") + MoneyFormat.cents(bill.amount, hidden: hidden))
                .foregroundStyle(Color.hxTextPrimary)
                .monospacedDigit()
                .fixedSize()
        }
        .font(AppFont.subheadline())
        .accessibilityElement(children: .combine)
    }

    // MARK: Coming up

    /// The next 30 days' bills on their own, for a file without a payday.
    private func comingUp(_ spending: MoneySpending) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Coming up", trailing: "next 30 days")
            VStack(spacing: 0) {
                ForEach(Array(spending.due.enumerated()), id: \.element.id) { offset, bill in
                    if offset > 0 { Divider().overlay(Color.hxSeparator).padding(.leading, 12) }
                    HStack(spacing: 10) {
                        Text(verbatim: MoneyPoint.label(day: bill.day))
                            .font(AppFont.subheadline(weight: .medium))
                            .foregroundStyle(Color.hxTextSecondary)
                            .frame(minWidth: 52, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: bill.name).font(AppFont.subheadline()).foregroundStyle(Color.hxTextPrimary).lineLimit(1)
                            if let account = spending.account(bill.account) {
                                Text(verbatim: account.label).font(AppFont.caption()).foregroundStyle(Color.hxTextSecondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 6)
                        Text(verbatim: (bill.estimate ? "about " : "") + MoneyFormat.cents(bill.amount, hidden: hidden))
                            .font(AppFont.subheadline())
                            .foregroundStyle(Color.hxTextPrimary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .accessibilityElement(children: .combine)
                }
            }
            .hxCard()
        }
    }

    // MARK: Weeks

    /// The weeks as one line on a neutral card, like the pace chart: dated at a few weeks along the
    /// bottom, the average dotted, and the caption under it.
    private func weeks(_ weeks: [MoneySpending.Week]) -> some View {
        let average = weeks.map(\.spent).reduce(0, +) / Double(weeks.count)
        let starts = weeks.map { MoneyPoint.dayFormatter.date(from: $0.start) ?? .distantPast }
        let ticks = MoneySpendingCopy.weekTicks(weeks.count)
        return VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Week by week", trailing: "\(weeks.count) weeks")
            VStack(alignment: .leading, spacing: 6) {
                Chart {
                    RuleMark(y: .value("Average", average))
                        .foregroundStyle(Color.hxTextSecondary.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [1, 4]))
                    ForEach(Array(weeks.enumerated()), id: \.element.id) { index, week in
                        LineMark(x: .value("Week", starts[index]), y: .value("Spent", week.spent))
                            .foregroundStyle(HermexPaper.money.glow)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        PointMark(x: .value("Week", starts[index]), y: .value("Spent", week.spent))
                            .foregroundStyle(HermexPaper.money.glow)
                            .symbolSize(18)
                    }
                }
                .chartXAxis {
                    // The ends anchor inward so their dates stay inside the card.
                    AxisMarks(values: ticks.map { starts[$0] }) { value in
                        AxisValueLabel(anchor: value.index == 0 ? .topLeading
                                       : value.index == ticks.count - 1 ? .topTrailing : .top) {
                            Text(verbatim: value.as(Date.self).map { MoneyPoint.label($0) } ?? "")
                                .font(AppFont.caption2())
                                .foregroundStyle(.hxSecondary)
                        }
                    }
                }
                .chartYAxis(.hidden)
                .frame(height: 112)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "Spending by week"))
                .accessibilityValue(Text(verbatim: MoneySpendingCopy.weeksValue(weeks, hidden: hidden)))
                Text(verbatim: "Dotted line: \(MoneyFormat.amount(average, hidden: hidden)) a week on average. Rent weeks run high.")
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
            }
            .padding(12)
            .hxCard()
        }
    }

    // MARK: Footer

    private func footer(_ spending: MoneySpending) -> some View {
        Text(verbatim: MoneySpendingCopy.footer(spending))
            .font(AppFont.caption())
            .foregroundStyle(Color.hxTextSecondary)
    }
}
