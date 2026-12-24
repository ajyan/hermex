import SwiftUI

/// Money in by Venmo or Zelle and the charges it might pay back, best match first, then "Not a
/// payback". A pick links it on the server, reloads Spending, and runs `done`; nothing on screen
/// changes before the server answers.
struct MoneyPaybackChoices: View {
    let payback: MoneySpending.Payback
    let spending: MoneySpending
    let hidden: Bool
    let model: MoneyFixModel
    var done: () -> Void = {}

    var body: some View {
        let charges = spending.transactions(payback.candidates)
        VStack(alignment: .leading, spacing: 8) {
            if charges.isEmpty {
                Text(verbatim: "No charge in the 60 days before it is big enough.")
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(charges.enumerated()), id: \.element.id) { offset, charge in
                        if offset > 0 { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                        MoneyPaybackChargeRow(row: charge, hidden: hidden) { link(to: charge) }
                    }
                }
                .padding(.vertical, 4)
                .hxCard()
            }
            if model.isWorking {
                ProgressView().frame(maxWidth: .infinity, minHeight: 40)
            } else {
                Button { link(to: nil) } label: { Text(verbatim: "Not a payback") }
                    .buttonStyle(.hxSecondary)
                    .accessibilityHint(Text(verbatim: "Keeps it out of spending and off this list"))
            }
        }
        .disabled(model.isWorking)
    }

    private func link(to charge: MoneySpending.Transaction?) {
        Task { if await model.link([payback.id], to: charge, name: payback.name) { done() } }
    }
}

/// A charge offered as the one a payment pays back: its day, group dot, name and amount.
struct MoneyPaybackChargeRow: View {
    let row: MoneySpending.Transaction
    let hidden: Bool
    let pick: () -> Void
    @ScaledMetric(relativeTo: .caption) private var dayWidth: CGFloat = 44

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 10) {
                Text(verbatim: MoneyPoint.label(day: row.day))
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
                    .frame(minWidth: dayWidth, alignment: .leading)
                MoneySeriesDot(group: row.group)
                Text(verbatim: row.name)
                    .font(AppFont.footnote())
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(verbatim: MoneySpendingCopy.signedCents(row.amount, hidden: hidden))
                    .font(AppFont.footnote())
                    .foregroundStyle(Color.hxTextPrimary)
                    .monospacedDigit()
            }
            .padding(.horizontal, HXSpace.cardInset)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(verbatim: "Links the payment to this charge"))
    }
}

/// Under a charge in Fix group: the payments in linked to it (each can be unlinked), and the
/// unmatched ones since that might be, to mark several at once. Hidden when there are neither.
struct MoneyPaidBackSection: View {
    let charge: MoneySpending.Transaction
    let spending: MoneySpending
    let hidden: Bool
    let model: MoneyFixModel
    var done: () -> Void = {}
    @State private var chosen: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let linked = spending.paidBack(by: charge.id)
        let open = spending.openPaybacks(for: charge)
        if !linked.isEmpty || !open.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HXSectionHeader(title: "Paid back",
                                trailing: linked.isEmpty ? nil : MoneyFormat.cents(linked.reduce(0) { $0 + $1.amount }, hidden: hidden))
                if !linked.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(linked.enumerated()), id: \.element.id) { offset, row in
                            if offset > 0 { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                            linkedRow(row)
                        }
                    }
                    .padding(.vertical, 4)
                    .hxCard()
                }
                if !open.isEmpty {
                    Text(verbatim: linked.isEmpty ? "Did any of these pay it back?" : "Any more?")
                        .font(AppFont.caption())
                        .foregroundStyle(.hxSecondary)
                    FlowRow(spacing: 8) {
                        ForEach(open) { payment in
                            ChoiceButton(title: Self.choiceTitle(payment, hidden: hidden), isSelected: chosen.contains(payment.id)) {
                                withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) {
                                    if chosen.contains(payment.id) { chosen.remove(payment.id) } else { chosen.insert(payment.id) }
                                }
                            }
                        }
                    }
                    if model.isWorking {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 40)
                    } else {
                        Button {
                            let keys = open.map(\.id).filter(chosen.contains)
                            Task { if await model.link(keys, to: charge, name: open.first?.name ?? "Payment") { done() } }
                        } label: {
                            Text(verbatim: chosen.count > 1 ? "Mark \(chosen.count) as paying it back" : "Mark as paying it back")
                        }
                        .buttonStyle(.hxSecondary)
                        .disabled(chosen.isEmpty)
                    }
                }
            }
        }
    }

    /// "Venmo Cashout +$32.00 · Oct 13".
    static func choiceTitle(_ payment: MoneySpending.Payback, hidden: Bool) -> String {
        "\(payment.name) \(MoneySpendingCopy.signedCents(payment.amount, hidden: hidden)) · \(MoneyPoint.label(day: payment.day))"
    }

    private func linkedRow(_ row: MoneySpending.Transaction) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: row.name).font(AppFont.footnote()).foregroundStyle(Color.hxTextPrimary).lineLimit(1)
                Text(verbatim: MoneyPoint.label(day: row.day)).font(AppFont.caption2()).foregroundStyle(.hxSecondary)
            }
            Spacer(minLength: 6)
            Text(verbatim: MoneySpendingCopy.signedCents(row.amount, hidden: hidden))
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
                .monospacedDigit()
            Button {
                Task { if await model.remove(scope: .payback, key: row.id) { done() } }
            } label: {
                Image(systemName: "xmark")
                    .font(AppFont.footnote(weight: .semibold))
                    .foregroundStyle(.hxSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.row))
            .disabled(model.isWorking)
            .accessibilityLabel(Text(verbatim: "Unlink \(row.name)"))
        }
        .padding(.leading, 12)
        .padding(.trailing, 2)
        .frame(minHeight: 44)
    }
}

/// A row on "Where it went"'s fixing card that opens a list (Paid back?, Guessed by Atlas): a pip
/// per thing waiting, like Needs a group above it, and what they wait for.
struct MoneyFixingLinkRow: View {
    let title: String
    let count: Int
    /// "to match", "to look at".
    let waiting: String
    let spoken: String
    let hint: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: title)
                        .font(AppFont.subheadline(weight: .medium))
                        .foregroundStyle(Color.hxTextPrimary)
                    Spacer(minLength: 8)
                    Text(verbatim: waiting)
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
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityHint(Text(verbatim: hint))
    }
}

/// Paid back?, pushed from "Where it went": each payment in by Venmo or Zelle from the last 60 days
/// not yet matched, with the charges it might pay back. A link takes it off the list and off its
/// charge's group; Your fixes holds the way back.
struct MoneyPaybacksView: View {
    let viewModel: MoneyViewModel
    let model: MoneyFixModel

    var body: some View {
        let paybacks = viewModel.spending?.paybacks ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: HXSpace.xl) {
                if let error = model.error { MoneyFixErrorLine(text: error) }
                if paybacks.isEmpty {
                    Text(verbatim: "Every payment in is matched.")
                        .font(AppFont.subheadline())
                        .foregroundStyle(.hxSecondary)
                }
                if let spending = viewModel.spending {
                    ForEach(paybacks) { payback in
                        VStack(alignment: .leading, spacing: 8) {
                            HXSectionHeader(title: "\(payback.name) · \(MoneyPoint.label(day: payback.day))",
                                            trailing: MoneySpendingCopy.signedCents(payback.amount, hidden: viewModel.isHidden))
                            MoneyPaybackChoices(payback: payback, spending: spending, hidden: viewModel.isHidden, model: model)
                        }
                    }
                }
            }
            .padding(16)
            .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
        }
        .safeAreaInset(edge: .bottom) { MoneyFixNoteInset(model: model) }
        .background(Color.hxCanvas.ignoresSafeArea())
        .hxNavigationTitle("Paid back?")
        .onAppear { model.clearError() }
    }
}

/// Guessed by Atlas, pushed from "Where it went": the merchants the local model placed on its own,
/// biggest first. "Looks right" keeps one as a fix; a tap on it opens Fix group to move it.
struct MoneyGuessedView: View {
    let viewModel: MoneyViewModel
    let model: MoneyFixModel
    @State private var fixing: MoneyFixTarget?

    var body: some View {
        let guessed = viewModel.spending?.guessed ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let error = model.error { MoneyFixErrorLine(text: error) }
                if guessed.isEmpty {
                    Text(verbatim: "Nothing guessed. Charges sit where the rules and your fixes place them.")
                        .font(AppFont.subheadline())
                        .foregroundStyle(.hxSecondary)
                } else {
                    Text(verbatim: "Atlas placed these from their names. Keep the ones that look right, or move them.")
                        .font(AppFont.caption())
                        .foregroundStyle(.hxSecondary)
                }
                if let spending = viewModel.spending, !guessed.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(guessed.enumerated()), id: \.element.id) { offset, merchant in
                            if offset > 0 { HXRowDivider().padding(.leading, HXSpace.cardInset) }
                            row(merchant, spending)
                        }
                    }
                    .hxCard()
                }
            }
            .padding(16)
            .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
        }
        .safeAreaInset(edge: .bottom) { MoneyFixNoteInset(model: model) }
        .sheet(item: $fixing) { target in
            MoneyFixSheet(target: target, hidden: viewModel.isHidden, model: model)
        }
        .background(Color.hxCanvas.ignoresSafeArea())
        .hxNavigationTitle("Guessed by Atlas")
        .onAppear { model.clearError() }
    }

    static func place(_ merchant: MoneySpending.Guessed, in spending: MoneySpending) -> String {
        [MoneyFixModel.groupName(merchant.group), spending.subName(group: merchant.group, sub: merchant.sub)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func row(_ merchant: MoneySpending.Guessed, _ spending: MoneySpending) -> some View {
        let place = Self.place(merchant, in: spending)
        let newest = spending.transactions(merchant.txns).first
        return HStack(spacing: 10) {
            Button {
                if let newest { fixing = MoneyFixTarget(row: newest, spending: spending) }
            } label: {
                HStack(spacing: 10) {
                    MoneySeriesDot(group: merchant.group == MoneyGroup.notSpending.rawValue ? "transfer" : merchant.group)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: merchant.name)
                            .font(AppFont.subheadline(weight: .medium))
                            .foregroundStyle(Color.hxTextPrimary)
                        Text(verbatim: "\(place) · \(merchant.count == 1 ? "1 charge" : "\(merchant.count) charges")")
                            .font(AppFont.caption())
                            .foregroundStyle(.hxSecondary)
                    }
                    Spacer(minLength: 6)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.row))
            .disabled(newest == nil)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text(verbatim: "Opens Fix group to move it"))
            Button {
                guard let group = MoneyGroup(rawValue: merchant.group) else { return }
                let sub = spending.subs(for: group).first { $0.key == merchant.sub }
                Task {
                    _ = await model.save(scope: .merchant, key: merchant.key, group: group, sub: sub, name: merchant.name,
                                         noteText: "Kept \(merchant.name) in \(place)")
                }
            } label: { Text(verbatim: "Looks right") }
                .buttonStyle(.hxSecondary)
                .fixedSize()
                .disabled(model.isWorking)
                .accessibilityHint(Text(verbatim: "Keeps it there as your fix"))
        }
        .padding(.horizontal, HXSpace.cardInset)
        .padding(.vertical, 8)
    }
}

/// The last save's Undo note, pinned over the foot of a pushed list.
struct MoneyFixNoteInset: View {
    let model: MoneyFixModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            if let note = model.note {
                MoneyFixNote(note: note, model: model)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .animation(HXMotion.panel(reduceMotion: reduceMotion), value: model.note?.key)
    }
}
