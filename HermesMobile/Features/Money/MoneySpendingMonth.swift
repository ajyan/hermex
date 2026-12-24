import SwiftUI

/// One month of Spending, stepped through with the arrows, in `MoneySpendingView.monthSections`
/// order: the total against the usual and its running pace, Worth a look (what stood out and, this
/// month, what looks off; a row opens the charges behind it), where it went (the share ring over the groups; a row picks its slice and
/// opens its transactions) and every transaction by day. `rest` draws the sections the screen owns,
/// such as Before payday, in their place.
struct MoneySpendingMonthSections<Rest: View>: View {
    let spending: MoneySpending
    let detail: MoneySpending.MonthDetail
    let hidden: Bool
    let older: (() -> Void)?
    let newer: (() -> Void)?
    @Binding var picked: String?
    @Binding var showsAllWorth: Bool
    /// The Worth a look row open on its charges.
    @Binding var openWorth: String?
    @Binding var showsAllLog: Bool
    let ask: (String) -> Void
    /// Opens Fix group for a charge; nil when this server or file can't take fixes.
    var fix: ((MoneySpending.Transaction) -> Void)?
    /// Opens the Needs a group queue; nil when nothing is unplaced or fixes can't be saved.
    var placeUnplaced: (() -> Void)?
    /// Opens Your fixes; nil when none are saved or fixes can't be changed.
    var openFixes: (() -> Void)?
    /// Opens Guessed by Atlas; nil when nothing was guessed or fixes can't be saved.
    var openGuessed: (() -> Void)?
    /// Opens Paid back?; nil when every payment in is matched or fixes can't be saved.
    var openPaybacks: (() -> Void)?
    @ViewBuilder let rest: (MoneySpendingSection) -> Rest
    /// The sub-group picked under the open group ("food|coffee", "food|" for its Other).
    @State private var pickedSub: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var logPreview: Int { 12 }

    var body: some View {
        let worth = MoneySpendingCopy.worthALook(spending, detail)
        VStack(alignment: .leading, spacing: HXSpace.xl) {
            ForEach(MoneySpendingView.monthSections) { section in
                switch section {
                case .headline:
                    switcher
                    headline
                    if let pace = detail.pace, !pace.actual.isEmpty { paceCard(pace) }
                case .worth:
                    if !worth.isEmpty { worthALook(worth) }
                case .whereItWent:
                    // A month with nothing spent still keeps the way to the queue and Your fixes.
                    if !detail.summary.categories.isEmpty { categories } else { fixing }
                case .log:
                    if !detail.txns.isEmpty { log }
                default:
                    rest(section)
                }
            }
        }
    }

    // MARK: The month

    private var switcher: some View {
        HStack {
            arrow("chevron.left", label: "Previous Month", action: older)
            Spacer()
            VStack(spacing: 1) {
                Text(verbatim: MoneySpendingCopy.monthLabel(detail.month))
                    .font(AppFont.display(style: .title3, weight: .semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                Text(verbatim: MoneySpendingCopy.monthNote(detail, historyStart: spending.historyStart))
                    .font(AppFont.caption())
                    .foregroundStyle(Color.hxTextSecondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            arrow("chevron.right", label: "Next Month", action: newer)
        }
    }

    private func arrow(_ symbol: String, label: String, action: (() -> Void)?) -> some View {
        Button { action?() } label: {
            Image(systemName: symbol)
                .font(AppFont.body(weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.row))
        .foregroundStyle(action == nil ? Color.hxTextSecondary.opacity(0.4) : Color.accentColor)
        .disabled(action == nil)
        .accessibilityLabel(Text(verbatim: label))
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: MoneySpendingCopy.monthTitle(detail.summary))
                .font(AppFont.footnote())
                .foregroundStyle(Color.hxTextSecondary)
            Text(verbatim: MoneyFormat.cents(detail.summary.spent, hidden: hidden))
                .font(AppFont.display(style: .largeTitle, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.hxTextPrimary)
                .contentTransition(.numericText())
            Text(verbatim: MoneySpendingCopy.usualLine(detail, historyStart: spending.historyStart, hidden: hidden))
                .font(AppFont.subheadline(weight: .medium))
                .foregroundStyle(Color.hxTextSecondary)
            if detail.summary.paidBack >= 0.5 {
                Text(verbatim: "After \(MoneyFormat.cents(detail.summary.paidBack, hidden: hidden)) paid back")
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
            }
            if let kept = MoneySpendingCopy.keptLine(detail, hidden: hidden) {
                Text(verbatim: kept)
                    .font(AppFont.subheadline(weight: .medium))
                    .foregroundStyle(Color.hxTextPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func paceCard(_ pace: MoneySpending.Pace) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MoneyPaceChart(detail: detail, pace: pace, hidden: hidden)
            Text(verbatim: MoneySpendingCopy.paceCaption(detail))
                .font(AppFont.caption())
                .foregroundStyle(Color.hxTextSecondary)
        }
        .padding(HXSpace.cardInset)
        .hxCard()
    }

    // MARK: Worth a look

    /// What stood out, then what looks off: three rows (the biggest flag among them), then Show all.
    /// A row's body opens the charges behind it, like a group under Where it went; its bubble asks Atlas.
    private func worthALook(_ items: [MoneySpendingCopy.WorthALookItem]) -> some View {
        let preview = MoneySpendingCopy.worthVisible(items, showsAll: showsAllWorth)
        return VStack(alignment: .leading, spacing: 8) {
            // Show all names the count, so the header doesn't repeat it.
            HXSectionHeader(title: "Worth a look", trailing: preview.toggle == nil ? "\(items.count)" : nil)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(preview.shown.enumerated()), id: \.element.id) { offset, item in
                    if offset > 0 { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                    worthRow(item)
                }
                if let toggle = preview.toggle {
                    HXRowDivider().padding(.leading, HXSpace.cardInset)
                    MoneyShowAllButton(title: toggle, showsAll: $showsAllWorth)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The open row's band runs edge to edge; the card's corners trim it.
            .clipShape(RoundedRectangle(cornerRadius: HXRadius.lg, style: .continuous))
            .hxCard()
        }
    }

    private func worthRow(_ item: MoneySpendingCopy.WorthALookItem) -> some View {
        let charges = MoneySpendingCopy.worthCharges(item, in: spending)
        let isOpen = openWorth == item.id && !charges.isEmpty
        let tap: MoneyAskRow.Tap = charges.isEmpty ? .still : .opens(isOpen: isOpen) {
            withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) {
                openWorth = MoneySpendingCopy.worthOpen(tapping: item.id, open: openWorth)
            }
        }
        return VStack(spacing: 0) {
            MoneyAskRow(title: item.title, detail: item.detail, group: item.group, symbol: item.symbol, hidden: hidden, tap: tap) {
                ask(item.question)
            }
            if isOpen {
                VStack(spacing: 0) {
                    // A group's stand-out ("Subscriptions up $189") already names the group; a flag doesn't.
                    ForEach(charges) { row in
                        MoneyTransactionRow(row: row, account: spending.account(row.account), hidden: hidden, showsDay: true,
                                            showsGroup: item.group == nil, fix: fix.map { fix in { fix(row) } })
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: Where it went

    /// The share ring heads the groups' card without a legend: each row below carries its name and share.
    private var categories: some View {
        let slices = MoneySpendingCopy.slices(detail.summary.categories)
        return VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Where it went", trailing: MoneySpendingCopy.against(detail))
            fixing
            VStack(spacing: 0) {
                if !slices.isEmpty {
                    MoneyShareRing(slices: slices, picked: picked.map { HermexSeries.key(for: $0) })
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    HXRowDivider()
                }
                ForEach(Array(detail.summary.categories.enumerated()), id: \.element.id) { offset, category in
                    if offset > 0 { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                    categoryRow(category)
                }
            }
            .hxCard()
        }
    }

    /// One card: what's left to place (Needs a group), payments in to match (Paid back?), what Atlas
    /// placed on its own (Guessed by Atlas), then what's been placed (Your fixes).
    @ViewBuilder
    private var fixing: some View {
        let unplaced = placeUnplaced.flatMap { spending.unplaced.isEmpty ? nil : $0 }
        let paybacks = openPaybacks.flatMap { spending.paybacks.isEmpty ? nil : $0 }
        let guessed = openGuessed.flatMap { spending.guessed.isEmpty ? nil : $0 }
        let fixCount = spending.fixes?.count ?? 0
        if unplaced != nil || paybacks != nil || guessed != nil || openFixes != nil {
            VStack(spacing: 0) {
                if let unplaced { MoneyFixQueueRow(count: spending.unplaced.count, open: unplaced) }
                if let paybacks {
                    if unplaced != nil { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                    MoneyFixingLinkRow(title: "Paid back?", count: spending.paybacks.count, waiting: "to match",
                                       spoken: spending.paybacks.count == 1 ? "1 payment in to match" : "\(spending.paybacks.count) payments in to match",
                                       hint: "Links Venmo and Zelle payments to the charges they pay back", open: paybacks)
                }
                if let guessed {
                    if unplaced != nil || paybacks != nil { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                    MoneyFixingLinkRow(title: "Guessed by Atlas", count: spending.guessed.count, waiting: "to look at",
                                       spoken: spending.guessed.count == 1 ? "1 merchant guessed by Atlas" : "\(spending.guessed.count) merchants guessed by Atlas",
                                       hint: "Lists what Atlas placed on its own, to keep or move", open: guessed)
                }
                if let openFixes {
                    if unplaced != nil || paybacks != nil || guessed != nil { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                    MoneyYourFixesRow(count: fixCount, open: openFixes)
                }
            }
            .hxCard()
        }
    }

    private func categoryRow(_ category: MoneySpending.Category) -> some View {
        let isOpen = picked == category.key
        return VStack(spacing: 0) {
            Button {
                withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { picked = isOpen ? nil : category.key }
            } label: {
                HStack(spacing: 10) {
                    MoneySeriesDot(group: category.key)
                    // The share, since the ring names only one slice at a time; the count lives in the expansion.
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: category.name)
                            .font(AppFont.subheadline(weight: .medium))
                            .foregroundStyle(Color.hxTextPrimary)
                        Text(verbatim: MoneySpendingCopy.share(category.amount, of: detail.summary.spent))
                            .font(AppFont.caption())
                            .foregroundStyle(Color.hxTextSecondary)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(verbatim: MoneyFormat.cents(category.amount, hidden: hidden))
                            .font(AppFont.subheadline())
                            .foregroundStyle(Color.hxTextPrimary)
                        if let usual = category.usual {
                            MoneyUsualMark(mark: MoneySpendingCopy.usualMark(category.amount, usual: usual, hidden: hidden))
                        }
                    }
                    .monospacedDigit()
                }
                .padding(.horizontal, HXSpace.cardInset)
                .padding(.vertical, 10)
                .background(isOpen ? Color(uiColor: .tertiarySystemFill) : .clear, in: Rectangle())
                .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.card))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .accessibilityHint(Text(verbatim: isOpen ? "Hides the transactions" : "Shows its slice and the transactions behind it"))
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    if category.subs.count > 1 || category.subs.first?.key != nil {
                        subChips(category)
                    }
                    ForEach(subRows(category)) { row in
                        MoneyTransactionRow(row: row, account: spending.account(row.account), hidden: hidden, showsDay: true,
                                            showsGroup: false, fix: fix.map { fix in { fix(row) } })
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    /// The open group's sub-groups as chips, each with its amount; a tap shows only its charges.
    private func subChips(_ category: MoneySpending.Category) -> some View {
        FlowRow(spacing: 8) {
            ForEach(category.subs) { sub in
                let id = "\(category.key)|\(sub.id)"
                ChoiceButton(title: "\(sub.name) \(MoneyFormat.cents(sub.amount, hidden: hidden))", isSelected: pickedSub == id) {
                    withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { pickedSub = pickedSub == id ? nil : id }
                }
                .accessibilityHint(Text(verbatim: pickedSub == id ? "Shows every charge in the group" : "Shows only these charges"))
            }
        }
        .padding(.horizontal, HXSpace.cardInset)
        .padding(.vertical, 6)
    }

    /// The open group's charges, or only the picked sub-group's.
    private func subRows(_ category: MoneySpending.Category) -> [MoneySpending.Transaction] {
        let rows = spending.transactions(category.txns)
        guard let pickedSub, pickedSub.hasPrefix(category.key + "|") else { return rows }
        let sub = String(pickedSub.dropFirst(category.key.count + 1))
        return rows.filter { ($0.sub ?? "") == sub }
    }

    // MARK: Every transaction

    private var log: some View {
        let rows = spending.transactions(detail.txns)
        let preview = MoneySpendingCopy.preview(rows, limit: Self.logPreview, showsAll: showsAllLog)
        return VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Every transaction", trailing: MoneySpendingCopy.logCount(detail, count: rows.count))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(MoneySpendingCopy.byDay(preview.shown)) { group in
                    Text(verbatim: MoneySpendingCopy.weekdayLabel(group.day))
                        .font(AppFont.caption(weight: .medium))
                        .foregroundStyle(Color.hxTextSecondary)
                        .padding(.horizontal, HXSpace.cardInset)
                        .padding(.top, 8)
                        .padding(.bottom, 2)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.rows) { row in
                        MoneyTransactionRow(row: row, account: spending.account(row.account), hidden: hidden, showsDay: false,
                                            fix: fix.map { fix in { fix(row) } })
                    }
                }
                if let toggle = preview.toggle {
                    MoneyShowAllButton(title: toggle, showsAll: $showsAllLog)
                }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hxCard()
        }
    }
}

// MARK: - Shared rows

/// Show all N / Show fewer at the foot of a card that holds back some of its rows.
struct MoneyShowAllButton: View {
    let title: String
    @Binding var showsAll: Bool
    /// The words' side inset: a card row's 12, or none inside a card that pads its own content.
    var inset: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(title) {
            withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { showsAll.toggle() }
        }
        .font(AppFont.subheadline(weight: .medium))
        .padding(.horizontal, inset)
        .frame(minHeight: 44)
    }
}

/// A question for Atlas as a Money chip, a 44 pt target: Ask Atlas's row and the year's APR question.
struct MoneyAskChip: View {
    let question: String
    var symbol = "bubble.left"
    let ask: () -> Void

    var body: some View {
        Button(action: ask) {
            // Two lines, so a long question wraps at large text instead of losing its middle.
            HXChip(paper: .money, symbol: symbol, label: question, lines: 2)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.capsule))
        .accessibilityHint(Text(verbatim: "Starts a chat with Atlas"))
    }
}

/// A category's fixed color as a 10 pt dot.
struct MoneySeriesDot: View {
    let group: String?

    var body: some View {
        Circle()
            .fill(HermexSeries.color(for: group))
            .frame(width: 10, height: 10)
            .accessibilityHidden(true)
    }
}

/// Rows in one card, with hairlines between them.
struct MoneyRowsCard<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.row = row
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                if offset > 0 { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                row(item)
            }
        }
        .hxCard()
    }
}

/// Something worth asking about: a dot or symbol, a title and a one-line why, and the bubble that
/// starts a chat with Atlas. With `tap` other than `.ask` the bubble is its own button and the body
/// opens what's behind the row (Spending's Worth a look) or stays still.
struct MoneyAskRow: View {
    /// What a tap on the row's body does.
    enum Tap {
        /// Asks Atlas, like the bubble: the whole row is one button.
        case ask
        /// Nothing; only the bubble asks.
        case still
        /// Opens or closes what's behind the row; only the bubble asks.
        case opens(isOpen: Bool, toggle: () -> Void)
    }

    let title: String
    let detail: String
    var group: String?
    var symbol: String?
    let hidden: Bool
    /// The row's side padding: a card's inset, or none on a deck card that already has its margins.
    var inset: CGFloat = 12
    /// The why's color: `hxTextSecondary` on Money's neutral cards, the paper's `secondaryInk` on a glow card.
    var secondary: Color = .hxTextSecondary
    /// The bubble's color: Nous blue on Money's screens, the card's ink on a Daily Brief card.
    var control: Color = .accentColor
    var tap: Tap = .ask
    let ask: () -> Void

    var body: some View {
        switch tap {
        case .ask:
            Button(action: ask) {
                content(bubbleShown: true, isOpen: false).contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.card))
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text(verbatim: "Asks Atlas about it"))
        case .still:
            content(bubbleShown: false, isOpen: false)
                .accessibilityElement(children: .combine)
                .overlay(alignment: .topTrailing) { bubbleButton }
        case let .opens(isOpen, toggle):
            Button(action: toggle) {
                content(bubbleShown: false, isOpen: isOpen).contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.card))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .accessibilityHint(Text(verbatim: isOpen ? "Hides the charges" : "Shows the charges behind it"))
            .overlay(alignment: .topTrailing) { bubbleButton }
        }
    }

    /// The row's face. Without its own bubble it keeps the bubble's room, so the bubble button laid
    /// over it lands where the glyph sits on a whole-row ask.
    private func content(bubbleShown: Bool, isOpen: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let symbol {
                Image(systemName: symbol)
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(HermexPaper.money.glow)
                    .frame(width: 20)
                    .accessibilityHidden(true)
            } else {
                MoneySeriesDot(group: group).padding(.top, 5)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: hidden ? MoneySpendingCopy.masked(title) : title)
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                Text(verbatim: hidden ? MoneySpendingCopy.masked(detail) : detail)
                    .font(AppFont.caption())
                    .foregroundStyle(secondary)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 6)
            bubble.opacity(bubbleShown ? 1 : 0)
        }
        .padding(.horizontal, inset)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isOpen ? Color(uiColor: .tertiarySystemFill) : .clear, in: Rectangle())
    }

    private var bubble: some View {
        Image(systemName: "bubble.left")
            .font(AppFont.caption(weight: .semibold))
            .foregroundStyle(control)
            .accessibilityHidden(true)
    }

    /// The bubble on its own: a 44 pt target from the row's top trailing corner.
    private var bubbleButton: some View {
        Button(action: ask) {
            bubble
                .padding(.top, 10)
                .padding(.trailing, inset)
                .frame(minWidth: 44, minHeight: 44, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.row))
        .accessibilityLabel(Text(verbatim: "Ask Atlas about " + (hidden ? MoneySpendingCopy.masked(title) : title)))
        .accessibilityHint(Text(verbatim: "Asks Atlas about it"))
    }
}

/// One transaction: its category dot, name, account and group, and the amount (money in as "+$…",
/// in semibold primary text). With `fix`, a tap or the context menu's Change group… opens Fix group, except on
/// income, which is never fixed.
struct MoneyTransactionRow: View {
    let row: MoneySpending.Transaction
    let account: MoneySpending.Account?
    let hidden: Bool
    let showsDay: Bool
    /// The group in the caption; off under a group's own row, where it repeats the header.
    var showsGroup = true
    var fix: (() -> Void)?
    /// The day's column, wide enough for "Oct 14" at every text size so the dots line up.
    @ScaledMetric(relativeTo: .caption) var dayWidth: CGFloat = 44

    /// What the row's tap and Change group… do: `fix`, unless the charge is income.
    static func fixAction(_ fix: (() -> Void)?, for row: MoneySpending.Transaction) -> (() -> Void)? {
        guard let fix, MoneyFixModel.isFixable(row) else { return nil }
        return fix
    }

    var body: some View {
        if let fix = Self.fixAction(fix, for: row) {
            Button(action: fix) {
                content.contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.card))
            .accessibilityHint(Text(verbatim: "Changes its group"))
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
            .contextMenu {
                Button(action: fix) {
                    Label { Text(verbatim: "Change group…") } icon: { Image(systemName: "tag") }
                }
            }
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 10) {
            if showsDay {
                Text(verbatim: MoneyPoint.label(day: row.day))
                    .font(AppFont.caption())
                    .foregroundStyle(Color.hxTextSecondary)
                    .frame(minWidth: dayWidth, alignment: .leading)
            }
            MoneySeriesDot(group: row.group)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: row.name).font(AppFont.footnote()).foregroundStyle(Color.hxTextPrimary).lineLimit(1)
                if let caption = MoneySpendingCopy.chargeCaption(row, account: account, showsGroup: showsGroup, hidden: hidden) {
                    // Two lines at large text, so the group isn't the part cut off.
                    Text(verbatim: caption).font(AppFont.caption2()).foregroundStyle(.hxSecondary).lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            // Money in reads by its "+", in primary text: `hxSuccess` sat too close to Food & drink's dot.
            Text(verbatim: MoneySpendingCopy.signedCents(row.amount, hidden: hidden))
                .font(AppFont.footnote(weight: row.amount > 0 ? .semibold : .regular))
                .foregroundStyle(Color.hxTextPrimary)
                .monospacedDigit()
        }
        .padding(.horizontal, HXSpace.cardInset)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
