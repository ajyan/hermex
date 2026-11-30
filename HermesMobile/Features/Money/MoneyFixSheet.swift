import Observation
import SwiftUI

/// Saves and takes back category fixes for one visit to Spending. Nothing on screen changes until
/// the server answers ok: a save reloads `spending.json`, then offers "Moved N charges to … · Undo".
/// A server without the route (404) sets `unsupported`, which hides the fix controls for this visit.
@MainActor
@Observable
final class MoneyFixModel {
    typealias Note = (text: String, scope: MoneyFixScope, key: String)

    /// Why the last save or remove failed, shown in the sheet; nil once one works.
    private(set) var error: String?
    /// What the last save moved, with the fix Undo takes back.
    private(set) var note: Note?
    /// Why the last Undo failed; the note stays so it can be tried again.
    private(set) var undoError: String?
    private(set) var unsupported = false
    /// A save, remove or undo is waiting on the server.
    private(set) var isWorking = false

    @ObservationIgnored private let client: any MoneyFixClient
    @ObservationIgnored private let reload: () async -> Void

    init(client: any MoneyFixClient, reload: @escaping () async -> Void) {
        self.client = client
        self.reload = reload
    }

    /// Saves the fix, reloads Spending, then notes what moved. False keeps the sheet open.
    func save(scope: MoneyFixScope, key: String, group: MoneyGroup, name: String) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        error = nil
        do {
            let moved = try await client.fix(scope: scope, key: key, group: group, name: name)
            await reload()
            undoError = nil
            note = (Self.movedText(moved, to: group), scope, key)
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

    /// Takes back the fix the note names. A failure keeps the note, with the reason.
    func undo() async {
        guard let note, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        undoError = nil
        do {
            _ = try await client.remove(scope: note.scope, key: note.key)
            await reload()
            self.note = nil
        } catch {
            if Self.isNotFound(error) { unsupported = true; self.note = nil }
            undoError = error.localizedDescription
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

    static func movedText(_ moved: Int, to group: MoneyGroup) -> String {
        "Moved \(moved) \(moved == 1 ? "charge" : "charges") to \(group.name)"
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

    /// The charges from this row's merchant in `spending.transactions`, the months the file holds,
    /// which is all the app has; the server's count after a save can be larger.
    static func merchantCount(_ row: MoneySpending.Transaction, in spending: MoneySpending) -> Int {
        guard let merchant = row.merchant else { return 0 }
        return spending.transactions.reduce(0) { $0 + ($1.merchant == merchant ? 1 : 0) }
    }

    /// A raw group key's name: "food" → "Food & drink", "transfer" → "Not spending".
    static func groupName(_ key: String?) -> String {
        guard let key, !key.isEmpty else { return "Other" }
        if key == "transfer" { return MoneyGroup.notSpending.name }
        return MoneyGroup(rawValue: key)?.name ?? key.prefix(1).uppercased() + key.dropFirst()
    }
}

/// Fix group, opened from a charge on Spending: the merchant and its bank text, the groups as
/// chips (the one it's in left out), then "Move all N … charges" or "Just this one". A charge
/// already placed by a fix shows "Your fix" and Remove instead. Amounts follow the screen's eye.
struct MoneyFixSheet: View {
    let row: MoneySpending.Transaction
    let spending: MoneySpending
    let hidden: Bool
    let model: MoneyFixModel
    @State private var picked: MoneyGroup?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if let fix = MoneyFixModel.fix(for: row, in: spending) {
                        yourFix(fix)
                    } else {
                        groups
                        actions
                    }
                    if let error = model.error {
                        Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                            .font(AppFont.footnote())
                            .foregroundStyle(Color.hxDanger)
                    }
                }
                .padding(16)
            }
            .background(Color.hxCanvas.ignoresSafeArea())
            .hxNavigationTitle("Change group")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(verbatim: "Cancel") }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(model.isWorking)
        .onAppear { model.clearError() }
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
            HStack(spacing: 6) {
                MoneySeriesDot(group: row.group)
                Text(verbatim: "In \(MoneyFixModel.groupName(row.group)) · \(MoneyPoint.label(day: row.day)) · "
                     + MoneySpendingCopy.signedCents(row.amount, hidden: hidden))
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
                    .monospacedDigit()
            }
            .padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Picking a group

    private var groups: some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Move to")
            FlowRow(spacing: 8) {
                ForEach(MoneyGroup.allCases.filter { $0.rawValue != currentGroup }) { group in
                    chip(group)
                }
            }
        }
    }

    /// The group's name carries it; its series dot trails, since six groups share one gray.
    private func chip(_ group: MoneyGroup) -> some View {
        let isPicked = picked == group
        return Button {
            withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) { picked = group }
        } label: {
            HXChip(paper: .money, symbol: isPicked ? "checkmark" : nil, label: group.name) {
                if group != .notSpending { MoneySeriesDot(group: group.rawValue) }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.chatTactile(.capsule))
        .accessibilityLabel(Text(verbatim: group.name))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    @ViewBuilder
    private var actions: some View {
        let count = MoneyFixModel.merchantCount(row, in: spending)
        VStack(spacing: 8) {
            if model.isWorking {
                ProgressView().frame(maxWidth: .infinity, minHeight: 40)
            } else {
                if let merchant = row.merchant, count > 0 {
                    Button { apply(.merchant, key: merchant) } label: {
                        Text(verbatim: count > 1 ? "Move all \(count) \(row.name) charges" : "Move every \(row.name) charge")
                    }
                    .buttonStyle(.chatDecision(.primary))
                    Button { apply(.charge, key: row.id) } label: { Text(verbatim: "Just this one") }
                        .buttonStyle(.chatDecision(.secondary))
                } else {
                    Button { apply(.charge, key: row.id) } label: { Text(verbatim: "Just this one") }
                        .buttonStyle(.chatDecision(.primary))
                }
            }
        }
        .disabled(picked == nil)
    }

    private func apply(_ scope: MoneyFixScope, key: String) {
        guard let picked else { return }
        Task {
            let saved = await model.save(scope: scope, key: key, group: picked, name: row.name)
            if saved || model.unsupported { dismiss() }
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
                        Text(verbatim: MoneyFixModel.groupName(fix.group))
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
                        .buttonStyle(.chatDecision(.secondary))
                        .accessibilityHint(Text(verbatim: "Puts it back where the rules place it"))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hxCard()
        }
    }

    private func remove(_ fix: MoneySpending.Fix) {
        guard let scope = MoneyFixScope(rawValue: fix.scope) else { return }
        Task {
            let removed = await model.remove(scope: scope, key: fix.key)
            if removed || model.unsupported { dismiss() }
        }
    }
}

/// "Moved 6 charges to Food & drink · Undo" at the top of Spending after a save, until it's
/// dismissed or the screen goes away. A failed Undo stays, with the reason, as Try again.
struct MoneyFixNote: View {
    let note: MoneyFixModel.Note
    let model: MoneyFixModel

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: model.undoError.map { "Couldn't undo: \($0)" } ?? note.text)
                .font(AppFont.footnote())
                .foregroundStyle(model.undoError == nil ? Color.hxTextSecondary : Color.hxDanger)
                .lineLimit(2)
            Spacer(minLength: 8)
            if model.isWorking {
                ProgressView().frame(minWidth: 44, minHeight: 44)
            } else {
                Button { Task { await model.undo() } } label: {
                    Text(verbatim: model.undoError == nil ? "Undo" : "Try again")
                        .font(AppFont.subheadline(weight: .semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityHint(Text(verbatim: "Puts the charges back where they were"))
                Button { model.dismissNote() } label: {
                    Image(systemName: "xmark")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(.hxSecondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "Dismiss"))
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hxCard()
    }
}
