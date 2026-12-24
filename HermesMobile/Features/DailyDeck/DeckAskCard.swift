import SwiftUI
import UIKit

/// The Daily Ask card: today's three roles, read live from `/api/jobs/ask` (`DailyAskModel`), so it
/// stays true after a tap or a later reopen. The brief's `fallback` stands in while loading, on an
/// older deck, or when the server has no job search.
struct DeckAskCard: View {
    let card: DeckCard
    /// The deck's day ("2026-10-19"): the card is live only when it is the server's today.
    let deckDate: String

    @Environment(DailyAskModel.self) private var model: DailyAskModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let model, model.isLive(for: deckDate), case .loaded(let ask) = model.state {
                DailyAskBody(model: model, ask: ask)
            } else {
                Text(verbatim: card.title ?? "Today's Ask")
                    .font(AppFont.display(style: .title2, weight: .semibold))
                    .foregroundStyle(DeckPalette.ask.headline(for: card.title ?? ""))
                if let fallback = card.fallback {
                    Text(verbatim: fallback).font(AppFont.body()).padding(.top, 12)
                }
            }
        }
        .task(id: deckDate) {
            guard let model else { return }
            if case .loaded(let ask) = model.state, ask.today == deckDate { return }
            if case .unavailable = model.state { return }
            await model.load()
        }
    }
}

/// The Ask itself, shared by the Deck card and the Prep gate: the week's counts, three role rows
/// (one open at a time) with the drafted note or opener and the decision card's buttons, Skip today
/// with a reason, Applied elsewhere (a recruiter or startup application, counted toward the week),
/// Steer (a standing note that lifts matching titles on the next Ask), and a Pass sheet whose Company
/// and Title choices become filter rules. Keyed by
/// the Ask's day, so what was typed or opened yesterday never carries into today's Ask.
struct DailyAskBody: View {
    let model: DailyAskModel
    let ask: DailyAsk

    var body: some View {
        DailyAskForm(model: model, ask: ask).id(ask.today)
    }

    /// An application or outreach opens Prep for the day, so the open Ask card's foot offers Open Prep.
    static func opensPrep(_ outcome: DailyAskOutcome) -> Bool {
        ["applied", "sent", "moved", "prepped"].contains(outcome.event)
    }

    static func doneLine(_ outcome: DailyAskOutcome) -> String {
        switch outcome.event {
        case "applied": return "Applied to \(outcome.company ?? "the role") — Prep is open"
        case "sent":
            let who = outcome.name.map { "\($0) at " } ?? ""
            return "Reached out to \(who)\(outcome.company ?? "them") — Prep is open"
        case "moved":
            let company = outcome.company ?? "a job"
            if outcome.booked == true { return "Booked \(company): \(outcome.stage ?? "an interview") — Prep is open" }
            return outcome.added == true ? "Added \(company) to your search — Prep is open"
                : "Moved \(company) to \(outcome.stage ?? "its next stage") — Prep is open"
        case "prepped":
            return "Prepped for \(outcome.company ?? "an interview"): \(outcome.step ?? "a plan step") — Prep is open"
        default: return "Skipped: \(outcome.reason ?? "")"
        }
    }

    /// The longest steer the server keeps.
    static let steerLimit = 120

    /// The steer as it would be saved, trimmed; nil when it runs past what the server keeps, so
    /// Save never cuts words off.
    static func steerToSave(_ typed: String) -> String? {
        let note = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return note.count <= steerLimit ? note : nil
    }

    static func loggedLine(_ logged: DailyAskElsewhere) -> String {
        guard let via = logged.via, !via.isEmpty else { return "Logged \(logged.company)" }
        return "Logged \(logged.company), via \(via)"
    }

    static func neverMissTwiceLine(_ ask: DailyAsk) -> String? {
        guard ask.needsNeverMissTwice, let previous = ask.previous else { return nil }
        return "Yesterday's Ask was \(previous) — never miss twice."
    }

    /// The week's applications and outreach as pips. The server counts them the one way the pipeline does
    /// (`job_pipeline.week`), so these match the search card, the close card and Prep. Nil when either is missing.
    static func weekCounts(_ ask: DailyAsk) -> (applications: JobCount, outreach: JobCount)? {
        guard let a = ask.week?.applications?.count, let o = ask.week?.outreach?.count else { return nil }
        return (a, o)
    }
}

private struct DailyAskForm: View {
    let model: DailyAskModel
    let ask: DailyAsk

    @State private var expandedID: String?
    /// Rows switched to the other way in ("Reach out instead" / "Apply instead").
    @State private var flipped: Set<String> = []
    @State private var names: [String: String] = [:]
    /// The one inline form open below the roles.
    @State private var panel: Panel?
    @State private var skipReason = ""
    @State private var elsewhereCompany = ""
    @State private var elsewhereVia = ""
    @State private var steerNote = ""
    @State private var passing: DailyAskRole?
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Every action closes the keyboard first, so a field typed in never strands it over the card.
    @discardableResult
    private func act(_ action: DailyAskAction) async -> Bool {
        HXKeyboard.dismiss()
        return await model.act(action)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: "Today's Ask").font(AppFont.display(style: .title2, weight: .semibold))
                if model.pending {
                    ProgressView().accessibilityLabel(Text(verbatim: "Saving"))
                }
            }
            if let week = DailyAskBody.weekCounts(ask) {
                VStack(alignment: .leading, spacing: 6) {
                    JobCountPips(label: "Applications", count: week.applications, layout: .beside)
                    JobCountPips(label: "Outreach", count: week.outreach, layout: .beside)
                }
                .padding(.top, 8)
            }
            if let outcome = ask.outcome {
                Text(verbatim: DailyAskBody.doneLine(outcome)).font(AppFont.body()).padding(.top, 16)
            } else {
                if let line = DailyAskBody.neverMissTwiceLine(ask) {
                    Text(verbatim: line).font(AppFont.subheadline(weight: .semibold)).padding(.top, 12)
                }
                ForEach(Array((ask.roles ?? []).enumerated()), id: \.element.id) { index, role in
                    if index > 0 { HXRowDivider().padding(.vertical, HXSpace.xs) } else { Spacer().frame(height: HXSpace.lg) }
                    row(role)
                }
            }
            ForEach(Array((ask.elsewhere ?? []).enumerated()), id: \.offset) { index, logged in
                Text(verbatim: DailyAskBody.loggedLine(logged))
                    .font(AppFont.subheadline())
                    .foregroundStyle(DeckPalette.ask.secondaryInk)
                    .padding(.top, index == 0 ? 16 : 4)
            }
            if let steer = ask.steer {
                Text(verbatim: "Steering toward: \(steer)")
                    .font(AppFont.subheadline())
                    .foregroundStyle(DeckPalette.ask.secondaryInk)
                    .padding(.top, 12)
            }
            moreActions.padding(.top, 20)
            if let error = model.error {
                Text(verbatim: error).font(AppFont.footnote()).foregroundStyle(Color.hxDanger).padding(.top, 12)
            }
        }
        .disabled(model.pending)
        .sheet(item: $passing) { role in
            // Closes only once the server saved the Pass, so a failure keeps the typed reason.
            DailyAskPassSheet(role: role, model: model) { reason, rule in
                if await act(.pass(role: role.id, reason: reason, rule: rule)) { passing = nil }
            }
        }
    }

    @ViewBuilder
    private func row(_ role: DailyAskRole) -> some View {
        let isOpen = expandedID == role.id
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { expandedID = isOpen ? nil : role.id }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: role.company).font(AppFont.headline())
                        Text(verbatim: role.title).font(AppFont.subheadline())
                        let detail = [role.location, role.bandLabel].compactMap { $0 }.joined(separator: " · ")
                        if !detail.isEmpty {
                            Text(verbatim: detail).font(AppFont.caption()).foregroundStyle(DeckPalette.ask.secondaryInk).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(AppFont.caption(weight: .semibold))
                        .foregroundStyle(DeckPalette.ask.secondaryInk)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.row))
            .accessibilityLabel(Text(verbatim: [role.company, role.title, role.location, role.bandLabel]
                .compactMap { $0 }.joined(separator: ", ")))
            .accessibilityHint(Text(verbatim: isOpen ? "Hides the draft" : "Shows the draft and actions"))
            if isOpen { expanded(role) }
        }
    }

    @ViewBuilder
    private func expanded(_ role: DailyAskRole) -> some View {
        let reach = ask.isReachFirst != flipped.contains(role.id)
        if reach {
            if let text = role.opener { draftBlock(heading: "Opener", text: text) }
        } else {
            if let text = role.note { textBlock(heading: "The role", text: text) }
            if let text = role.catch, !text.isEmpty { textBlock(heading: "Might not fit", text: text) }
        }
        if reach {
            TextField(text: Binding(get: { names[role.id] ?? "" }, set: { names[role.id] = $0 })) {
                Text(verbatim: "Who you messaged (optional)")
            }
            .font(AppFont.body())
            .textContentType(.name)
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { actions(role, reach: reach) }
            VStack(alignment: .leading, spacing: 8) { actions(role, reach: reach) }
        }
    }

    @ViewBuilder
    private func actions(_ role: DailyAskRole, reach: Bool) -> some View {
        if reach {
            if let link = role.searchUrl.flatMap(URL.init(string:)) {
                ChoiceButton(title: "Open LinkedIn search", isSelected: false) { openURL(link) }
            }
            ChoiceButton(title: "Sent", isSelected: false) {
                let name = names[role.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { await act(.sent(role: role.id, name: name?.isEmpty == false ? name : nil)) }
            }
            ChoiceButton(title: "Apply instead", isSelected: false) { flip(role) }
        } else {
            if let link = role.url.flatMap(URL.init(string:)) {
                ChoiceButton(title: "Open posting", isSelected: false) { openURL(link) }
            }
            ChoiceButton(title: "Applied", isSelected: false) { Task { await act(.applied(role: role.id)) } }
            ChoiceButton(title: "Reach out instead", isSelected: false) { flip(role) }
        }
        ChoiceButton(title: "Pass", isSelected: false) { passing = role }
    }

    private func flip(_ role: DailyAskRole) {
        if flipped.contains(role.id) { flipped.remove(role.id) } else { flipped.insert(role.id) }
    }

    /// A labeled read-only paragraph: what the role is, or its catch.
    private func textBlock(heading: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: heading)
                .font(AppFont.caption(weight: .semibold))
                .foregroundStyle(DeckPalette.ask.secondaryInk)
            Text(verbatim: text).font(AppFont.body()).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The follow-up card's draft block, read-only, with Copy.
    private func draftBlock(heading: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(verbatim: heading)
                Spacer(minLength: 8)
                Button { UIPasteboard.general.string = text } label: {
                    Label { Text(verbatim: "Copy") } icon: { Image(systemName: "doc.on.doc") }
                        .frame(minHeight: HXSpace.rowCompact)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hxPress(.row))
                .accessibilityLabel(Text(verbatim: "Copy \(heading.lowercased())"))
            }
            .font(AppFont.caption(weight: .semibold))
            .foregroundStyle(DeckPalette.ask.secondaryInk)
            Text(verbatim: text).font(AppFont.body()).textSelection(.enabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hxSurface, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
    }

    private enum Panel { case skip, elsewhere, steer }

    /// Skip today (only before today's action), Applied elsewhere (weekdays), and Steer, each opening
    /// its form inline below.
    @ViewBuilder
    private var moreActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { panelButtons }
            VStack(alignment: .leading, spacing: 8) { panelButtons }
        }
        switch panel {
        case .skip:
            let reason = skipReason.trimmingCharacters(in: .whitespacesAndNewlines)
            HStack(spacing: 8) {
                field("Why are you skipping?", text: $skipReason)
                ChoiceButton(title: "Skip", isSelected: !reason.isEmpty) {
                    guard !reason.isEmpty else { return }
                    Task { await act(.skip(reason: reason)) }
                }
                .disabled(reason.isEmpty)
            }
            .padding(.top, 10)
        case .elsewhere:
            let company = elsewhereCompany.trimmingCharacters(in: .whitespacesAndNewlines)
            let via = elsewhereVia.trimmingCharacters(in: .whitespacesAndNewlines)
            VStack(alignment: .leading, spacing: 8) {
                field("Company", text: $elsewhereCompany)
                field("Via (recruiter, LinkedIn…), optional", text: $elsewhereVia)
                ChoiceButton(title: "Log", isSelected: !company.isEmpty) {
                    guard !company.isEmpty else { return }
                    Task {
                        if await act(.elsewhere(company: company, via: via.isEmpty ? nil : via)) {
                            elsewhereCompany = ""
                            elsewhereVia = ""
                            panel = nil
                        }
                    }
                }
                .disabled(company.isEmpty)
            }
            .padding(.top, 10)
        case .steer:
            let note = DailyAskBody.steerToSave(steerNote) ?? ""
            let count = steerNote.trimmingCharacters(in: .whitespacesAndNewlines).count
            let tooLong = count > DailyAskBody.steerLimit
            VStack(alignment: .leading, spacing: 8) {
                // A steer is title words, not a note: it lifts roles whose titles hold every word of a phrase.
                field("Words in the titles you want, e.g. AI engineer, forward deployed", text: $steerNote, minLines: 3)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "Roles with these words in their titles move up on the next Ask. Separate titles with commas.")
                        .foregroundStyle(DeckPalette.ask.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: "\(count)/\(DailyAskBody.steerLimit)")
                        .monospacedDigit()
                        .foregroundStyle(tooLong ? Color.hxWarning : DeckPalette.ask.secondaryInk)
                        .accessibilityLabel(Text(verbatim: tooLong
                            ? "\(count - DailyAskBody.steerLimit) characters over the limit"
                            : "\(DailyAskBody.steerLimit - count) characters left"))
                }
                .font(AppFont.footnote())
                HStack(spacing: 8) {
                    ChoiceButton(title: "Save", isSelected: !note.isEmpty) {
                        guard !note.isEmpty else { return }
                        Task { if await act(.steer(note: note)) { panel = nil } }
                    }
                    .disabled(note.isEmpty || note == ask.steer)
                    if ask.steer != nil {
                        ChoiceButton(title: "Clear", isSelected: false) {
                            Task {
                                if await act(.steer(note: "")) {
                                    steerNote = ""
                                    panel = nil
                                }
                            }
                        }
                    }
                }
            }
            .padding(.top, 10)
        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var panelButtons: some View {
        if ask.outcome == nil, ask.weekday != false {
            ChoiceButton(title: "Skip today", isSelected: panel == .skip) { toggle(.skip) }
        }
        if ask.weekday != false {
            ChoiceButton(title: "Applied elsewhere", isSelected: panel == .elsewhere) { toggle(.elsewhere) }
        }
        ChoiceButton(title: ask.steer == nil ? "Steer" : "Edit steer", isSelected: panel == .steer) {
            if panel != .steer { steerNote = ask.steer ?? "" }
            toggle(.steer)
        }
    }

    private func toggle(_ next: Panel) {
        panel = panel == next ? nil : next
    }

    /// A box on the card that grows with its words; `minLines` sets how tall it starts.
    private func field(_ prompt: String, text: Binding<String>, minLines: Int = 1) -> some View {
        TextField(text: text, axis: .vertical) { Text(verbatim: prompt) }
            .font(AppFont.body())
            .lineLimit(minLines...)
            .padding(10)
            .withDictation(text)
            .background(Color.hxSurface, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
    }
}

/// Pass on one role: a reason and what was wrong. Company and Title become filter rules on the server.
private struct DailyAskPassSheet: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let role: DailyAskRole
    let model: DailyAskModel
    let pass: (String, String) async -> Void
    @State private var reason = ""
    @State private var rule: String?
    @Environment(\.dismiss) private var dismiss

    private static let rules: [(id: String, label: String)] = [
        ("company", "Company"), ("title", "Title"), ("level", "Level"),
        ("location", "Location"), ("comp", "Comp"), ("other", "Other"),
    ]

    var body: some View {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(verbatim: "\(role.company) — \(role.title)").font(AppFont.headline())
                TextField(text: $reason, axis: .vertical) { Text(verbatim: "Why pass?") }
                    .font(AppFont.body())
                    .padding(10)
                    .withDictation($reason)
                    .background(Color.hxSurface, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
                Text(verbatim: "What was wrong").font(AppFont.subheadline(weight: .semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: HXSpace.sm)], alignment: .leading, spacing: dynamicTypeSize.chipRowGap) {
                    ForEach(Self.rules, id: \.id) { option in
                        ChoiceButton(title: option.label, isSelected: rule == option.id) { rule = option.id }
                    }
                }
                Text(verbatim: "Company and Title stop roles like this from coming back.")
                    .font(AppFont.footnote()).foregroundStyle(Color.hxTextSecondary)
                if let error = model.error {
                    Text(verbatim: error).font(AppFont.footnote()).foregroundStyle(Color.hxDanger)
                }
                Spacer()
            }
            .padding(24)
            .hxNavigationTitle("Pass")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if model.pending {
                        ProgressView().accessibilityLabel(Text(verbatim: "Saving"))
                    } else {
                        Button("Pass") { if let rule { Task { await pass(trimmed, rule) } } }
                            .disabled(trimmed.isEmpty || rule == nil)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
