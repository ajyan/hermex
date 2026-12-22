#if DEBUG
import SwiftData
import SwiftUI

/// Screens and sheets that normally take a few taps to reach, opened directly by
/// `HERMEX_DEV_OPEN=screen:<name>` for a visual pass. Every save here goes nowhere.
struct DevScreenGallery: View {
    let name: String
    let server: URL
    @Bindable var authManager: AuthManager
    let sessions: SessionListViewModel
    let ask: (String) -> Void

    private var client: APIClient { APIClient(baseURL: server) }
    private var onAPIError: (Error) -> Void { { _ in } }

    /// Sheets are shown over a plain canvas, as the app shows them.
    @State private var showsSheet = true

    var body: some View {
        if let page {
            page
        } else {
            Color.hxCanvas.ignoresSafeArea()
                .sheet(isPresented: $showsSheet) { sheet }
        }
    }

    private var page: AnyView? {
        switch name {
        case "skills": AnyView(SkillsView(server: server, onAPIError: onAPIError))
        case "memory": AnyView(MemoryView(server: server, onAPIError: onAPIError))
        case "usage": AnyView(InsightsView(server: server, onAPIError: onAPIError))
        case "archived": AnyView(ArchivedSessionsView(server: server, onAPIError: onAPIError))
        case "activity": AnyView(ActivityView(server: server))
        case "providers": AnyView(ProvidersView(server: server))
        case "headers": AnyView(CustomHeadersSettingsView(authManager: authManager))
        case "bots": AnyView(BotsInboxView(server: server, pendingDestination: .constant(nil)))
        case "bot-connection": AnyView(BotConnectionView(server: server) {})
        case "quick-replies": AnyView(BotQuickRepliesEditorView())
        default: nil
        }
    }

    @ViewBuilder
    private var sheet: some View {
        switch name {
        case "task": CronJobEditorSheet(title: "New Task", server: server, draft: CronJobEditorDraft(), saveTitle: "Create",
                                        isSaving: false, errorMessage: nil) { _ in false }
        case "model": DefaultModelPickerView(server: server, currentDefaultModel: nil) { _ in }
        case "profile": DefaultProfilePickerView(server: server, currentDefaultProfileName: nil) { _ in }
        case "new-profile": CreateProfileSheet(server: server) { _ in }
        case "workspaces": WorkspaceManagerView(server: server) {}
        case "workspace": ComposerWorkspacePickerSheet(
            workspaceRoots: [], selectedWorkspacePath: "~/Code/example", suggestions: ["~/Code/example", "~/Code/another"],
            managementServer: server, onLoadSuggestions: { _ in }, onSelect: { _ in })
        case "server": AddServerView(authManager: authManager)
        case "rename": SessionRenameSheet(initialTitle: "Weekend plans", isSaving: false, onCancel: {}, onSave: { _ in })
        case "project": ProjectCreationSheet(existingProjectCount: 2, isSaving: false, onCancel: {}, onSave: { _, _ in })
        case "job": JobAddSheet(model: JobPipelineModel(client: APIClientJobPipelineAdapter(apiClient: client)))
        case "memory-edit": MemoryEditSheet(section: .user, initialContent: "Prefers short answers.", isSaving: false,
                                            errorMessage: nil) { _ in false }
        case "person-log": BrainPersonLogSheet(name: "Sam") { _ in }
        case "person-facts": BrainPersonFactsSheet(name: "Sam", facts: BrainPersonFacts(
            relationship: "Friend from school", relationshipType: "friend", birthday: "1990-05-02")) { _ in }
        case "plan-week": MealsPlanSheet(server: server, onAPIError: onAPIError, ask: ask)
        case "recipe-link": MealsAddLinkSheet(model: MealsLinkModel(client: APIClientMealsScreenAdapter(apiClient: client),
                                                                    onAPIError: onAPIError)) { _ in }
        case "week-note": WeekEditorSheet(title: "A note to you, a year from now", placeholder: "It opens on this week next year",
                                          serif: true, palette: .section, initial: "") { _ in }
        case "calendar": DeckCalendarView(viewModel: DailyDeckViewModel(server: server), weeks: nil) { _, _ in }
        case "sleep": SleepView(viewModel: SleepViewModel(today: .now) { [client] in
            try await APIClientBodyAdapter(apiClient: client).sleepHistory()
        })
        case "goal-submit": GoalSubmissionSheet(goalDraft: .constant(""), isSubmitting: false) { _ in }
        case "archive": ArchiveReviewSheet(viewModel: sessions) { _ in }
        default: Text(verbatim: "No screen named \(name)")
        }
    }
}
#endif
