import SwiftUI

/// The words for a saved fix, and taking one back from the list.
@MainActor
enum MoneyYourFixes {
    /// "Trader Joe's → Food & drink".
    static func title(_ fix: MoneySpending.Fix) -> String {
        "\(fix.name) → \(MoneyFixModel.groupName(fix.group))"
    }

    /// "6 charges", or "Just this charge" for a charge fix.
    static func detail(_ fix: MoneySpending.Fix) -> String {
        if fix.scope == MoneyFixScope.charge.rawValue { return "Just this charge" }
        return fix.count == 1 ? "1 charge" : "\(fix.count) charges"
    }

    /// "Trader Joe's → Food & drink · 6 charges", "Uber Trip → Not spending · just this charge".
    static func line(_ fix: MoneySpending.Fix) -> String {
        let detail = detail(fix)
        return title(fix) + " · " + (fix.scope == MoneyFixScope.charge.rawValue ? detail.lowercased() : detail)
    }

    /// VoiceOver's reading, without the arrow: "Trader Joe's, moved to Food & drink, 6 charges".
    static func spoken(_ fix: MoneySpending.Fix) -> String {
        "\(fix.name), moved to \(MoneyFixModel.groupName(fix.group)), \(detail(fix))"
    }

    /// A swipe on the list: takes the swiped fix back and reloads Spending. The row stays until the
    /// server answers; a failure leaves it there with the reason.
    static func remove(at offsets: IndexSet, of fixes: [MoneySpending.Fix], with model: MoneyFixModel) async -> Bool {
        guard let offset = offsets.first, fixes.indices.contains(offset),
              let scope = MoneyFixScope(rawValue: fixes[offset].scope) else { return false }
        return await model.remove(scope: scope, key: fixes[offset].key)
    }
}

/// Your fixes, opened from the foot of Spending: every fix saved, a merchant's or one charge's, and
/// the group it moved to. Swipe one away to put its charges back where the rules place them.
struct MoneyYourFixesView: View {
    let viewModel: MoneyViewModel
    let model: MoneyFixModel

    var body: some View {
        let fixes = viewModel.spending?.fixes ?? []
        List {
            if let error = model.error {
                Section {
                    Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                        .font(AppFont.footnote())
                        .foregroundStyle(Color.hxDanger)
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
