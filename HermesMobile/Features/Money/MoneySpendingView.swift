import Charts
import SwiftUI

/// A Month section of Spending, named for `MoneySpendingView.monthSections`.
enum MoneySpendingSection: String, Identifiable {
    case headline, worth, whereItWent = "where", payday, due, weeks, interest, log, fixes, ask
    var id: String { rawValue }
}

/// Spending, opened from Money's spending card. Month steps back through each month the log
/// covers, in `monthSections` order: the total against the usual and its pace, Worth a look, where
/// it went, and every transaction; this month adds what's left before payday, what's due, the
/// weeks and interest. Year sums up the year so far. Questions start a chat with Atlas, which
/// answers from the same `spending.json`. Amounts follow Money's eye button.
struct MoneySpendingView: View {
    enum Span: String, CaseIterable, Identifiable {
        case month = "Month", year = "Year"
        var id: String { rawValue }
    }

    /// The Month view, top to bottom. A section with nothing to show for a month is left out.
    static let monthSections: [MoneySpendingSection] = [
        .headline, .worth, .whereItWent, .payday, .due, .weeks, .interest, .log, .fixes, .ask,
    ]

    let viewModel: MoneyViewModel
    let ask: (String) -> Void
    @State private var span = Span.month
    @State private var monthIndex = 0
    @State private var picked: String?
    @State private var showsAllWorth = false
    @State private var openWorth: String?
    @State private var showsAllLog = false
    @State private var fixModel: MoneyFixModel
    /// The charge Fix group is open for, with Spending as it stood when it opened.
    @State private var fixing: MoneyFixTarget?
    @State private var showsQueue = false
    @State private var showsFixes = false
    /// The queue's end asked for Your fixes: pushed once the sheet is down.
    @State private var opensFixesAfterQueue = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(viewModel: MoneyViewModel, ask: @escaping (String) -> Void, span: Span = .month, monthIndex: Int = 0,
         picked: String? = nil, openWorth: String? = nil) {
        self.viewModel = viewModel
        self.ask = ask
        _span = State(initialValue: span)
        _monthIndex = State(initialValue: monthIndex)
        _picked = State(initialValue: picked)
        _openWorth = State(initialValue: openWorth)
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
                        MoneySpendingYearSections(year: year, hidden: hidden, ask: ask)
                        section(.fixes, spending, nil)
                        section(.ask, spending, nil)
                    } else if let index = monthIndex(spending) {
                        month(spending, index: index)
                    } else {
                        section(.fixes, spending, nil)
                        section(.ask, spending, nil)
                    }
                    footer(spending)
                }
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
            placeUnplaced: spending.canFix && !spending.unplaced.isEmpty && !fixModel.unsupported ? { showsQueue = true } : nil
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
        }
    }

    /// The sections the screen owns: this month's own (`detail` current), and Your fixes and Ask
    /// Atlas, which the year shows too.
    @ViewBuilder
    private func section(_ id: MoneySpendingSection, _ spending: MoneySpending, _ detail: MoneySpending.MonthDetail?) -> some View {
        let current = detail?.current == true
        switch id {
        case .payday:
            if current, let payday = spending.payday { beforePayday(payday, spending) }
        case .due:
            if current, !spending.due.isEmpty { comingUp(spending) }
        case .weeks:
            if current, spending.weeks.count > 1 { weeks(spending.weeks) }
        case .interest:
            if current, let interest = spending.interest, interest.total > 0 { interestSection(interest, spending) }
        case .fixes:
            if spending.canFix, !fixModel.unsupported, let fixes = spending.fixes, !fixes.isEmpty { yourFixes(fixes) }
        case .ask:
            questions
        case .headline, .worth, .whereItWent, .log:
            EmptyView()
        }
    }

    // MARK: Your fixes

    /// The way to every fix saved, to take one back.
    private func yourFixes(_ fixes: [MoneySpending.Fix]) -> some View {
        Button { showsFixes = true } label: {
            HStack(spacing: 8) {
                Text(verbatim: "Your fixes")
                    .font(AppFont.subheadline(weight: .medium))
                    .foregroundStyle(Color.hxTextPrimary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(AppFont.caption(weight: .semibold))
                    .foregroundStyle(.hxSecondary)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.chatTactile(.card))
        .hxCard()
        .accessibilityLabel(Text(verbatim: fixes.count == 1 ? "Your fixes, 1 fix" : "Your fixes, \(fixes.count) fixes"))
        .accessibilityHint(Text(verbatim: "Lists the groups you changed, to take one back"))
    }

    // MARK: Questions

    /// The questions Personal Finance answers, each starting a chat with Atlas.
    private var questions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Ask Atlas")
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(MoneyQuestions.all, id: \.self) { question in
                        askChip(question)
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -16)
        }
    }

    private func askChip(_ question: String, symbol: String = "bubble.left") -> some View {
        Button { ask(question) } label: {
            HXChip(paper: .money, symbol: symbol, label: question)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.chatTactile(.capsule))
        .accessibilityHint(Text(verbatim: "Starts a chat with Atlas"))
    }

    // MARK: Before payday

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
                ForEach(payday.due) { bill in
                    HStack {
                        Text(verbatim: MoneySpendingCopy.weekdayLabel(bill.day)).foregroundStyle(Color.hxTextSecondary)
                            .frame(minWidth: 82, alignment: .leading)
                        Text(verbatim: bill.name).foregroundStyle(Color.hxTextPrimary).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(verbatim: (bill.estimate ? "about " : "") + MoneyFormat.cents(bill.amount, hidden: hidden))
                            .foregroundStyle(Color.hxTextPrimary)
                            .monospacedDigit()
                    }
                    .font(AppFont.subheadline())
                    .accessibilityElement(children: .combine)
                }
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
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hxCardSurface(.wash(.money))
        }
    }

    // MARK: Coming up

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

    private func weeks(_ weeks: [MoneySpending.Week]) -> some View {
        let average = weeks.map(\.spent).reduce(0, +) / Double(weeks.count)
        return VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Week by week", trailing: "\(weeks.count) weeks")
            Chart {
                RuleMark(y: .value("Average", average))
                    .foregroundStyle(Color.hxTextSecondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [1, 4]))
                ForEach(weeks) { week in
                    LineMark(x: .value("Week", MoneyPoint.dayFormatter.date(from: week.start) ?? .distantPast),
                             y: .value("Spent", week.spent))
                        .foregroundStyle(HermexPaper.money.glow)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("Week", MoneyPoint.dayFormatter.date(from: week.start) ?? .distantPast),
                              y: .value("Spent", week.spent))
                        .foregroundStyle(HermexPaper.money.glow)
                        .symbolSize(18)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 96)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Spending by week"))
            .accessibilityValue(Text(verbatim: MoneySpendingCopy.weeksValue(weeks, hidden: hidden)))
            Text(verbatim: "Dotted line: \(MoneyFormat.amount(average, hidden: hidden)) a week on average. Rent weeks run high.")
                .font(AppFont.caption())
                .foregroundStyle(Color.hxTextSecondary)
        }
    }

    // MARK: Interest

    private func interestSection(_ interest: MoneySpending.Interest, _ spending: MoneySpending) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Interest this year", trailing: interest.since.map { MoneySpendingCopy.sinceLabel($0) })
            VStack(spacing: 0) {
                ForEach(Array(interest.accounts.enumerated()), id: \.element.id) { offset, row in
                    if offset > 0 { Divider().overlay(Color.hxSeparator).padding(.leading, 12) }
                    let account = spending.account(row.account)
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: account?.label ?? "Card").foregroundStyle(Color.hxTextPrimary).lineLimit(1)
                            if let limit = account?.limit {
                                Text(verbatim: "\(MoneyFormat.amount(limit, hidden: hidden)) limit")
                                    .font(AppFont.caption())
                                    .foregroundStyle(Color.hxTextSecondary)
                            }
                        }
                        Spacer()
                        Text(verbatim: MoneyFormat.cents(row.amount, hidden: hidden))
                            .foregroundStyle(Color.hxTextPrimary)
                            .monospacedDigit()
                    }
                    .font(AppFont.subheadline())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                }
            }
            .hxCard()
            askChip(MoneyQuestions.apr, symbol: "percent")
        }
    }

    // MARK: Footer

    private func footer(_ spending: MoneySpending) -> some View {
        Text(verbatim: MoneySpendingCopy.footer(spending))
            .font(AppFont.caption())
            .foregroundStyle(Color.hxTextSecondary)
    }
}
