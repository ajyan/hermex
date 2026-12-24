import SwiftUI

/// The Sunday review's money card: the week's day-to-day spending against a usual week, where it went
/// (the Month screen's share ring and a row per group), the last eight weeks as one line, the week and
/// the month against their averages, and what was out of the ordinary; the open card's foot button opens Money. The deck names only the week; the numbers come live from
/// `spending.json`, so they never sit in the deck file. Amounts open hidden, as everywhere in Money.
struct WeekMoneyCard: View {
    let card: DeckCard
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel

    @State private var week: MoneySpending.WeekDetail?
    @State private var loaded = false
    /// Why the read failed, so a server that can't be reached never reads as a week with no spending.
    @State private var failure: String?
    @State private var revealed = false
    /// The group whose slice the ring lights up, picked by a tap on its row.
    @State private var picked: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A week already in hand (a render or preview) skips the read; `revealed` opens it with amounts shown.
    init(card: DeckCard, palette: DeckPalette, viewModel: DailyDeckViewModel,
         week: MoneySpending.WeekDetail? = nil, revealed: Bool = false) {
        self.card = card
        self.palette = palette
        self.viewModel = viewModel
        _week = State(initialValue: week)
        _loaded = State(initialValue: week != nil)
        _revealed = State(initialValue: revealed)
    }

    private var hidden: Bool { !revealed }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                DeckKindLabel(symbol: palette.symbol, text: "Money · " + (week.map(MoneyWeekCopy.range) ?? "this week"),
                              ink: palette.secondaryInk)
                Spacer(minLength: 0)
                if week != nil {
                    Button { revealed.toggle() } label: {
                        Image(systemName: revealed ? "eye" : "eye.slash")
                            .font(AppFont.body(weight: .medium))
                            .foregroundStyle(palette.ink)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.hxPress(.icon))
                    .padding(.vertical, -12)
                    .padding(.trailing, -10)
                    .accessibilityLabel(Text(verbatim: revealed ? "Hide amounts" : "Show amounts"))
                }
            }
            Text(verbatim: week?.headline ?? card.title ?? "Your week in money")
                .font(AppFont.display(style: .title2, weight: .semibold))
                .foregroundStyle(palette.headline(for: week?.headline ?? card.title ?? ""))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.md)
                .accessibilityAddTraits(.isHeader)
            if let week {
                content(week)
            } else if let failure {
                HXFailedView(title: "Couldn't load the week's money", message: failure, style: .inline) { Task { await load() } }
                    .padding(.top, HXSpace.md)
            } else if loaded {
                Text(verbatim: "This week's spending isn't in yet. It comes in with the morning money run.")
                    .font(AppFont.body())
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            DeckFootnote(card: card, palette: palette)
        }
        .task(id: card.id) {
            guard !loaded else { return }
            await load()
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { revealed = false } }
        .onDisappear { revealed = false }
    }

    private func load() async {
        do {
            week = try await viewModel.spending()?.week(starting: card.weekStart)
            (loaded, failure) = (true, nil)
        } catch {
            // Swiping past the card cancels the read; it runs again when the card is back.
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
    }

    @ViewBuilder
    private func content(_ week: MoneySpending.WeekDetail) -> some View {
        Text(verbatim: MoneyWeekCopy.lead(week, hidden: hidden))
            .font(AppFont.body())
            .foregroundStyle(Color.hxTextPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
        if let bills = MoneyWeekCopy.bills(week, hidden: hidden) {
            Text(verbatim: bills)
                .font(AppFont.footnote())
                .foregroundStyle(palette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        if let groups = week.groups, !groups.isEmpty {
            whereItWent(groups)
        }
        if week.trend.count > 1 {
            section("The last \(week.trend.count) weeks")
            MoneyWeekTrendChart(trend: week.trend, usual: week.usual, hidden: hidden, secondary: palette.secondaryInk)
                .padding(.top, 6)
            Text(verbatim: MoneyWeekCopy.trendCaption(usual: week.usual, hidden: hidden))
                .font(AppFont.caption())
                .foregroundStyle(palette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
        if let usual = week.usual {
            section("Against your averages")
            rule
            averageRow(title: week.partial ? "This week so far" : "This week",
                       meta: "A usual week runs about " + MoneyFormat.amount(usual, hidden: hidden),
                       amount: week.spent, delta: MoneyWeekCopy.delta(week.spent, usual: usual, hidden: hidden))
            if let month = week.month {
                rule
                averageRow(title: MoneySpendingCopy.monthName(month.month) + (month.days < month.length ? " so far" : ""),
                           meta: MoneyWeekCopy.monthMeta(month, hidden: hidden), amount: month.spent,
                           delta: month.usual.map { MoneyWeekCopy.delta(month.pace ?? month.spent, usual: $0, hidden: hidden) })
            }
        }
        // A file from before groups were sent: its top categories with their own lines.
        if week.groups == nil, !week.categories.isEmpty {
            section("Trends by category")
            ForEach(week.categories) { category in
                rule
                categoryRow(category, partial: week.partial)
            }
        }
        if !week.odd.isEmpty {
            section("Out of the ordinary")
            ForEach(week.odd) { odd in
                rule
                let row = MoneyWeekCopy.odd(odd)
                MoneyAskRow(title: row.title, detail: row.detail, group: odd.group, hidden: hidden, inset: 0,
                            secondary: palette.secondaryInk, control: palette.ink) {
                    viewModel.askAtlas?(odd.question)
                }
            }
        }
    }

    /// The Month screen's share ring, then a row per group; a tap on a row lights up its slice.
    @ViewBuilder
    private func whereItWent(_ groups: [MoneySpending.WeekGroup]) -> some View {
        let total = groups.map(\.spent).reduce(0, +)
        section("Where it went")
        MoneyShareRing(slices: MoneySpendingCopy.slices(groups), picked: picked.map { HermexSeries.key(for: $0) })
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        ForEach(groups) { group in
            rule
            groupRow(group, total: total)
        }
    }

    private func section(_ title: String) -> some View {
        Text(verbatim: title)
            .font(AppFont.footnote(weight: .semibold))
            .foregroundStyle(palette.secondaryInk)
            .padding(.top, 22)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private var rule: some View {
        HXRowDivider()
    }

    private func averageRow(title: String, meta: String, amount: Double, delta: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(AppFont.subheadline(weight: .medium)).foregroundStyle(Color.hxTextPrimary)
                Text(verbatim: meta).font(AppFont.caption()).foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: MoneyFormat.amount(amount, hidden: hidden))
                    .font(AppFont.subheadline()).monospacedDigit().foregroundStyle(Color.hxTextPrimary)
                if let delta {
                    Text(verbatim: delta).font(AppFont.caption(weight: .semibold)).foregroundStyle(Color.hxTextPrimary)
                }
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func groupRow(_ group: MoneySpending.WeekGroup, total: Double) -> some View {
        let isPicked = picked == group.key
        return Button {
            withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) { picked = isPicked ? nil : group.key }
        } label: {
            HStack(spacing: 10) {
                MoneySeriesDot(group: group.key)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: group.name)
                        .font(AppFont.subheadline(weight: .medium))
                        .foregroundStyle(Color.hxTextPrimary)
                    Text(verbatim: MoneySpendingCopy.share(group.spent, of: total))
                        .font(AppFont.caption())
                        .foregroundStyle(palette.secondaryInk)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: MoneyFormat.amount(group.spent, hidden: hidden))
                        .font(AppFont.subheadline())
                        .foregroundStyle(Color.hxTextPrimary)
                    if let usual = group.usual {
                        MoneyUsualMark(mark: MoneySpendingCopy.usualMark(group.spent, usual: usual, hidden: hidden))
                    }
                }
                .monospacedDigit()
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityHint(Text(verbatim: isPicked ? "Shows the biggest slice again" : "Lights up its slice in the ring"))
    }

    private func categoryRow(_ category: MoneySpending.WeekCategory, partial: Bool) -> some View {
        HStack(spacing: 10) {
            MoneySeriesDot(group: category.key)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: category.name).font(AppFont.subheadline(weight: .medium)).foregroundStyle(Color.hxTextPrimary)
                let meta = MoneyWeekCopy.categoryMeta(category, hidden: hidden)
                if !meta.isEmpty {
                    Text(verbatim: meta).font(AppFont.caption()).foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            MoneySparkline(values: category.trend, color: HermexSeries.color(for: category.key), fromZero: true, dashesLast: partial)
            Text(verbatim: MoneyFormat.amount(category.spent, hidden: hidden))
                .font(AppFont.subheadline()).monospacedDigit().foregroundStyle(Color.hxTextPrimary)
                .frame(minWidth: 52, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
