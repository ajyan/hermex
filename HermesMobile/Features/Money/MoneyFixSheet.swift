import Observation
import SwiftUI

/// Saves and takes back category fixes for one visit to Spending. Nothing on screen changes until
/// the server answers ok: a save reloads `spending.json`, then offers "Moved N charges to … · Undo".
/// A server without the route (404) sets `unsupported`, which hides the fix controls for this visit.
@MainActor
@Observable
final class MoneyFixModel {
    /// What a save did, and what Undo takes back: the fix at `key`, plus `more` of the same scope
    /// (several payments linked at once).
    struct Note {
        let text: String
        let scope: MoneyFixScope
        let key: String
        var more: [String] = []
    }

    /// Why the last save or remove failed, shown in the sheet; nil once one works.
    private(set) var error: String?
    /// What the last save moved, with the fix Undo takes back.
    private(set) var note: Note?
    /// Why the last Undo failed; the note stays so it can be tried again.
    private(set) var undoError: String?
    private(set) var unsupported = false
    /// A save, remove or undo is waiting on the server.
    private(set) var isWorking = false
    /// Counts fixes and payback links the server has taken (not removals or Undo), so Spending
    /// plays the success haptic as each one lands.
    private(set) var landedFixes = 0

    @ObservationIgnored private let client: any MoneyFixClient
    @ObservationIgnored private let reload: () async -> Void

    init(client: any MoneyFixClient, reload: @escaping () async -> Void) {
        self.client = client
        self.reload = reload
    }

    /// Saves the fix, reloads Spending, then notes what moved ("Moved N charges to …" with the
    /// server's count, or the queue's own `noteText`). False keeps the sheet open.
    func save(scope: MoneyFixScope, key: String, group: MoneyGroup, sub: MoneySpending.GroupInfo.Sub? = nil,
              name: String, noteText: String? = nil) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        error = nil
        do {
            let moved = try await client.fix(scope: scope, key: key, group: group, sub: sub?.key, name: name)
            await reload()
            undoError = nil
            note = Note(text: noteText ?? Self.movedText(moved, to: group, sub: sub), scope: scope, key: key)
            landedFixes += 1
            return true
        } catch {
            fail(error)
            return false
        }
    }

    /// Links money in to the charge it pays back (`target`), or marks it not a payback (nil), then
    /// reloads Spending and notes it with Undo. False keeps the sheet open with the reason.
    func link(_ keys: [String], to target: MoneySpending.Transaction?, name: String) async -> Bool {
        guard let first = keys.first, !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        error = nil
        do {
            _ = try await client.payback(keys: keys, target: target?.id, name: name)
            await reload()
            undoError = nil
            note = Note(text: Self.linkedText(keys.count, to: target), scope: .payback, key: first,
                        more: Array(keys.dropFirst()))
            landedFixes += 1
            return true
        } catch {
            fail(error)
            return false
        }
    }

    /// Takes a saved fix back ("Your fix" · Remove) and reloads Spending. False keeps the sheet open.
    func remove(scope: MoneyFixScope, key: String) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        error = nil
        do {
            _ = try await client.remove(scope: scope, key: key)
            await reload()
            if note?.scope == scope, note?.key == key { note = nil }
            return true
        } catch {
            fail(error)
            return false
        }
    }

    /// Takes back the fix the note names; true once the server has. A failure keeps the note, with
    /// the reason.
    @discardableResult
    func undo() async -> Bool {
        guard let note, !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        undoError = nil
        do {
            for key in [note.key] + note.more {
                _ = try await client.remove(scope: note.scope, key: key)
            }
            await reload()
            self.note = nil
            return true
        } catch {
            if Self.isNotFound(error) {
                unsupported = true
                undoError = "This server can't save fixes."
            } else {
                undoError = error.localizedDescription
            }
            return false
        }
    }

    func dismissNote() {
        note = nil
        undoError = nil
    }

    /// A sheet opens clean, without the last one's failure.
    func clearError() { error = nil }

    private func fail(_ error: Error) {
        if Self.isNotFound(error) {
            unsupported = true
            self.error = "This server can't save fixes."
        } else {
            self.error = "Couldn't save: \(error.localizedDescription)"
        }
    }

    private static func isNotFound(_ error: Error) -> Bool {
        if case APIError.http(statusCode: 404, _) = error { return true }
        return false
    }

    static func movedText(_ moved: Int, to group: MoneyGroup, sub: MoneySpending.GroupInfo.Sub? = nil) -> String {
        "Moved \(moved) \(moved == 1 ? "charge" : "charges") to \(placeName(group, sub))"
    }

    /// "Food & drink · Coffee", or the group alone.
    static func placeName(_ group: MoneyGroup, _ sub: MoneySpending.GroupInfo.Sub?) -> String {
        sub.map { "\(group.name) · \($0.name)" } ?? group.name
    }

    /// "Marked 2 payments as paying back Alamo Drafthouse", or "Marked as not a payback".
    static func linkedText(_ count: Int, to target: MoneySpending.Transaction?) -> String {
        guard let target else { return count == 1 ? "Marked as not a payback" : "Marked \(count) as not paybacks" }
        let what = count == 1 ? "1 payment" : "\(count) payments"
        return "Marked \(what) as paying back \(target.name)"
    }

    /// Fix group's merchant action says it is a rule: "Always put Corner Cafe in Food & drink"
    /// ("… here" until a group is picked).
    static func alwaysTitle(_ name: String, in group: MoneyGroup?, sub: MoneySpending.GroupInfo.Sub? = nil) -> String {
        group.map { "Always put \(name) in \(placeName($0, sub))" } ?? "Always put \(name) here"
    }

    /// Under it, how far the rule reaches: the charges in the file, and every one to come.
    static func alwaysCaption(_ count: Int) -> String {
        "\(count) \(count == 1 ? "charge" : "charges") so far, and new ones"
    }

    // MARK: What the sheet offers

    /// The fix that places this charge: its own charge fix, else its merchant's, as the server
    /// ranks them.
    static func fix(for row: MoneySpending.Transaction, in spending: MoneySpending) -> MoneySpending.Fix? {
        let fixes = spending.fixes ?? []
        if let charge = fixes.first(where: { $0.scope == MoneyFixScope.charge.rawValue && $0.key == row.id }) { return charge }
        guard let merchant = row.merchant else { return nil }
        return fixes.first { $0.scope == MoneyFixScope.merchant.rawValue && $0.key == merchant }
    }

    /// Money in that the rules call income (a paycheck) is never fixed: no row tap opens Fix group.
    static func isFixable(_ row: MoneySpending.Transaction) -> Bool {
        !(row.amount > 0 && row.group == "income")
    }

    /// A merchant fix can be too broad (one Amazon key covers gifts and household), so a charge it
    /// places can still move on its own, and its charge fix wins on the server. A charge fix is
    /// already that charge's own: only Remove.
    static func canMoveAlone(under fix: MoneySpending.Fix) -> Bool {
        fix.scope == MoneyFixScope.merchant.rawValue
    }

    /// The charges from this row's merchant in `spending.transactions`, the months the file holds,
    /// which is all the app has; the server's count after a save can be larger.
    static func merchantCount(_ row: MoneySpending.Transaction, in spending: MoneySpending) -> Int {
        guard let merchant = row.merchant else { return 0 }
        return spending.transactions.reduce(0) { $0 + ($1.merchant == merchant ? 1 : 0) }
    }

    /// A raw group key's name: "food" → "Food & drink", "transfer" → "Not spending".
    nonisolated static func groupName(_ key: String?) -> String {
        guard let key, !key.isEmpty else { return "Other" }
        if key == "transfer" { return MoneyGroup.notSpending.name }
        return MoneyGroup(rawValue: key)?.name ?? key.prefix(1).uppercased() + key.dropFirst()
    }
}

/// The charge Fix group opened for, with Spending as it stood then, so the sheet doesn't change
/// under the finger when a save reloads the screen behind it.
struct MoneyFixTarget: Identifiable {
    let row: MoneySpending.Transaction
    let spending: MoneySpending
    var id: String { row.id }
}

/// Fix group, opened from a charge on Spending: the merchant and its bank text, the groups as
/// choices (the one it's in left out) and, once one is picked, its sub-groups, then "Always put …
/// in …" (a merchant fix, over how many charges it reaches, new ones included) or "Just this one".
/// A charge already placed by a fix shows "Your fix" and Remove; under a merchant fix it can also
/// move on its own. A charge also shows what paid it back and the payments in that might have; money
/// in by Venmo or Zelle shows the charge it pays back, or the charges it might. Amounts follow the
/// screen's eye. A server without the route keeps the sheet open with the reason and no controls.
struct MoneyFixSheet: View {
    let target: MoneyFixTarget
    let hidden: Bool
    let model: MoneyFixModel
    @State private var picked: MoneyGroup?
    /// The picked group's sub-group, when one is picked too.
    @State private var pickedSub: MoneySpending.GroupInfo.Sub?
    /// "Just this one…" under a merchant fix: the picker with only the charge-scope action.
    @State private var movingAlone = false
    /// The sheet's height that shows everything, from the last layout; nil until measured.
    @State private var fitted: CGFloat?
    /// Opens at `fitted`; a drag reaches `.large`, which a long picker at large text falls back to.
    @State private var detent = PresentationDetent.large
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var row: MoneySpending.Transaction { target.row }

    /// The sheet's height that shows all of its content: the scroll content plus what sits over it
    /// (the header bar above, the pinned actions and the home indicator below). The scroll view
    /// spans the sheet, so this doesn't depend on the sheet's height now. Nil before a real layout.
    static func fittedHeight(_ geometry: ScrollGeometry) -> CGFloat? {
        fittedHeight(content: geometry.contentSize.height, top: geometry.contentInsets.top,
                     bottom: geometry.contentInsets.bottom, container: geometry.containerSize.height)
    }

    static func fittedHeight(content: CGFloat, top: CGFloat, bottom: CGFloat, container: CGFloat) -> CGFloat? {
        container > 0 ? (content + top + bottom).rounded(.up) : nil
    }

    var body: some View {
        let fix = MoneyFixModel.fix(for: row, in: target.spending)
        let payback = target.spending.paybacks.first { $0.id == row.id }
        let moneyIn = row.paysBack != nil || payback != nil
        let picking = !model.unsupported && !moneyIn && (fix == nil || movingAlone)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HXSpace.xl) {
                    header
                    if !model.unsupported {
                        if let paid = row.paysBack {
                            paysBack(paid)
                        } else if let payback {
                            VStack(alignment: .leading, spacing: 8) {
                                HXSectionHeader(title: "Pays back")
                                MoneyPaybackChoices(payback: payback, spending: target.spending, hidden: hidden,
                                                    model: model) { dismiss() }
                            }
                        } else if let fix, !movingAlone {
                            yourFix(fix)
                        } else {
                            groups
                        }
                        if !moneyIn, !movingAlone, row.amount < 0 {
                            MoneyPaidBackSection(charge: row, spending: target.spending, hidden: hidden, model: model) { dismiss() }
                        }
                    }
                    // While picking, a failed save shows in the pinned bar, beside the button that tried it.
                    if !picking, let error = model.error {
                        MoneyFixErrorLine(text: error)
                    }
                }
                .padding(16)
            }
            .onScrollGeometryChange(for: CGFloat?.self, of: Self.fittedHeight) { _, height in
                if let height { refit(to: height) }
            }
            // Pinned at the foot, so the actions stay in reach when the groups run past the sheet.
            .safeAreaInset(edge: .bottom) {
                if picking {
                    VStack(alignment: .leading, spacing: 8) {
                        if let error = model.error { MoneyFixErrorLine(text: error) }
                        actions(chargeOnly: fix != nil)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.hxCanvas)
                    // The edge says the groups go on under it when they are cut off.
                    .overlay(alignment: .top) { HXRowDivider() }
                }
            }
            .background(Color.hxCanvas.ignoresSafeArea())
            .hxNavigationTitle("Fix group")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(verbatim: "Cancel") }
                        .disabled(model.isWorking)
                }
            }
        }
        .preference(key: MoneyFixSheetFitKey.self, value: fitted)
        .presentationDetents(fitted.map { [.height($0), .large] } ?? [.large], selection: $detent)
        .interactiveDismissDisabled(model.isWorking)
        .onAppear { model.clearError() }
    }

    /// Sizes the sheet to its content whenever the content changes (a pick rewording Always…, an
    /// error in the bar). It follows while the sheet sits at its fitted height (or before the first
    /// fit), and leaves `.large` alone once it was dragged there. The system keeps a height past
    /// `.large` at `.large`.
    private func refit(to height: CGFloat) {
        if let fitted, abs(fitted - height) <= 1 { return }
        let following = fitted == nil || detent != .large
        fitted = height
        if following { detent = .height(height) }
    }

    /// "Food & drink · Coffee", or the group alone.
    private var placeName: String {
        let group = MoneyFixModel.groupName(row.group)
        return target.spending.subName(group: row.group, sub: row.sub).map { "\(group) · \($0)" } ?? group
    }

    private var currentGroup: String { row.group == "transfer" ? MoneyGroup.notSpending.rawValue : row.group ?? "" }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: row.name)
                .font(AppFont.headline())
                .foregroundStyle(Color.hxTextPrimary)
            if let description = row.description, !description.isEmpty, description != row.name {
                Text(verbatim: description)
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                MoneySeriesDot(group: row.group)
                Text(verbatim: "In \(placeName) · \(MoneyPoint.label(day: row.day)) ·")
                    .foregroundStyle(.hxSecondary)
                Text(verbatim: MoneySpendingCopy.signedCents(row.amount, hidden: hidden))
                    .foregroundStyle(Color.hxTextPrimary)
                    .monospacedDigit()
            }
            .font(AppFont.caption())
            .padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Picking a group

    private var groups: some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: movingAlone ? "Move just this one to" : "Move to")
            MoneyGroupPicker(groups: MoneyGroup.allCases.filter { $0.rawValue != currentGroup || hasSubs($0) },
                             picked: picked) { group in
                withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) {
                    if picked != group { pickedSub = nil }
                    picked = group
                }
            }
            if let picked, hasSubs(picked) {
                HXSectionHeader(title: "Which kind? (optional)")
                    .padding(.top, 8)
                FlowRow(spacing: 8) {
                    ForEach(target.spending.subs(for: picked).filter { picked.rawValue != currentGroup || $0.key != row.sub }) { sub in
                        ChoiceButton(title: sub.name, isSelected: pickedSub == sub) {
                            withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) {
                                pickedSub = pickedSub == sub ? nil : sub
                            }
                        }
                    }
                }
            }
        }
    }

    /// The group it's in stays a choice when it has sub-groups: moving a charge to another one.
    private func hasSubs(_ group: MoneyGroup) -> Bool { !target.spending.subs(for: group).isEmpty }

    /// A rule for the merchant's charges, or just this one. `chargeOnly` under a merchant fix, or
    /// for a charge with no merchant key.
    private func actions(chargeOnly: Bool) -> some View {
        let count = MoneyFixModel.merchantCount(row, in: target.spending)
        return VStack(spacing: 8) {
            if model.isWorking {
                ProgressView().frame(maxWidth: .infinity, minHeight: 40)
            } else if !chargeOnly, let merchant = row.merchant, count > 0 {
                VStack(spacing: 4) {
                    Button { apply(.merchant, key: merchant) } label: {
                        Text(verbatim: MoneyFixModel.alwaysTitle(row.name, in: picked, sub: pickedSub))
                    }
                    .buttonStyle(.hxPrimary)
                    .accessibilityHint(Text(verbatim: MoneyFixModel.alwaysCaption(count)))
                    Text(verbatim: MoneyFixModel.alwaysCaption(count))
                        .font(AppFont.caption())
                        .foregroundStyle(.hxSecondary)
                        .multilineTextAlignment(.center)
                        .accessibilityHidden(true)
                }
                .padding(.bottom, 4)
                Button { apply(.charge, key: row.id) } label: { Text(verbatim: "Just this one") }
                    .buttonStyle(.hxSecondary)
            } else {
                Button { apply(.charge, key: row.id) } label: { Text(verbatim: "Just this one") }
                    .buttonStyle(.hxPrimary)
            }
        }
        .disabled(picked == nil || (picked?.rawValue == currentGroup && pickedSub == nil))
    }

    private func apply(_ scope: MoneyFixScope, key: String) {
        guard let picked else { return }
        Task {
            if await model.save(scope: scope, key: key, group: picked, sub: pickedSub, name: row.name) { dismiss() }
        }
    }

    // MARK: Already fixed

    private func yourFix(_ fix: MoneySpending.Fix) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Your fix")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    MoneySeriesDot(group: fix.group)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: [MoneyFixModel.groupName(fix.group),
                                        target.spending.subName(group: fix.group, sub: fix.sub)]
                                .compactMap { $0 }.joined(separator: " · "))
                            .font(AppFont.subheadline(weight: .medium))
                            .foregroundStyle(Color.hxTextPrimary)
                        Text(verbatim: fix.scope == MoneyFixScope.charge.rawValue
                             ? "This charge only"
                             : "Every charge from \(fix.name)")
                            .font(AppFont.caption())
                            .foregroundStyle(.hxSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                if model.isWorking {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 40)
                } else {
                    Button { remove(fix) } label: { Text(verbatim: "Remove") }
                        .buttonStyle(.hxSecondary)
                        .accessibilityHint(Text(verbatim: "Puts it back where the rules place it"))
                    if MoneyFixModel.canMoveAlone(under: fix) {
                        Button {
                            withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { movingAlone = true }
                        } label: { Text(verbatim: "Just this one…") }
                            .buttonStyle(.hxSecondary)
                            .accessibilityHint(Text(verbatim: "Moves this charge alone and keeps the fix for \(fix.name)"))
                    }
                }
            }
            .padding(HXSpace.cardInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hxCard()
        }
    }

    // MARK: Money in that pays back a charge

    private func paysBack(_ charge: String) -> some View {
        let target = self.target.spending.transactions([charge]).first
        return VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Pays back")
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: target?.name ?? "A charge")
                        .font(AppFont.subheadline(weight: .medium))
                        .foregroundStyle(Color.hxTextPrimary)
                    if let target {
                        Text(verbatim: "\(MoneyPoint.label(day: target.day)) · \(MoneySpendingCopy.signedCents(target.amount, hidden: hidden)) · it comes off \(MoneyFixModel.groupName(target.group))")
                            .font(AppFont.caption())
                            .foregroundStyle(.hxSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                if model.isWorking {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 40)
                } else {
                    Button {
                        Task { if await model.remove(scope: .payback, key: row.id) { dismiss() } }
                    } label: { Text(verbatim: "Unlink") }
                        .buttonStyle(.hxSecondary)
                        .accessibilityHint(Text(verbatim: "Counts it as not spending again"))
                }
            }
            .padding(HXSpace.cardInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hxCard()
        }
    }

    private func remove(_ fix: MoneySpending.Fix) {
        guard let scope = MoneyFixScope(rawValue: fix.scope) else { return }
        Task {
            if await model.remove(scope: scope, key: fix.key) { dismiss() }
        }
    }
}

/// Why a save or remove failed, inline where it was tried: Fix group, the queue, Your fixes.
/// Fix group's fitted height, for the review renders.
struct MoneyFixSheetFitKey: PreferenceKey {
    static var defaultValue: CGFloat?
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = nextValue() ?? value }
}

struct MoneyFixErrorLine: View {
    let text: String

    var body: some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
            .font(AppFont.footnote())
            .foregroundStyle(Color.hxDanger)
    }
}

/// The groups as choices on a sheet's plain surface (Fix group, the Needs a group queue): Nous blue
/// when picked, named, since six groups share one gray in the charts. A suggestion (the queue's)
/// leads with a sparkle and stays unpicked: it is a hint, and a tap saves.
struct MoneyGroupPicker: View {
    let groups: [MoneyGroup]
    let picked: MoneyGroup?
    var suggested: MoneyGroup?
    let pick: (MoneyGroup) -> Void

    /// The choices in order, the suggestion first.
    var ordered: [MoneyGroup] {
        guard let suggested, groups.contains(suggested) else { return groups }
        return [suggested] + groups.filter { $0 != suggested }
    }

    func isSelected(_ group: MoneyGroup) -> Bool { picked == group }

    var body: some View {
        FlowRow(spacing: 8) {
            ForEach(ordered) { group in
                ChoiceButton(title: group.name, isSelected: isSelected(group),
                             symbol: group == suggested ? "sparkles" : nil) { pick(group) }
                    .accessibilityValue(group == suggested ? Text(verbatim: "Suggested") : Text(verbatim: ""))
            }
        }
    }
}

/// "Moved 6 charges to Food & drink · Undo", pinned over the foot of Spending after a save until
/// it's dismissed or the screen goes away. A failed Undo stays, with the reason, as Try again (or
/// with only Dismiss when the server has no fix route).
struct MoneyFixNote: View {
    let note: MoneyFixModel.Note
    let model: MoneyFixModel
    /// After the server takes the fix back, with its key (the queue returns to that merchant).
    var undone: (String) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: model.undoError.map { "Couldn't undo: \($0)" } ?? note.text)
                .font(AppFont.footnote())
                .foregroundStyle(model.undoError == nil ? Color.hxTextPrimary : Color.hxDanger)
                .lineLimit(2)
                // Two lines at large text keep clear of the card's edge.
                .padding(.vertical, 8)
            Spacer(minLength: 8)
            if model.isWorking {
                ProgressView().frame(minWidth: 44, minHeight: 44)
            } else {
                if !model.unsupported {  // a server without the route would only fail again
                    Button {
                        let key = note.key
                        Task { if await model.undo() { undone(key) } }
                    } label: {
                        Text(verbatim: model.undoError == nil ? "Undo" : "Try again")
                            .font(AppFont.subheadline(weight: .semibold))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHint(Text(verbatim: "Puts the charges back where they were"))
                }
                Button { model.dismissNote() } label: {
                    Image(systemName: "xmark")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(.hxSecondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hxPress(.row))
                .accessibilityLabel(Text(verbatim: "Dismiss"))
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hxCard()
        .hxShadow(.float)
    }
}
