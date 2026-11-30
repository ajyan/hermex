import SwiftUI

/// The merchants no rule placed, stepped through one at a time. Built from `spending.unplaced` as it
/// stood when the queue opened, so the reload after each pick never reshuffles it.
struct MoneyFixQueue {
    let merchants: [MoneySpending.Unplaced]
    private(set) var index = 0
    /// How many were passed over with Skip; they stay in Needs a group.
    private(set) var skipped = 0

    init(merchants: [MoneySpending.Unplaced]) {
        self.merchants = merchants
    }

    var current: MoneySpending.Unplaced? { isDone ? nil : merchants[index] }
    /// The model's suggestion for the current merchant, shown picked until he taps (a tap saves).
    var suggested: MoneyGroup? { current?.suggest }
    var isDone: Bool { index >= merchants.count }
    var left: Int { max(merchants.count - index, 0) }
    /// "3 of 9", the header's subtitle.
    var position: String { "\(min(index + 1, merchants.count)) of \(merchants.count)" }

    /// The server took the pick: on to the next merchant.
    mutating func placed() {
        guard !isDone else { return }
        index += 1
    }

    /// On to the next merchant without saving anything.
    mutating func skip() {
        guard !isDone else { return }
        index += 1
        skipped += 1
    }

    /// The end says "All placed" only when nothing was skipped.
    var endTitle: String { skipped == 0 ? "All placed" : "Done for now" }
    var endDetail: String? { skipped == 0 ? nil : "\(skipped) skipped, still in Needs a group." }

    // MARK: The row's words

    /// One pip per merchant up to ten, then the rest as "+N".
    static func pips(_ count: Int) -> (shown: Int, overflow: String?) {
        (min(count, 10), count > 10 ? "+\(count - 10)" : nil)
    }

    static func leftCaption(_ count: Int) -> String { "\(count) left" }

    static func spoken(_ count: Int) -> String {
        count == 1 ? "1 merchant needs a group" : "\(count) merchants need a group"
    }
}

extension MoneyFixModel {
    /// Places every charge from an unplaced merchant (a merchant fix), with no Undo note: the queue
    /// moves on, and Your fixes is the way back. False stays on that merchant with the error.
    func place(_ merchant: MoneySpending.Unplaced, in group: MoneyGroup) async -> Bool {
        await save(scope: .merchant, key: merchant.key, group: group, name: merchant.name, notes: false)
    }
}

/// Needs a group, at the top of "Where it went": a pip per merchant no rule placed, in Everything
/// else's gray, and how many are left. Opens the queue.
struct MoneyFixQueueRow: View {
    let count: Int
    let open: () -> Void
    /// The pip grows with the text, up to where ten still fit a phone's card.
    @ScaledMetric(relativeTo: .caption) private var pip: CGFloat = 10

    var body: some View {
        let pips = MoneyFixQueue.pips(count)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "Needs a group")
                        .font(AppFont.subheadline(weight: .medium))
                        .foregroundStyle(Color.hxTextPrimary)
                    Spacer(minLength: 8)
                    Text(verbatim: MoneyFixQueue.leftCaption(count))
                        .font(AppFont.caption())
                        .foregroundStyle(.hxSecondary)
                    Image(systemName: "chevron.right")
                        .font(AppFont.caption(weight: .semibold))
                        .foregroundStyle(.hxSecondary)
                }
                let size = min(pip, 18)
                HStack(spacing: 0) {
                    ForEach(0..<pips.shown, id: \.self) { _ in
                        DeckDot(state: "done", ink: HermexSeries.color(for: "other"), column: size + 4, size: size)
                    }
                    if let overflow = pips.overflow {
                        Text(verbatim: overflow)
                            .font(AppFont.caption())
                            .foregroundStyle(.hxSecondary)
                            .padding(.leading, 4)
                    }
                }
                .padding(.leading, -2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.chatTactile(.card))
        .hxCard()
        .accessibilityLabel(Text(verbatim: MoneyFixQueue.spoken(count)))
        .accessibilityHint(Text(verbatim: "Places them one at a time"))
    }
}

/// The Needs a group queue: one merchant a page, its bank text and charges, the groups as choices
/// (Not spending among them), and Skip. A pick saves a fix for every charge from that merchant and
/// moves on once the server answers; a failure stays on the merchant with the reason. Ends on
/// "All placed" (or "Done for now" when some were skipped).
struct MoneyFixQueueSheet: View {
    let hidden: Bool
    let model: MoneyFixModel
    /// Spending as it stood when the queue opened; the reloads behind it don't reach the pages.
    @State private var spending: MoneySpending
    @State private var queue: MoneyFixQueue
    /// The group being saved for the current merchant, shown picked until the server answers.
    @State private var picked: MoneyGroup?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The charges a page lists before "and N more".
    private static var shownCharges: Int { 3 }

    init(spending: MoneySpending, hidden: Bool, model: MoneyFixModel) {
        self.hidden = hidden
        _spending = State(initialValue: spending)
        self.model = model
        _queue = State(initialValue: MoneyFixQueue(merchants: spending.unplaced))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if let merchant = queue.current {
                        page(merchant)
                    } else {
                        end
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.hxCanvas.ignoresSafeArea())
            .hxNavigationTitle("Needs a group", subtitle: queue.isDone ? nil : queue.position)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(verbatim: "Close") }
                        .disabled(model.isWorking)
                }
            }
        }
        .interactiveDismissDisabled(model.isWorking)
        .onAppear { model.clearError() }
    }

    private func page(_ merchant: MoneySpending.Unplaced) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            header(merchant)
            if !model.unsupported {
                VStack(alignment: .leading, spacing: 8) {
                    HXSectionHeader(title: "Move to")
                    MoneyGroupPicker(groups: MoneyGroup.allCases, picked: picked ?? queue.suggested) { pick($0, for: merchant) }
                        .disabled(model.isWorking)
                    if picked == nil, let suggested = queue.suggested {
                        Text(verbatim: "Suggested: \(suggested.name)")
                            .font(AppFont.caption())
                            .foregroundStyle(.hxSecondary)
                    }
                }
            }
            if let error = model.error {
                MoneyFixErrorLine(text: error)
            }
            if model.isWorking {
                ProgressView().frame(maxWidth: .infinity, minHeight: 40)
            } else {
                Button { step { queue.skip() } } label: { Text(verbatim: "Skip") }
                    .buttonStyle(.chatDecision(.secondary))
                    .accessibilityHint(Text(verbatim: "Leaves it in Needs a group"))
            }
        }
        // Each merchant's page is new content in place.
        .id(merchant.id)
    }

    private func header(_ merchant: MoneySpending.Unplaced) -> some View {
        let charges = spending.transactions(merchant.txns)
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: merchant.name)
                    .font(AppFont.headline())
                    .foregroundStyle(Color.hxTextPrimary)
                if !merchant.description.isEmpty, merchant.description.caseInsensitiveCompare(merchant.name) != .orderedSame {
                    Text(verbatim: merchant.description)
                        .font(AppFont.caption())
                        .foregroundStyle(.hxSecondary)
                }
                Text(verbatim: merchant.count == 1 ? "1 charge" : "\(merchant.count) charges")
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
            }
            .accessibilityElement(children: .combine)
            if !charges.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(charges.prefix(Self.shownCharges)) { row in
                        MoneyTransactionRow(row: row, account: spending.account(row.account), hidden: hidden, showsDay: true)
                    }
                    if charges.count > Self.shownCharges {
                        Text(verbatim: "and \(charges.count - Self.shownCharges) more")
                            .font(AppFont.caption())
                            .foregroundStyle(.hxSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hxCard()
            }
        }
    }

    private var end: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: queue.endTitle)
                .font(AppFont.display(style: .title3, weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
            if let detail = queue.endDetail {
                Text(verbatim: detail)
                    .font(AppFont.subheadline())
                    .foregroundStyle(.hxSecondary)
            }
            Text(verbatim: "To take one back, open Your fixes at the foot of Spending.")
                .font(AppFont.subheadline())
                .foregroundStyle(.hxSecondary)
            Button { dismiss() } label: { Text(verbatim: "Done") }
                .buttonStyle(.chatDecision(.primary))
                .padding(.top, 8)
        }
        .accessibilityElement(children: .contain)
    }

    private func pick(_ group: MoneyGroup, for merchant: MoneySpending.Unplaced) {
        picked = group
        Task {
            if await model.place(merchant, in: group) {
                step { queue.placed() }
            } else {
                picked = nil
            }
        }
    }

    private func step(_ change: () -> Void) {
        withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) {
            change()
            picked = nil
        }
        model.clearError()
    }
}
