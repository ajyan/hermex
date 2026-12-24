import SwiftUI

/// The merchants no rule placed, stepped through one at a time. Built from `spending.unplaced` as it
/// stood when the queue opened, so the reload after each pick never reshuffles it.
struct MoneyFixQueue {
    let merchants: [MoneySpending.Unplaced]
    private(set) var index = 0
    /// The group each merchant went to on this visit, by key: a page stepped back to shows it picked.
    private(set) var placements: [String: MoneyGroup] = [:]

    init(merchants: [MoneySpending.Unplaced]) {
        self.merchants = merchants
    }

    var current: MoneySpending.Unplaced? { isDone ? nil : merchants[index] }
    /// The model's guess for the current merchant: a hint drawn first with a sparkle, never picked,
    /// since a tap saves a rule for every charge.
    var suggested: MoneyGroup? { current?.suggest }
    /// The group the current merchant was placed in on this visit, the only group drawn picked.
    var placement: MoneyGroup? { current.flatMap { placements[$0.key] } }
    var isDone: Bool { index >= merchants.count }
    var canGoBack: Bool { index > 0 }
    var left: Int { max(merchants.count - index, 0) }
    /// "3 of 9", the header's subtitle.
    var position: String { "\(min(index + 1, merchants.count)) of \(merchants.count)" }
    /// Passed over without a group; they stay in Needs a group.
    var skipped: Int { merchants.prefix(index).filter { placements[$0.key] == nil }.count }

    /// Whether this visit placed the merchant, so its Undo note belongs to the queue.
    func contains(_ key: String) -> Bool { placements[key] != nil }

    /// The server took the pick: on to the next merchant.
    mutating func placed(_ group: MoneyGroup) {
        guard let current else { return }
        placements[current.key] = group
        index += 1
    }

    /// On to the next merchant without saving anything.
    mutating func skip() {
        guard !isDone else { return }
        index += 1
    }

    /// Back to the merchant before, without saving anything.
    mutating func back() {
        guard canGoBack else { return }
        index -= 1
    }

    /// Undo took the merchant's fix back: it is unplaced again, and the queue returns to it.
    mutating func undone(_ key: String) {
        guard let at = merchants.firstIndex(where: { $0.key == key }) else { return }
        placements[key] = nil
        index = at
    }

    /// The end says "All placed" only when nothing was skipped.
    var endTitle: String { skipped == 0 ? "All placed" : "Done for now" }
    var endDetail: String? {
        if skipped > 0 { return "\(skipped) skipped, still in Needs a group." }
        switch placements.count {
        case 0: return nil
        case 1: return "1 merchant placed. Its new charges follow."
        case let placed: return "\(placed) merchants placed. Their new charges follow."
        }
    }

    /// The end's pips: one per merchant, the placed ones first and filled, the skipped hollow.
    var endPips: [Bool] {
        Array(repeating: true, count: placements.count) + Array(repeating: false, count: skipped)
    }

    /// What VoiceOver hears for the end's pips.
    var endSpoken: String {
        skipped == 0 ? "\(placements.count) placed" : "\(placements.count) placed, \(skipped) skipped"
    }

    // MARK: The row's words

    /// One pip per merchant up to `limit` (ten), then the rest as "+N".
    static func pips(_ count: Int, limit: Int = 10) -> (shown: Int, overflow: String?) {
        (min(count, limit), count > limit ? "+\(count - limit)" : nil)
    }

    static func leftCaption(_ count: Int) -> String { "\(count) left" }

    static func spoken(_ count: Int) -> String {
        count == 1 ? "1 merchant needs a group" : "\(count) merchants need a group"
    }
}

extension MoneyFixModel {
    /// Places every charge from an unplaced merchant (a merchant fix), or the one Venmo charge (a
    /// charge fix), noted "Placed Harbor & Pine in Food & drink" with Undo at the queue's foot. Picking
    /// the suggested group takes the suggested sub-group too. False stays on that entry with the error.
    func place(_ merchant: MoneySpending.Unplaced, in group: MoneyGroup, spending: MoneySpending) async -> Bool {
        let sub = merchant.suggest == group
            ? spending.subs(for: group).first { $0.key == merchant.suggestSub } : nil
        return await save(scope: merchant.scope, key: merchant.key, group: group, sub: sub, name: merchant.name,
                          noteText: "Placed \(merchant.name) in \(Self.placeName(group, sub))")
    }
}

/// Needs a group, at the top of "Where it went": a pip per merchant no rule placed, in Everything
/// else's gray, and how many are left. Opens the queue. It sits on the caller's card, over Your fixes.
struct MoneyFixQueueRow: View {
    let count: Int
    let open: () -> Void

    var body: some View {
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
                MoneyFixPips(filled: Array(repeating: true, count: count))
            }
            .padding(.horizontal, HXSpace.cardInset)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityLabel(Text(verbatim: MoneyFixQueue.spoken(count)))
        .accessibilityHint(Text(verbatim: "Places them one at a time"))
    }
}

/// A pip per merchant in Everything else's gray, ten then "+N": filled for one waiting (the Needs a
/// group row) or placed (the queue's end), a hollow ring for one skipped. With `ink`, the pips and
/// the "+N" wear that color instead, six then "+N" on Money's card (`worthALookPips`).
struct MoneyFixPips: View {
    let filled: [Bool]
    var ink: Color?
    var limit = 10
    /// The pip grows with the text, up to where ten still fit a phone's card.
    @ScaledMetric private var pip: CGFloat

    init(filled: [Bool], ink: Color? = nil, limit: Int = 10, size: CGFloat = 10) {
        self.filled = filled
        self.ink = ink
        self.limit = limit
        _pip = ScaledMetric(wrappedValue: size, relativeTo: .caption)
    }

    var body: some View {
        let pips = MoneyFixQueue.pips(filled.count, limit: limit)
        let size = min(pip, 18)
        HStack(spacing: 0) {
            ForEach(0..<pips.shown, id: \.self) { index in
                DeckDot(state: filled[index] ? "done" : "missed", ink: ink ?? HermexSeries.color(for: "other"),
                        column: size + 4, size: size)
            }
            if let overflow = pips.overflow {
                Text(verbatim: overflow)
                    .font(AppFont.caption())
                    .foregroundStyle(ink.map { AnyShapeStyle($0) } ?? AnyShapeStyle(HXSecondaryStyle()))
                    .padding(.leading, 4)
            }
        }
        .padding(.leading, -2)
    }
}

/// The Needs a group queue: one merchant a page, its bank text and charges, the groups as choices
/// (Not spending among them, the suggestion first as a hint), and Back and Skip in the thumb zone. A
/// pick saves a fix for every charge from that merchant and moves on once the server answers, with
/// "Placed … · Undo" at the foot until the next pick or close; a failure stays on the merchant with
/// the reason. Ends on "All placed" (or "Done for now" when some were skipped), with Your fixes.
struct MoneyFixQueueSheet: View {
    let hidden: Bool
    let model: MoneyFixModel
    /// Closes the queue onto Your fixes (Spending pushes it once the sheet is down).
    let openFixes: () -> Void
    /// Spending as it stood when the queue opened; the reloads behind it don't reach the pages.
    @State private var spending: MoneySpending
    @State private var queue: MoneyFixQueue
    /// The group being saved for the current merchant, shown picked until the server answers.
    @State private var picked: MoneyGroup?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The charges a page lists before "and N more".
    private static var shownCharges: Int { 3 }

    /// `queue` starts one already under way (review renders).
    init(spending: MoneySpending, hidden: Bool, model: MoneyFixModel, queue: MoneyFixQueue? = nil,
         openFixes: @escaping () -> Void) {
        self.hidden = hidden
        _spending = State(initialValue: spending)
        self.model = model
        self.openFixes = openFixes
        _queue = State(initialValue: queue ?? MoneyFixQueue(merchants: spending.unplaced))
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
            .safeAreaInset(edge: .bottom) { foot }
            .hxNavigationTitle("Needs a group", subtitle: queue.isDone ? nil : queue.position)
            .toolbar {
                // The end has one exit, Done at its foot.
                if !queue.isDone {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Text(verbatim: "Close") }
                            .disabled(model.isWorking)
                    }
                }
            }
        }
        .interactiveDismissDisabled(model.isWorking)
        .onAppear { model.clearError() }
        // The Undo note lasts until the next pick or close; it never follows him back to Spending.
        .onDisappear { if queueNote != nil { model.dismissNote() } }
    }

    /// The last placement's note, when this visit made it.
    private var queueNote: MoneyFixModel.Note? {
        guard let note = model.note, note.scope != .payback, queue.contains(note.key) else { return nil }
        return note
    }

    private func page(_ merchant: MoneySpending.Unplaced) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.xl) {
            header(merchant)
            if !model.unsupported {
                VStack(alignment: .leading, spacing: 8) {
                    HXSectionHeader(title: "Move to")
                    if let suggested = queue.suggested {
                        let sub = spending.subName(group: suggested.rawValue, sub: merchant.suggestSub)
                        Label { Text(verbatim: "Suggested: " + [suggested.name, sub].compactMap { $0 }.joined(separator: " · ")) }
                            icon: { Image(systemName: "sparkles") }
                            .font(AppFont.caption())
                            .foregroundStyle(.hxSecondary)
                            // The chip's value already says it.
                            .accessibilityHidden(true)
                    }
                    MoneyGroupPicker(groups: MoneyGroup.allCases, picked: picked ?? queue.placement,
                                     suggested: queue.suggested) { pick($0, for: merchant) }
                        .disabled(model.isWorking)
                }
            }
            if let error = model.error {
                MoneyFixErrorLine(text: error)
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
                Text(verbatim: merchant.scope == .charge
                     ? "Venmo doesn't say what this paid for. It moves on its own."
                     : merchant.count == 1 ? "1 charge" : "\(merchant.count) charges")
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
            }
            .accessibilityElement(children: .combine)
            if !charges.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(charges.prefix(Self.shownCharges)) { row in
                        MoneyTransactionRow(row: row, account: spending.account(row.account), hidden: hidden, showsDay: true,
                                            showsGroup: false)
                    }
                    if charges.count > Self.shownCharges {
                        Text(verbatim: "and \(charges.count - Self.shownCharges) more")
                            .font(AppFont.caption())
                            .foregroundStyle(.hxSecondary)
                            .padding(.horizontal, HXSpace.cardInset)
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
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: queue.endTitle)
                .font(AppFont.display(style: .title3, weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
            if !queue.endPips.isEmpty {
                MoneyFixPips(filled: queue.endPips)
                    .padding(.top, 4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: queue.endSpoken))
            }
            if let detail = queue.endDetail {
                Text(verbatim: detail)
                    .font(AppFont.subheadline())
                    .foregroundStyle(.hxSecondary)
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: The foot

    /// Pinned in the thumb zone: the last placement's Undo note, then Back and Skip on a page, or
    /// Your fixes and Done at the end.
    private var foot: some View {
        VStack(spacing: 8) {
            if let note = queueNote {
                MoneyFixNote(note: note, model: model) { key in step { queue.undone(key) } }
                    .transition(.opacity)
            }
            if queue.isDone {
                endButtons
            } else if model.isWorking {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
            } else {
                pageButtons
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Color.hxCanvas)
        .animation(HXMotion.panel(reduceMotion: reduceMotion), value: queueNote?.key)
    }

    private var pageButtons: some View {
        HStack(spacing: 8) {
            if queue.canGoBack {
                Button { step { queue.back() } } label: { Text(verbatim: "Back").footTarget() }
                    .buttonStyle(.hxSecondary)
                    .accessibilityHint(Text(verbatim: "Returns to the merchant before, without saving"))
            }
            Button { step { queue.skip() } } label: { Text(verbatim: "Skip").footTarget() }
                .buttonStyle(.hxSecondary)
                .accessibilityHint(Text(verbatim: "Leaves it in Needs a group"))
        }
    }

    private var endButtons: some View {
        VStack(spacing: 8) {
            if !queue.placements.isEmpty || !(spending.fixes ?? []).isEmpty {
                Button {
                    openFixes()
                    dismiss()
                } label: { Text(verbatim: "See your fixes").footTarget() }
                    .buttonStyle(.hxSecondary)
                    .accessibilityHint(Text(verbatim: "Lists the groups you changed, to take one back"))
            }
            Button { dismiss() } label: { Text(verbatim: "Done").footTarget() }
                .buttonStyle(.hxPrimary)
        }
        .disabled(model.isWorking)
    }

    private func pick(_ group: MoneyGroup, for merchant: MoneySpending.Unplaced) {
        picked = group
        Task {
            if await model.place(merchant, in: group, spending: spending) {
                step { queue.placed(group) }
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

private extension View {
    /// A foot button's label: with `.chatDecision`'s 9 pt padding above and below, a 44 pt target.
    func footTarget() -> some View { frame(maxWidth: .infinity, minHeight: 26) }
}
