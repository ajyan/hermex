import SwiftUI

/// Money: net worth from the vault's snapshot. A big number, a chart you scrub, the week's
/// market card, the month's spending card, then accounts. Amounts open hidden, show only from the eye button, and hide
/// again whenever the app or the screen goes away, so the app can be shown without showing them.
/// Pushed from the drawer as `.money`.
struct MoneyView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var viewModel: MoneyViewModel
    @State private var showsMarket = false
    @State private var showsSpending = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Starts a new chat with these words in the composer (the shell's Ask Atlas).
    private let ask: (String) -> Void

    init(server: URL, ask: @escaping (String) -> Void = { _ in }) {
        self.init(viewModel: MoneyViewModel(server: server), ask: ask)
    }

    init(viewModel: MoneyViewModel, ask: @escaping (String) -> Void = { _ in }) {
        _viewModel = State(initialValue: viewModel)
        self.ask = ask
    }

    var body: some View {
        content
            .hxLoadSwap(phase)
            .hxNavigationTitle("Money", subtitle: subtitle)
            .background(Color.hxCanvas.ignoresSafeArea())
            .toolbar {
                if viewModel.state == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) { viewModel.toggleReveal() } } label: {
                            Image(systemName: viewModel.isHidden ? "eye" : "eye.slash")
                        }
                        .accessibilityLabel(Text(verbatim: viewModel.isHidden ? "Show amounts" : "Hide amounts"))
                    }
                }
            }
            .navigationDestination(isPresented: $showsMarket) {
                MoneyMarketView(viewModel: viewModel)
            }
            .navigationDestination(isPresented: $showsSpending) {
                MoneySpendingView(viewModel: viewModel, ask: ask)
            }
            .task { await viewModel.load() }
            .hidesMoneyOnResign(viewModel)
            .onDisappear {
                // The market and spending cards are part of Money; anywhere else hides the amounts again.
                if !showsMarket && !showsSpending { viewModel.hide() }
            }
    }

    private var subtitle: String? {
        guard let asOf = viewModel.snapshot?.asOf else { return nil }
        return (viewModel.isFixture ? "Fixtures · " : "") + "Updated " + MoneyView.relativeTime(asOf)
    }

    /// Which branch shows, for `.hxLoadSwap`; never the snapshot itself.
    private var phase: Int {
        switch viewModel.state {
        case .idle, .loading: 0
        case .ready: 1
        case .needsWorkspace: 2
        case .noSnapshot: 3
        case .failed: 4
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            HXModuleHomePlaceholder(name: "Money", paper: .money)
        case .needsWorkspace(let paths):
            workspacePicker(paths)
        case .noSnapshot:
            ContentUnavailableView {
                Label { Text(verbatim: "No money snapshot yet") } icon: { Image(systemName: "chart.line.uptrend.xyaxis") }
            } description: {
                Text(verbatim: "Run the money-morning job on your server.")
            } actions: {
                Button { Task { await viewModel.load() } } label: { Text(verbatim: "Check again") }
            }
        case .failed(let message):
            HXFailedView(title: "Couldn't load Money", message: message) {
                Task { await viewModel.load() }
            }
        case .ready:
            if let snapshot = viewModel.snapshot { ready(snapshot) }
        }
    }

    /// The Daily Brief's own question, asked here so Money is never a dead end. The choice is shared.
    private func workspacePicker(_ paths: [String]) -> some View {
        HXList {
            Section {
                ForEach(paths, id: \.self) { path in
                    Button { Task { await viewModel.chooseWorkspace(path) } } label: {
                        Text(verbatim: path).font(AppFont.body()).foregroundStyle(Color.hxTextPrimary)
                    }
                }
            } header: {
                Text(verbatim: "Which workspace is your vault?")
            } footer: {
                Text(verbatim: "The Daily Brief reads from the same one.")
            }
        }
    }

    /// The module home order (DESIGN.md § Module home): net worth and its chart on Money's card,
    /// then this week (why it moved, spending), then the accounts.
    private func ready(_ snapshot: MoneySnapshot) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HXSpace.lg) {
                if let refreshError = viewModel.refreshError {
                    HXFailedView(title: "Couldn't refresh", message: refreshError, style: .inline) {
                        Task { await viewModel.load() }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    MoneyHeadline(viewModel: viewModel)
                    MoneyScrubChart(viewModel: viewModel)
                        .frame(height: 170)
                    rangePicker
                }
                .padding(HXSpace.lg)
                .hxCardSurface(.glow(.money))
                thisWeek(snapshot)
                accounts(snapshot)
            }
            .padding(HXSpace.lg)
            .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
        }
        .scrollDisabled(viewModel.isScrubbing)
        .refreshable { await viewModel.load() }
    }

    /// Why net worth moved this week and the month's spending, under one header.
    @ViewBuilder
    private func thisWeek(_ snapshot: MoneySnapshot) -> some View {
        let spending = viewModel.spending
        if snapshot.week != nil || spending?.month != nil || viewModel.spendingError != nil || snapshot.holdingsMissing {
            VStack(alignment: .leading, spacing: 8) {
                HXSectionHeader(title: "This week")
                if let week = snapshot.week { whyCard(week) }
                if let spending, let month = spending.month {
                    spendingCard(spending, month)
                    if viewModel.spendingError != nil {
                        Text(verbatim: "Couldn't refresh spending; showing the last read.")
                            .font(AppFont.caption())
                            .foregroundStyle(Color.hxTextSecondary)
                    }
                } else if let spendingError = viewModel.spendingError {
                    HXFailedView(title: "Couldn't load spending", message: spendingError, style: .inline) {
                        Task { await viewModel.load() }
                    }
                }
                if snapshot.holdingsMissing {
                    Text(verbatim: "Add finance/sync/holdings.yaml in your vault to split out the market.")
                        .font(AppFont.caption())
                        .foregroundStyle(Color.hxTextSecondary)
                }
            }
        }
    }

    // MARK: Range

    /// The system segmented control, like the Sleep screen's span: a control, so it wears the
    /// tint, never the gain or loss color.
    private var rangePicker: some View {
        Picker(selection: Binding(get: { viewModel.range }, set: { viewModel.range = $0 })) {
            ForEach(MoneyRange.allCases) { range in
                Text(verbatim: range.rawValue)
                    .accessibilityLabel(Text(verbatim: range.spokenName))
                    .tag(range)
            }
        } label: {
            Text(verbatim: "Range")
        }
        .pickerStyle(.segmented)
    }

    // MARK: Market

    private func indexChips(_ indexes: [MoneyIndex]) -> some View {
        FlowRow(spacing: 6) {
            ForEach(indexes) { index in
                HXChip(paper: .money, label: index.name) {
                    Text(verbatim: MoneyFormat.percent(index.returnPct))
                        .font(AppFont.caption(weight: .semibold))
                        .foregroundStyle(MoneyView.color(for: index.returnPct))
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func whyCard(_ week: MoneyWeek) -> some View {
        Button { showsMarket = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label { Text(verbatim: "Why it moved this week") } icon: { Image(systemName: "chart.line.uptrend.xyaxis") }
                        .font(AppFont.display(style: .subheadline, weight: .semibold))
                        .foregroundStyle(Color.hxTextPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(.hxSecondary)
                }
                MoneySplitBar(market: week.market, cashFlow: week.cashFlow)
                HStack(spacing: 14) {
                    splitLabel("Market", week.market)
                    splitLabel("Cash flow", week.cashFlow)
                }
                if !week.indexes.isEmpty { indexChips(week.indexes) }
                if let story = viewModel.market?.story, !story.isEmpty {
                    Text(verbatim: story)
                        .font(AppFont.subheadline())
                        .foregroundStyle(Color.hxTextPrimary)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hxCardSurface(.neutral)
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityHint(Text(verbatim: "Opens the market card"))
    }

    private func splitLabel(_ title: String, _ value: Double) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: title).foregroundStyle(Color.hxTextSecondary)
            Text(verbatim: MoneyFormat.compact(value, hidden: viewModel.isHidden)).foregroundStyle(MoneyView.color(for: value))
        }
        .font(AppFont.caption(weight: .medium))
        .monospacedDigit()
    }

    // MARK: Spending

    private func spendingCard(_ spending: MoneySpending, _ month: MoneySpending.Month) -> some View {
        Button { showsSpending = true } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label { Text(verbatim: MoneySpendingCopy.monthTitle(month)) } icon: { Image(systemName: "cart") }
                        .font(AppFont.display(style: .subheadline, weight: .semibold))
                        .foregroundStyle(Color.hxTextPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(.hxSecondary)
                }
                Text(verbatim: MoneyFormat.amount(month.spent, hidden: viewModel.isHidden))
                    .font(AppFont.display(style: .title2, weight: .semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                    .monospacedDigit()
                Text(verbatim: MoneySpendingCopy.usualLine(spending, hidden: viewModel.isHidden))
                    .font(AppFont.caption(weight: .medium))
                    .foregroundStyle(Color.hxTextSecondary)
                if let payday = spending.payday, let left = payday.left {
                    Text(verbatim: "Payday \(MoneyPoint.label(day: payday.next)) · \(MoneyFormat.amount(left, hidden: viewModel.isHidden)) left after \(payday.due.count == 1 ? "1 bill" : "\(payday.due.count) bills")")
                        .font(AppFont.caption(weight: .medium))
                        .foregroundStyle(Color.hxTextPrimary)
                }
                let worth = MoneySpendingCopy.worthALookCount(spending)
                if worth > 0 {
                    // A pip per item in Money's glow, six then "+N"; the count stays in the spoken label.
                    HXChip(paper: .money, symbol: "sparkle.magnifyingglass", label: "Worth a look") {
                        MoneyFixPips(filled: Array(repeating: true, count: worth), ink: HermexPaper.money.glow,
                                     limit: MoneySpendingCopy.worthALookPipLimit, size: 7)
                            .padding(.leading, 2)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: MoneySpendingCopy.worthALookLabel(worth)))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hxCardSurface(.neutral)
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(verbatim: "Opens spending"))
    }

    // MARK: Accounts

    private func accounts(_ snapshot: MoneySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Accounts", count: snapshot.accounts.count)
            VStack(spacing: 0) {
                ForEach(Array(snapshot.accounts.enumerated()), id: \.element.id) { offset, account in
                    if offset > 0 { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                    accountRow(account, staleDays: snapshot.staleEntry(for: account)?.ageDays)
                }
            }
            .hxCard()
        }
    }

    private func accountRow(_ account: MoneyAccount, staleDays: Double?) -> some View {
        let color = MoneyView.color(for: account.change1w, neutralAtZero: true)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: account.name)
                    .font(AppFont.subheadline(weight: .medium))
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                HStack(spacing: 4) {
                    if let staleDays {
                        Circle().fill(Color.hxWarning).frame(width: 6, height: 6).accessibilityHidden(true)
                        Text(verbatim: MoneyFormat.lastSynced(ageDays: staleDays))
                    } else {
                        Text(verbatim: account.subtitle)
                    }
                }
                .font(AppFont.caption())
                .foregroundStyle(Color.hxTextSecondary)
                .lineLimit(staleDays == nil ? 1 : 2)
            }
            Spacer(minLength: 4)
            // At accessibility sizes the name needs the sparkline's room.
            if !dynamicTypeSize.isAccessibilitySize { MoneySparkline(values: account.spark, color: color) }
            VStack(alignment: .trailing, spacing: 3) {
                Text(verbatim: MoneyFormat.balance(account, hidden: viewModel.isHidden))
                    .font(AppFont.subheadline())
                    .foregroundStyle(Color.hxTextPrimary)
                Text(verbatim: MoneyFormat.weekChange(account, hidden: viewModel.isHidden))
                    .font(AppFont.caption(weight: .semibold))
                    .foregroundStyle(color)
                    .accessibilityLabel(Text(verbatim: MoneyFormat.weekChangeLabel(account, hidden: viewModel.isHidden)))
            }
            .monospacedDigit()
            .frame(minWidth: 84, alignment: .trailing)
        }
        .padding(.horizontal, HXSpace.cardInset)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    // MARK: Helpers

    /// Gain or loss, from the sign: the semantic success and danger colors.
    static func color(for value: Double, neutralAtZero: Bool = false) -> Color {
        if neutralAtZero && value == 0 { return Color.hxTextSecondary }
        return value >= 0 ? Color.hxSuccess : Color.hxDanger
    }

    /// "4:31 PM" today, "Oct 11, 4:31 PM" before.
    static func relativeTime(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}

extension View {
    /// Hides Money's amounts the moment the app stops being active (the app switcher, Control
    /// Center, locking), from whichever Money screen is on top.
    func hidesMoneyOnResign(_ viewModel: MoneyViewModel) -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            viewModel.hide()
        }
    }
}

/// Market and cash flow side by side, each sized by its magnitude in its sign's color.
struct MoneySplitBar: View {
    let market: Double
    let cashFlow: Double

    var body: some View {
        GeometryReader { proxy in
            let total = abs(market) + abs(cashFlow)
            let marketWidth = total == 0 ? proxy.size.width / 2 : proxy.size.width * abs(market) / total
            HStack(spacing: 2) {
                Capsule().fill(MoneyView.color(for: market)).frame(width: max(marketWidth - 1, 2))
                Capsule().fill(MoneyView.color(for: cashFlow).opacity(0.55))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Net worth, the range's change and the trust warning. It reads the scrubbed day, so a drag on
/// the chart redraws this and the chart, never the rest of Money.
private struct MoneyHeadline: View {
    let viewModel: MoneyViewModel

    var body: some View {
        let change = viewModel.change
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "Net worth")
                .font(AppFont.caption(weight: .semibold))
                .foregroundStyle(HermexPaper.money.glow)
                .padding(.bottom, HXSpace.sm)
            // Not a button: a tap on the number is the first thing someone shown the phone does.
            Text(verbatim: MoneyFormat.amount(viewModel.displayedValue, hidden: viewModel.isHidden))
                .font(AppFont.display(style: .largeTitle, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.hxTextPrimary)
                .contentTransition(.numericText())
                .accessibilityLabel(Text(verbatim: viewModel.isHidden ? "Net worth, amount hidden" : "Net worth, \(MoneyFormat.amount(viewModel.displayedValue, hidden: false))"))
            HStack(spacing: 6) {
                Text(verbatim: "\(MoneyFormat.signed(change.amount, hidden: viewModel.isHidden)) (\(MoneyFormat.percent(change.percent)))")
                    .foregroundStyle(MoneyView.color(for: change.amount))
                    .monospacedDigit()
                Text(verbatim: scrubLabel)
                    .foregroundStyle(.hxSecondary)
            }
            .font(AppFont.subheadline(weight: .medium))
            if let warning = viewModel.trustWarning {
                Label { Text(verbatim: warning) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .font(AppFont.footnote(weight: .medium))
                    .foregroundStyle(Color.hxWarning)
                    .padding(.top, 6)
            }
        }
    }

    private var scrubLabel: String {
        guard let point = viewModel.scrubbed else { return viewModel.range.label }
        let day = MoneyPoint.label(point.date, withYear: true)
        return point.e ? "\(day) · estimated" : day
    }
}

/// The range's chart in its gain or loss color; dragging scrubs the headline.
private struct MoneyScrubChart: View {
    let viewModel: MoneyViewModel

    var body: some View {
        let points = viewModel.points
        MoneyChart(points: points, scrubbed: viewModel.scrubbed,
                   color: MoneyView.color(for: MoneyChange.between(points).amount)) { viewModel.scrub(to: $0) }
    }
}
