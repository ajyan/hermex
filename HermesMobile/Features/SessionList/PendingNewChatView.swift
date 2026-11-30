import SwiftUI
import SwiftData

/// The composer for a chat that does not exist yet. It creates the server session on
/// appear, then swaps itself for `ChatView` without changing identity, so the first
/// message's stream is never torn down by the shell.
struct PendingNewChatView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppHaptics.isEnabledKey) private var isHapticsEnabled = true
    @AppStorage(PrimaryActionTintSettings.isEnabledKey) private var tintsPrimaryActions = false
    @AppStorage(HeaderLogoColor.storageKey) private var themeHex = HeaderLogoColor.defaultHex
    @Environment(\.colorScheme) private var colorScheme

    let server: URL
    let viewModel: SessionListViewModel
    let onAPIError: (Error) -> Void
    let onSessionCreated: (SessionSummary) -> Void
    /// The first turn went out (typed or spoken on a call).
    let onConversationStarted: () -> Void
    let initialAttachments: [SharedAttachmentImport]
    let autoStartsVoiceInput: Bool
    let profileName: String?
    let projectID: String?
    let startsCall: Bool
    /// A voice mock: the call's opening turn (the brief), its id, and what to do with its grade.
    let openingTurn: String?
    let mockID: String?
    let onMockCallProgress: ((PrepMockInFlight) -> Void)?
    let onMockCallEnded: ((MockCallEnd) -> Void)?
    let callRequest: Int
    let draftStore: ChatDraftStore
    /// True while the shell still has this chat as its root. A push over the root
    /// also fires `onDisappear`; only a replaced root abandons the draft.
    let isStillRoot: () -> Bool

    @State private var attachmentLease: ChatDraftAttachmentLease?
    @State private var createdSession: SessionSummary?
    @State private var draftMessage = ""
    @State private var draftQuotes: [ComposerQuote] = []
    @State private var didStartCreation = false
    @State private var didStartConversation = false
    @State private var didRequestComposerFocus = false
    @State private var creationErrorMessage: String?
    @FocusState private var composerIsFocused: Bool
    @Environment(\.shellHomeIsOpen) private var homeIsOpen

    init(
        initialDraft: String = "",
        initialAttachments: [SharedAttachmentImport] = [],
        autoStartsVoiceInput: Bool = false,
        profileName: String? = nil,
        projectID: String? = nil,
        startsCall: Bool = false,
        openingTurn: String? = nil,
        mockID: String? = nil,
        onMockCallProgress: ((PrepMockInFlight) -> Void)? = nil,
        onMockCallEnded: ((MockCallEnd) -> Void)? = nil,
        callRequest: Int = 0,
        server: URL,
        viewModel: SessionListViewModel,
        onAPIError: @escaping (Error) -> Void,
        onSessionCreated: @escaping (SessionSummary) -> Void = { _ in },
        onConversationStarted: @escaping () -> Void = {},
        draftStore: ChatDraftStore? = nil,
        isStillRoot: @escaping () -> Bool = { false }
    ) {
        self.server = server
        self.viewModel = viewModel
        self.onAPIError = onAPIError
        self.onSessionCreated = onSessionCreated
        self.onConversationStarted = onConversationStarted
        self.initialAttachments = initialAttachments
        self.autoStartsVoiceInput = autoStartsVoiceInput
        self.profileName = profileName
        self.projectID = projectID
        self.startsCall = startsCall
        self.openingTurn = openingTurn
        self.mockID = mockID
        self.onMockCallProgress = onMockCallProgress
        self.onMockCallEnded = onMockCallEnded
        self.callRequest = callRequest
        self.draftStore = draftStore ?? .shared
        self.isStillRoot = isStillRoot
        _draftMessage = State(initialValue: initialDraft)
    }

    var body: some View {
        Group {
            if let createdSession {
                ChatView(
                    session: createdSession,
                    server: server,
                    onAPIError: onAPIError,
                    initialDraft: draftMessage,
                    initialQuotes: draftQuotes,
                    initialAttachments: initialAttachments,
                    loadsInitialMessages: false,
                    autoStartsVoiceInput: autoStartsVoiceInput,
                    startsCall: startsCall,
                    openingTurn: openingTurn,
                    mockID: mockID,
                    onMockCallProgress: onMockCallProgress,
                    onMockCallEnded: onMockCallEnded,
                    callRequest: callRequest,
                    draftStore: draftStore,
                    restoresDraftSettings: true,
                    onConversationStarted: markConversationStarted,
                    onSessionRenamed: { sessionID, title in
                        viewModel.applyConfirmedRename(sessionID: sessionID, title: title, modelContext: modelContext)
                    }
                )
            } else {
                pendingContent
            }
        }
        .background(
            NavigationAppearanceCompletionObserver(action: requestPendingComposerFocus)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
        .task {
            await prepareNewChat(isCovered: homeIsOpen)
        }
        .onChange(of: homeIsOpen) { _, isOpen in
            guard !isOpen else { return }
            requestPendingComposerFocus()
            Task { await createSessionIfNeeded() }
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active {
                flushDraftsBestEffort()
            }
        }
        .onDisappear {
            if !isStillRoot() {
                restoreAbandonedDraftIfNeeded()
            }
            flushDraftsBestEffort()
        }
    }

    private var pendingContent: some View {
        ZStack(alignment: .bottom) {
            Color.hxCanvas
                .ignoresSafeArea()

            ChatGreeting()
            .contentShape(Rectangle())
            .onTapGesture {
                composerIsFocused = false
            }

            VStack(spacing: 10) {
                if let creationErrorMessage {
                    pendingErrorBanner(creationErrorMessage)
                }

                pendingComposer
            }
            .padding(.horizontal)
            .padding(.bottom, 12)
        }
        .hxNavigationTitle(String(localized: "New chat"))
    }

    /// Drawn like the real composer's collapsed pill while the server session is
    /// created. Send is live only after creation failed, where it retries and keeps
    /// the draft for the real composer.
    private var pendingComposer: some View {
        let canRetry = creationErrorMessage != nil && !viewModel.isCreatingSession
        let appearance = ChatComposerActionAppearance(
            isStop: false,
            isDisabled: !canRetry,
            colorScheme: colorScheme,
            tintsPrimaryActions: tintsPrimaryActions,
            themeHex: themeHex
        )
        return HStack(alignment: .center, spacing: 4) {
            TextField("Message Atlas", text: persistedDraftBinding, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...5)
                .focused($composerIsFocused)
                .padding(.leading, 16)
                .padding(.vertical, 12)
                .submitLabel(.send)
                .onSubmit {
                    if canRetry { Task { await retryCreateSession() } }
                }

            Button {
                Task { await retryCreateSession() }
            } label: {
                Group {
                    if viewModel.isCreatingSession {
                        ProgressView()
                            .tint(appearance.foreground)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.headline.weight(.bold))
                    }
                }
                .foregroundStyle(appearance.foreground)
                .frame(width: ChatComposerMetrics.actionSize, height: ChatComposerMetrics.actionSize)
                .background(appearance.background, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canRetry)
            .accessibilityLabel(canRetry ? Text("Retry") : Text("Send"))
            .accessibilityHint(canRetry ? Text("Starts the chat again and keeps your message") : Text(""))
        }
        .padding(.trailing, ChatComposerMetrics.pillInset)
        .padding(.vertical, ChatComposerMetrics.pillInset)
        .modifier(ChatComposerSurfaceStyle(isExpanded: false))
    }

    private func pendingErrorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.hxWarning)

            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.hxTextSecondary)
                .lineLimit(2)

            Spacer(minLength: 0)

            Button("Retry") {
                Task { await retryCreateSession() }
            }
            .font(.footnote.weight(.semibold))
            .disabled(viewModel.isCreatingSession)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .hxCard(cornerRadius: HXRadius.md)
    }

    private func createSessionIfNeeded() async {
        guard !didStartCreation, createdSession == nil else { return }

        didStartCreation = true
        creationErrorMessage = nil
        let session = await viewModel.createSession(
            modelContext: modelContext,
            profile: profileName,
            projectID: projectID
        )
        // A push over this root cancels the task; let the next appearance retry
        // instead of leaving creation marked as started forever.
        guard !Task.isCancelled else {
            didStartCreation = false
            return
        }
        if let lastError = viewModel.lastError {
            onAPIError(lastError)
        }

        if let session {
            let sessionKey = draftKey(for: session)
            draftStore.setDraft(draftMessage, for: draftKey)
            let movedDraft = draftStore.moveDraft(from: draftKey, to: sessionKey)
            draftMessage = movedDraft.text
            draftQuotes = movedDraft.quotes
            SessionHaptics.sessionCreated(isEnabled: isHapticsEnabled)
            onSessionCreated(session)
            createdSession = session
        } else {
            creationErrorMessage = viewModel.actionErrorMessage
                ?? viewModel.lastError?.localizedDescription
                ?? String(localized: "Could not start a new chat.")
            viewModel.clearActionError()
            didStartCreation = false
        }
    }

    private func retryCreateSession() async {
        didStartCreation = false
        creationErrorMessage = nil
        viewModel.clearActionError()
        await createSessionIfNeeded()
    }

    private var draftKey: ChatDraftKey {
        .newChat(server: server)
    }

    private func draftKey(for session: SessionSummary) -> ChatDraftKey {
        let normalizedSessionID = session.sessionId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sessionID = normalizedSessionID.flatMap { $0.isEmpty ? nil : $0 } ?? session.id
        return .session(server: server, sessionID: sessionID)
    }

    private var persistedDraftBinding: Binding<String> {
        Binding(
            get: { draftMessage },
            set: { newValue in
                draftMessage = newValue
                draftStore.setDraft(newValue, for: draftKey)
            }
        )
    }

    /// The server session is made when the chat is first uncovered, not while home (or a screen
    /// home opened) sits over it: opening the app to read the Brief leaves no empty session behind.
    /// `isCovered` is the value at the time this view was built; uncovering later arrives through
    /// `onChange(of: homeIsOpen)`.
    private func prepareNewChat(isCovered: Bool) async {
        await hydrateDraft()
        guard !Task.isCancelled, !isCovered else { return }
        await createSessionIfNeeded()
    }

    private func hydrateDraft() async {
        if attachmentLease == nil { attachmentLease = draftStore.makeAttachmentLease(key: draftKey) }
        await draftStore.markUsed(draftKey)
        let textBeforeHydration = draftMessage
        let persistedDraft = await draftStore.draft(for: draftKey)
        guard !Task.isCancelled, draftMessage == textBeforeHydration else { return }

        if textBeforeHydration.isEmpty {
            if let persistedDraft, !persistedDraft.text.isEmpty {
                draftMessage = persistedDraft.text
            }
        } else {
            draftStore.setDraft(textBeforeHydration, for: draftKey)
        }
    }

    private func flushDraftsBestEffort() {
        Task {
            try? await draftStore.flush()
        }
    }

    private func markConversationStarted() {
        didStartConversation = true
        onConversationStarted()
    }

    private func restoreAbandonedDraftIfNeeded() {
        guard let createdSession else { return }
        draftMessage = draftStore.restoreAbandonedNewChatDraft(
            from: draftKey(for: createdSession),
            to: draftKey,
            didStartConversation: didStartConversation
        )?.text ?? draftMessage
    }

    private func requestPendingComposerFocus() {
        // A new chat opened for a call goes straight to the call screen.
        // Under the open drawer the keyboard stays down; closing it asks again.
        guard !startsCall, !didRequestComposerFocus, !homeIsOpen else { return }
        didRequestComposerFocus = true

        Task { @MainActor in
            await Task.yield()
            guard createdSession == nil else { return }
            composerIsFocused = true
        }
    }
}
