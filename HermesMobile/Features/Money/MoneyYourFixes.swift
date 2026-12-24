import SwiftUI

/// The words for a saved fix, and taking one back from the list.
@MainActor
enum MoneyYourFixes {
    /// "Trader Joe's → Food & drink", "Venmo Cashout → pays back Alamo Drafthouse".
    static func title(_ fix: MoneySpending.Fix) -> String {
        if fix.scope == MoneyFixScope.payback.rawValue {
            guard fix.charge != nil else { return "\(fix.name) → not a payback" }
            return "\(fix.name) → pays back \(fix.chargeName ?? "a charge")"
        }
        return "\(fix.name) → \(MoneyFixModel.groupName(fix.group))"
    }

    /// "6 charges", or "Just this charge · Oct 14" for a charge fix (without the day when the charge
    /// isn't in the file).
    static func detail(_ fix: MoneySpending.Fix) -> String {
        if fix.scope == MoneyFixScope.payback.rawValue {
            return fix.day.map { "Payment in · \(MoneyPoint.label(day: $0))" } ?? "Payment in"
        }
        if fix.scope == MoneyFixScope.charge.rawValue {
            guard let day = fix.day, !day.isEmpty else { return "Just this charge" }
            return "Just this charge · \(MoneyPoint.label(day: day))"
        }
        return fix.count == 1 ? "1 charge" : "\(fix.count) charges"
    }

    /// VoiceOver's reading, without the arrow: "Trader Joe's, moved to Food & drink, 6 charges".
    static func spoken(_ fix: MoneySpending.Fix) -> String {
        if fix.scope == MoneyFixScope.payback.rawValue {
            return "\(title(fix).replacingOccurrences(of: " → ", with: ", ")), \(detail(fix))"
        }
        return "\(fix.name), moved to \(MoneyFixModel.groupName(fix.group)), \(detail(fix))"
    }

    /// A swipe on the list: takes the swiped fix back and reloads Spending. The row stays until the
    /// server answers; a failure leaves it there with the reason.
    static func remove(at offsets: IndexSet, of fixes: [MoneySpending.Fix], with model: MoneyFixModel) async -> Bool {
        guard let offset = offsets.first, fixes.indices.contains(offset),
              let scope = MoneyFixScope(rawValue: fixes[offset].scope) else { return false }
        return await model.remove(scope: scope, key: fixes[offset].key)
    }
}

/// The way to every fix saved, to take one back: under Needs a group in "Where it went" (one card
/// with it), and on its own card on the year.
struct MoneyYourFixesRow: View {
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Text(verbatim: "Your fixes")
                    .font(AppFont.subheadline(weight: .medium))
                    .foregroundStyle(Color.hxTextPrimary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(AppFont.caption(weight: .semibold))
                    .foregroundStyle(.hxSecondary)
            }
            .padding(.horizontal, HXSpace.cardInset)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityLabel(Text(verbatim: count == 1 ? "Your fixes, 1 fix" : "Your fixes, \(count) fixes"))
        .accessibilityHint(Text(verbatim: "Lists the groups you changed, to take one back"))
    }
}

/// Your fixes, opened from "Where it went" on Spending: every fix saved, a merchant's or one charge's, and
/// the group it moved to. Swipe one away to put its charges back where the rules place them.
struct MoneyYourFixesView: View {
    let viewModel: MoneyViewModel
    let model: MoneyFixModel

    var body: some View {
        let fixes = viewModel.spending?.fixes ?? []
        List {
            if let error = model.error {
                Section {
                    MoneyFixErrorLine(text: error)
                        .listRowBackground(Color.hxSurface)
                }
            }
            Section {
                if fixes.isEmpty {
                    Text(verbatim: "No fixes. Charges sit where the rules place them.")
                        .font(AppFont.subheadline())
                        .foregroundStyle(.hxSecondary)
                        .listRowBackground(Color.hxSurface)
                }
                ForEach(fixes) { fix in
                    row(fix)
                        .listRowSeparatorTint(Color.hxSeparator)
                }
                .onDelete { offsets in
                    Task { _ = await MoneyYourFixes.remove(at: offsets, of: fixes, with: model) }
                }
                .deleteDisabled(model.isWorking)
            } footer: {
                if !fixes.isEmpty {
                    Text(verbatim: "Swipe a fix away to put its charges back where the rules place them.")
                        .font(AppFont.caption())
                        .foregroundStyle(.hxSecondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.hxCanvas.ignoresSafeArea())
        .hxNavigationTitle("Your fixes")
        .toolbar {
            if model.isWorking {
                ToolbarItem(placement: .topBarTrailing) { ProgressView() }
            }
        }
        .onAppear { model.clearError() }
    }

    private func row(_ fix: MoneySpending.Fix) -> some View {
        HStack(spacing: 10) {
            MoneySeriesDot(group: fix.group)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: MoneyYourFixes.title(fix))
                    .font(AppFont.subheadline(weight: .medium))
                    .foregroundStyle(Color.hxTextPrimary)
                Text(verbatim: MoneyYourFixes.detail(fix))
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(Color.hxSurface)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: MoneyYourFixes.spoken(fix)))
    }
}
