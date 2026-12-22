import SwiftUI

/// Goals' landing screen: the show-up streak, active personal goals with this week's progress,
/// the Finished shelf, and one quiet row for the goals Atlas works on (a sheet lists them). Pushed
/// from the drawer as `.goals`. Each goal's card opens it (`onOpen`), and its dots check in today
/// (and yesterday while it waits) with a tap; a +1's Add note and Undo float over the bottom.
/// New goal opens a chat drafted to start Atlas's goal interview (`onNewGoal`).
struct GoalsHomeView: View {
    @State private var viewModel: GoalsHomeViewModel
    private let server: URL
    private let onNewGoal: () -> Void
    private let onOpen: (ShellPushDestination) -> Void
    @State private var showsAgentGoals = false

    init(server: URL, onAPIError: @escaping (Error) -> Void, onNewGoal: @escaping () -> Void,
         onOpen: @escaping (ShellPushDestination) -> Void) {
        self.server = server
        self.onNewGoal = onNewGoal
        self.onOpen = onOpen
        _viewModel = State(initialValue: GoalsHomeViewModel(
            client: APIClientGoalsAdapter(apiClient: APIClient(baseURL: server)), onAPIError: onAPIError,
            onChange: { GoalsWidgetSync.update(server: server, home: $0) },
            cache: ModuleHomeCache.shared.slot(for: server)))
    }

    var body: some View {
        content
            .hxLoadSwap(viewModel.state.phase)
            .hxNavigationTitle("Goals")
            .background(Color.hxCanvas.ignoresSafeArea())
            .toolbar {
                if viewModel.offersNewGoal {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: onNewGoal) { Image(systemName: "plus") }
                            .accessibilityLabel(Text(verbatim: "New goal"))
                    }
                }
            }
            // Every appear refreshes, so check-ins made in a goal show on the way back.
            .task {
                // The Goals widget shows the same day, so hand it what the server just answered.
                // Goals kept from an earlier read (this one failed or was cancelled) stay off it.
                if await viewModel.load(), case .loaded(let home) = viewModel.state {
                    AtlasWidgetGoalsStore().save(AtlasWidgetGoals(server: server, home: home))
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            HXModuleHomePlaceholder(name: "Goals")
        case .unavailable:
            ContentUnavailableView {
                Label { Text(verbatim: "No goals on this server") } icon: { Image(systemName: "flag.checkered") }
            } description: {
                Text(verbatim: "This server doesn't serve goals. It needs the goals API from your hermes-webui fork.")
            }
        case .failed(let message):
            HXFailedView(title: "Couldn't load goals", message: message) {
                Task { await viewModel.load() }
            }
        case .loaded(let home):
            ScrollView {
                VStack(alignment: .leading, spacing: HXSpace.lg) {
                    if viewModel.refreshFailed {
                        HXFailedView(title: "Couldn't refresh goals", style: .inline) {
                            Task { await viewModel.load() }
                        }
                    }
                    if let error = viewModel.error {
                        Text(verbatim: error)
                            .font(AppFont.caption())
                            .foregroundStyle(Color.hxDanger)
                    }
                    if home.goals.isEmpty && home.errors.isEmpty {
                        emptyState
                    } else {
                        streakLine(home.streak)
                        activeSection(home)
                    }
                    if !home.finished.isEmpty { GoalsFinishedShelf(goals: home.finished) }
                    if !home.agentGoals.isEmpty { agentRow(home.agentGoals) }
                }
                .padding(HXSpace.lg)
                .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
            }
            .refreshable { await viewModel.load() }
            .safeAreaInset(edge: .bottom, spacing: 0) { followUps(home) }
            .hxSensoryFeedback(.success, trigger: viewModel.landedCheckIns)
            .sheet(isPresented: $showsAgentGoals) { GoalsAgentList(goals: home.agentGoals) }
        }
    }

    /// No open goals yet: what Goals is for, and New goal.
    private var emptyState: some View {
        ContentUnavailableView {
            Label { Text(verbatim: "No goals yet") } icon: { Image(systemName: "flag.checkered") }
        } description: {
            Text(verbatim: "Tell Atlas what you're working toward. It sets up the weekly commitments you check in here.")
        } actions: {
            Button(action: onNewGoal) { Text(verbatim: "New goal") }
        }
    }

    /// The show-up streak with Prep's reward flame (DESIGN.md § Reward gold), above the goals.
    private func streakLine(_ streak: GoalStreak) -> some View {
        Label {
            Text(verbatim: GoalsCopy.streakLine(streak))
        } icon: {
            Image(systemName: "flame").foregroundStyle(HermexPaper.opener.glow)
        }
        .font(AppFont.caption())
        .foregroundStyle(Color.hxTextPrimary)
        .padding(.horizontal, HXSpace.xs)
    }

    private func activeSection(_ home: GoalsHome) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.md) {
            ForEach(home.goals) { goal in
                goalRow(goal, home: home)
            }
            if !home.errors.isEmpty {
                SectionCard(rows: true) {
                    VStack(spacing: 0) {
                        ForEach(Array(home.errors.enumerated()), id: \.element.id) { offset, error in
                            if offset > 0 { PrepRowDivider() }
                            HXRow(title: error.slug, subtitle: "Can't read this goal — fix in chat")
                        }
                    }
                }
            }
        }
    }

    /// A goal's card, which opens the goal, with a line under it when the goal asks to be opened.
    private func goalRow(_ goal: GoalSummary, home: GoalsHome) -> some View {
        let checkIn = GoalHeroCheckIn(slug: goal.slug, home: home, model: viewModel)
        let open = { [server] in
            // The goal's screen wears its paper while its detail loads.
            GoalDetailSeed.offer(goal, server: server)
            onOpen(.goal(goal.slug))
        }
        // Not a NavigationLink: its label would swallow the dots' taps and hide them from
        // VoiceOver. The card opens on a tap anywhere else; VoiceOver reads it as one button
        // whose actions are the check-ins.
        return VStack(alignment: .leading, spacing: HXSpace.sm) {
            GoalHeroCard(goal: goal, isCompact: true, today: home.today, checkIn: checkIn)
                .zoomSource(for: .goal(goal.slug), cornerRadius: HXRadius.xl)
            // What the goal is waiting on sits right under its card, as every module home's
            // Needs you card does (DESIGN.md § Module home).
            if goal.finishDue {
                needsYou(title: "Did you finish?", line: "Open \(goal.title) to close it.", open: open)
            } else if !goal.flags.escalations.isEmpty {
                needsYou(title: "Needs attention", line: "Open \(goal.title) to check in.", open: open)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text(verbatim: "Opens the goal"))
        .accessibilityAction(.default, open)
        .accessibilityActions {
            ForEach(checkIn.actions(for: goal)) { action in
                Button(action.label, action: action.run)
            }
        }
    }

    private func needsYou(title: String, line: String, open: @escaping () -> Void) -> some View {
        HXNeedsYouCard(title: title) {
            Text(verbatim: line)
                .font(AppFont.subheadline())
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: open) {
                Text(verbatim: "Open the goal").frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(ChatDecisionButtonStyle(emphasis: .primary))
            .padding(.top, 4)
        }
    }

    /// Add note and Undo after a + on a card, floating over the bottom so no card moves: one at a time,
    /// since only the latest +1 is offered.
    private func followUps(_ home: GoalsHome) -> some View {
        VStack(spacing: 0) {
            ForEach(home.goals) { goal in
                ForEach(goal.week.commitments.filter(\.isItem)) { row in
                    GoalItemFollowUp(
                        label: "\(GoalsCopy.shortName(row.action)) counted",
                        isPending: viewModel.isPending(goal.slug, .commitment(row.id)),
                        recentDate: viewModel.recentItemDate(slug: goal.slug, commitment: row.id),
                        actions: viewModel.itemActions(slug: goal.slug, commitment: row.id)
                    )
                }
            }
        }
        .padding(.horizontal, HXSpace.lg)
        .padding(.bottom, HXSpace.sm)
        .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
    }

    /// Atlas's own goals live in chat; Goals home keeps them to one quiet row that lists them.
    private func agentRow(_ goals: [AgentGoalSummary]) -> some View {
        Button { showsAgentGoals = true } label: {
            HStack(spacing: HXSpace.sm) {
                Text(verbatim: GoalsCopy.agentGoalsLine(goals.count))
                    .font(AppFont.caption())
                    .foregroundStyle(Color.hxTextSecondary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(AppFont.caption(weight: .semibold))
                    .foregroundStyle(Color.hxTextSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, HXSpace.xs)
            .frame(minHeight: HXSpace.rowCompact)
            .contentShape(Rectangle())
        }
        .buttonStyle(.chatTactile(.card))
        .accessibilityHint(Text(verbatim: "Lists them"))
    }
}

/// The goals Atlas works on for itself, with their status: read-only, since they live in chat.
private struct GoalsAgentList: View {
    let goals: [AgentGoalSummary]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HXList {
                ForEach(goals) { goal in
                    LabeledContent {
                        Text(verbatim: goal.status.capitalized)
                    } label: {
                        Text(verbatim: goal.title)
                    }
                }
            }
            .hxNavigationTitle("Atlas's projects")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: "Done") }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Goals copy and small derivations shared by Goals home and goal detail.
enum GoalsCopy {
    /// New goal's chat draft: he types the wish after it and sends. Naming the skill makes
    /// Atlas load it rather than guess from the wording.
    static let newGoalDraft = "New goal (goal-interview skill): "

    /// Goals home's one row for Atlas's own goals.
    static func agentGoalsLine(_ count: Int) -> String {
        "Atlas's projects · \(count)"
    }

    static func streakTitle(_ days: Int) -> String {
        days == 1 ? "1-day show-up streak" : "\(days)-day show-up streak"
    }

    /// "12-day show-up streak", with "show up today to keep it" while it's at risk; an invitation at zero.
    static func streakLine(_ streak: GoalStreak) -> String {
        guard streak.days > 0 else { return "Show up today to start a streak" }
        return streak.atRisk ? "\(streakTitle(streak.days)) · show up today to keep it" : streakTitle(streak.days)
    }

    /// A commitment's short name: the last word of its action before any parenthesis
    /// ("Nightly stretch (knee hugs…)" → "Stretch", "Saturday taper run (~12 mi)" → "Run").
    static func shortName(_ action: String) -> String {
        let head = action.split(separator: "(").first.map(String.init) ?? action
        let word = head.split(separator: " ").last.map(String.init) ?? head
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    /// An action without its parenthetical: "Nightly stretch (knee hugs…)" → "Nightly stretch".
    static func shortTitle(_ action: String) -> String {
        (action.split(separator: "(").first.map(String.init) ?? action).trimmingCharacters(in: .whitespaces)
    }

    /// "today", "tomorrow", "in 6 days", "yesterday", "3 days ago", from ISO days.
    static func relativeDay(_ day: String, today: String) -> String {
        guard let n = GoalCalendar.days(from: today, to: day) else { return day }
        switch n {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        case let n where n > 1: return "in \(n) days"
        default: return "\(-n) days ago"
        }
    }
}
