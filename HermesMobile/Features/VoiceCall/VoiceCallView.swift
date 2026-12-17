import AVFoundation
import AVKit
import SwiftUI

/// Debug builds append call events to Documents/voice-call.log for on-device diagnosis.
/// Each line carries the wall time, seconds since the call began, and the audio route.
/// Lines name events and lengths, never what was heard or said (`size`), and the file keeps
/// only its newest `maximumBytes`.
enum VoiceCallDiagnostics {
    static let maximumBytes = 256 * 1024

    #if DEBUG
    private static let queue = DispatchQueue(label: "voice-call.log", qos: .utility)
    nonisolated(unsafe) private static var callStart = ProcessInfo.processInfo.systemUptime
    #endif

    /// Starts a call's section of the log; later lines are timed from here.
    @MainActor static func beginCall() {
        #if DEBUG
        callStart = ProcessInfo.processInfo.systemUptime
        let device = UIDevice.current
        write("===== call begin: \(device.model) iOS \(device.systemVersion)")
        #endif
    }

    static func write(_ line: String) {
        #if DEBUG
        let elapsed = ProcessInfo.processInfo.systemUptime - callStart
        let date = Date()
        queue.async {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("voice-call.log")
            let route = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue)
                .joined(separator: ",")
            let stamp = date.formatted(.iso8601.time(includingFractionalSeconds: true))
            let data = Data(String(format: "%@ +%7.3f [%@] %@\n", stamp, elapsed, route, line).utf8)
            append(data, to: url)
        }
        #endif
    }

    /// How a log line names speech: its length, not its words.
    static func size(_ text: (some StringProtocol)?) -> String {
        "\(text?.count ?? 0) chars"
    }

    /// Appends `data` to the log at `url`. Once the file would pass `limit`, it keeps only its
    /// newest half before appending, so a long-running debug build never grows it without bound.
    static func append(_ data: Data, to url: URL, limit: Int = maximumBytes) {
        guard let handle = try? FileHandle(forUpdating: url) else {
            try? data.write(to: url)
            return
        }
        defer { try? handle.close() }
        let size = Int((try? handle.seekToEnd()) ?? 0)
        if size + data.count > limit {
            let keep = min(size, limit / 2)
            try? handle.seek(toOffset: UInt64(size - keep))
            let tail = (try? handle.readToEnd()) ?? Data()
            try? handle.truncate(atOffset: 0)
            try? handle.write(contentsOf: tail)
        }
        try? handle.write(contentsOf: data)
    }
}

/// How the next automatic call starts. `ContentView` marks a call that a link from
/// another app asked for (`hermes-agent://new-call`), which must wait for Start call;
/// the chat that opens the call takes the mark once.
@MainActor
enum VoiceCallLaunch {
    private static var nextWaitsForTap = false

    static func request(waitsForTap: Bool) {
        nextWaitsForTap = waitsForTap
    }

    static func takeWaitsForTap() -> Bool {
        defer { nextWaitsForTap = false }
        return nextWaitsForTap
    }
}

/// When a call on screen may open the microphone: never while App Lock covers the app,
/// and for a call another app's link asked for, only after Start call.
struct VoiceCallStartGate: Equatable {
    var isAppLocked: Bool
    var waitsForTap: Bool
    var tapped: Bool

    var mayStart: Bool { !isAppLocked && (!waitsForTap || tapped) }
}

/// Holds an iPhone in portrait while a call is on screen: the call is laid out for a phone held
/// upright. `PushAppDelegate` reads it for the app's supported orientations.
@MainActor
enum VoiceCallOrientationLock {
    private(set) static var isLocked = false

    static func set(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
            if locked, scene.traitCollection.userInterfaceIdiom == .phone {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
            }
        }
    }
}

/// What a call needs from the chat's stream, read from `ChatViewModel`.
struct VoiceCallChatSnapshot: Equatable {
    var streamingText: String?
    var isStreaming: Bool
    var approval: ApprovalPromptState?
    var isReconnecting: Bool
    var currentTool: String?
    /// The running tool call in plain words, for the call screen.
    var toolActivity: VoiceCallToolActivity?

    @MainActor
    static func of(_ chat: ChatViewModel) -> VoiceCallChatSnapshot {
        make(
            messages: chat.messages,
            activeStreamID: chat.activeStreamID,
            recovery: chat.activeStreamRecoveryState,
            approval: chat.approvalPrompt,
            liveToolCalls: chat.liveToolCalls
        )
    }

    /// The reply is everything Atlas said after the latest user turn, joined in
    /// order. No message IDs: they change when a run finishes, and a reply split
    /// around tool calls spans several messages.
    static func make(
        messages: [ChatMessage],
        activeStreamID: String?,
        recovery: ActiveStreamRecoveryState,
        approval: ApprovalPromptState?,
        liveToolCalls: [ToolCall]
    ) -> VoiceCallChatSnapshot {
        let replyStart = (messages.lastIndex { $0.role == "user" }).map { $0 + 1 } ?? messages.endIndex
        let parts = messages[replyStart...]
            .filter { $0.role == "assistant" }
            .compactMap(\.content)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let runningTool = liveToolCalls.last(where: { !$0.isCompleted })
        return VoiceCallChatSnapshot(
            streamingText: parts.isEmpty ? nil : parts.joined(separator: "\n"),
            isStreaming: activeStreamID != nil,
            approval: approval,
            isReconnecting: recovery == .reconnecting || recovery == .waitingForNetwork,
            currentTool: runningTool?.name,
            toolActivity: runningTool.map(VoiceCallToolActivity.of)
        )
    }

    /// The memories a run has used so far: the server's `context_sources` first, then what
    /// finished tool calls read. Kept out of `make`, which runs on every streamed token; the call
    /// screen reads it only when the run's sources or tool calls change.
    static func sources(context: [ContextSourcesStreamEvent.Source], toolCalls: [ToolCall]) -> [VoiceCallSource] {
        VoiceCallSources.merged(VoiceCallSources.from(context: context), VoiceCallSources.from(toolCalls: toolCalls))
    }
}

/// The parts of the chat's stream the call screen draws, kept apart from the chat so a
/// streamed token re-renders only the views that show the reply. Each value changes only
/// when it differs, since an `@Observable` set notifies even when equal.
@MainActor @Observable
final class VoiceCallReplyFeed {
    /// Everything Atlas said after the latest user turn (`VoiceCallChatSnapshot.streamingText`).
    private(set) var reply: String?
    private(set) var toolActivity: VoiceCallToolActivity?

    func update(_ snapshot: VoiceCallChatSnapshot) {
        if reply != snapshot.streamingText { reply = snapshot.streamingText }
        if toolActivity != snapshot.toolActivity { toolActivity = snapshot.toolActivity }
    }

    /// The reply as it would be spoken (no markdown).
    var caption: String? {
        guard let reply else { return nil }
        let sentences = SpeechTextShaper.sentences(in: reply, final: true)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }
}

/// Reads the chat's stream for the call: it re-renders on every streamed token, so the call
/// screen doesn't. Builds the snapshot once per change and hands it to the controller and the feed.
private struct VoiceCallChatFeed: View {
    let chat: ChatViewModel
    let controller: VoiceCallController?
    let feed: VoiceCallReplyFeed

    var body: some View {
        Color.clear
            .onChange(of: VoiceCallChatSnapshot.of(chat), initial: true) { _, snapshot in
                feed.update(snapshot)
                controller?.chatDidUpdate(
                    streamingText: snapshot.streamingText,
                    isStreaming: snapshot.isStreaming,
                    approval: snapshot.approval,
                    isReconnecting: snapshot.isReconnecting,
                    currentTool: snapshot.currentTool,
                    toolLine: snapshot.toolActivity?.spokenLine
                )
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// What a finished call hands back to whoever opened it.
struct VoiceCallSummary: Equatable {
    /// Milliseconds each turn waited for its first reply text. A turn that never
    /// got reply text records no sample.
    let turnMS: [Int]
}

/// The full-screen call with Atlas on one chat. It owns the call controller and
/// feeds it the chat's stream state; closing it leaves the chat on screen.
struct VoiceCallView: View {
    let chat: ChatViewModel
    /// The chat's server, for the Brain pages a memory chip opens.
    let server: URL
    let onAPIError: (Error) -> Void
    let openingTurn: String?
    /// Shows Start call instead of opening the microphone by itself.
    let waitsForTap: Bool
    /// The turn times so far, each time a turn is timed (a voice mock saves them as it goes).
    let onTurnTimed: (([Int]) -> Void)?
    let onDismiss: (VoiceCallSummary) -> Void

    @State private var controller: VoiceCallController?
    @State private var startMessage: String?
    /// Turn times from calls before a reconnect; the summary covers every call on this screen.
    @State private var earlierTurnMS: [Int] = []
    /// The opening turn goes out on the first call only, never again after a reconnect.
    @State private var openingTurnSent = false
    /// The close paths overlap (a Close button, then its sheet's dismissal); report once.
    @State private var didReport = false
    @State private var levels = VoiceCallAudioLevels()
    /// When the call first got past connecting, for the call timer and the connect haptic.
    @State private var connectedAt: Date?
    @AppStorage(VoiceCallSettings.usesServerVoiceKey) private var usesServerVoice = false
    /// The cloud's slot in screen coordinates; the full-screen starfield is centered on it.
    @State private var orbSlot: CGRect = .zero
    /// Whether the user has spoken yet and this turn's memories, for the starfield.
    @State private var scene = VoiceCallSceneTracker()
    /// The memories open in a sheet over the call, if any.
    @State private var sourcesSheet: VoiceCallSourcesSheet.Request?
    /// The latest turn and its reply as text, swiped up from the subtitles.
    @State private var showsReply = false
    /// The reply and running tool, fed by `VoiceCallChatFeed`.
    @State private var feed = VoiceCallReplyFeed()
    /// Start call was tapped on a call that waits for it.
    @State private var isStartApproved = false
    /// End was tapped on this call, so its ending is a hang-up even before it connected.
    @State private var userHungUp = false
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(chat: ChatViewModel, server: URL, onAPIError: @escaping (Error) -> Void, openingTurn: String? = nil,
         waitsForTap: Bool = false, onTurnTimed: (([Int]) -> Void)? = nil,
         onDismiss: @escaping (VoiceCallSummary) -> Void) {
        self.chat = chat
        self.server = server
        self.onAPIError = onAPIError
        self.openingTurn = openingTurn
        self.waitsForTap = waitsForTap
        self.onTurnTimed = onTurnTimed
        self.onDismiss = onDismiss
    }

    private var turnMS: [Int] { earlierTurnMS + (controller?.turnLatenciesMS ?? []) }

    /// Closes the screen, reporting how long each turn took to answer.
    private func onClose() {
        guard !didReport else { return }
        didReport = true
        // A call still saying why it ended hangs up now.
        controller?.end()
        onDismiss(VoiceCallSummary(turnMS: turnMS))
    }

    /// Starts a fresh call on the same chat, after a failure or a start that didn't connect.
    private func startOver() {
        controller?.end()
        earlierTurnMS = turnMS
        controller = nil
        connectedAt = nil
        userHungUp = false
        Task { await startCall() }
    }

    var body: some View {
        presentations(callHaptics(callEvents(screen)))
    }

    /// The call's lifetime in the hand, each as the call reports it: connecting, hanging up
    /// or dropping, and mute (from this screen or the system's call controls). Its own layer
    /// so `presentations` stays inside the compiler's type-checking budget.
    private func callHaptics(_ content: some View) -> some View {
        let isConnected = connectedAt != nil
        let isMuted: Bool? = controller?.isMuted
        return content
            .hxSensoryFeedback(.success, trigger: isConnected) { _, connected in connected }
            .hxSensoryFeedback(trigger: isEnded) { _, ended in endFeedback(ended: ended) }
            .hxSensoryFeedback(trigger: isMuted) { old, new in muteFeedback(from: old, to: new) }
    }

    /// A hang-up lands as an impact; a call that dropped, failed to start, or ended before it
    /// ever connected lands as an error, unless the user was the one who ended it.
    private func endFeedback(ended: Bool) -> SensoryFeedback? {
        guard ended else { return nil }
        return VoiceCallEndFeedback.isError(
            everConnected: connectedAt != nil,
            failed: controller?.failure != nil || controller?.startError != nil,
            userHungUp: userHungUp
        ) ? .error : .impact(weight: .medium)
    }

    /// A call starting over swaps the controller, which is not a mute.
    private func muteFeedback(from old: Bool?, to new: Bool?) -> SensoryFeedback? {
        old != nil && new != nil ? .selection : nil
    }

    private var screen: some View {
        ZStack {
            background
            VoiceCallChatFeed(chat: chat, controller: controller, feed: feed)

            VStack(spacing: 0) {
                header
                Spacer(minLength: 12)
                orb
                Spacer(minLength: 12)
                controls
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 16)

            ApprovalRequestPresentation(
                prompt: chat.approvalPrompt,
                isResponding: chat.isRespondingToApproval,
                errorMessage: chat.approvalErrorMessage,
                onChoice: { choice in
                    controller?.approvalAnsweredOnScreen()
                    Task { _ = await chat.respondToApproval(choice) }
                },
                onSkipAll: {
                    controller?.approvalAnsweredOnScreen()
                    Task { _ = await chat.skipApprovalsForCurrentSession() }
                }
            )
        }
        // A call is an immersive, dark surface in either appearance, like the Phone app.
        .preferredColorScheme(.dark)
    }

    /// Feeds the controller the chat's state and follows the call's lifetime.
    private func callEvents(_ content: some View) -> some View {
        content
            // Held while App Lock covers the app, and until Start call when the call waits for it.
            .task(id: startGate) {
                guard startGate.mayStart else { return }
                await startCall()
            }
            .onAppear { VoiceCallOrientationLock.set(true) }
            .onChange(of: controller?.turnLatenciesMS ?? []) { _, _ in onTurnTimed?(turnMS) }
            // However the screen goes away, its system call goes with it; a call left
            // live blocks the next one from connecting.
            .onDisappear {
                VoiceCallOrientationLock.set(false)
                guard let controller, !controller.isFinished else { return }
                VoiceCallDiagnostics.write("call screen closed without hanging up; ending the call")
                controller.end()
            }
            .onChange(of: chat.liveToolCalls) { _, _ in absorbSources() }
            .onChange(of: chat.liveContextSources) { _, _ in absorbSources() }
            .onChange(of: controller?.partialTranscript ?? "") { _, partial in
                if !scene.heardUser, !partial.isEmpty { scene.heard(partial) }
            }
            .onChange(of: controller?.state) { old, state in
                if let old, let state { scene.stateChanged(from: old, to: state) }
                // Past connecting and not ended. A call that opens with a turn goes from
                // connecting straight to thinking, so listening alone would miss it.
                if connectedAt == nil, let state, state.isConnected {
                    connectedAt = .now
                    openingTurnSent = true
                }
            }
            // A call that ended on its own stays up to say why; one the user ended closes.
            .onChange(of: controller?.isFinished) { _, finished in
                if finished == true, controller?.startError == nil, controller?.failure == nil { onClose() }
            }
    }

    /// Feedback for each turn, and the sheet and alert a failed start shows.
    private func presentations(_ content: some View) -> some View {
        content
            .onChange(of: announcement) { _, announcement in
                guard let announcement else { return }
                AccessibilityNotification.Announcement(announcement).post()
            }
            .hxSensoryFeedback(trigger: controller?.lastSentTurn) { _, sent in
                sent == nil ? nil : .impact(weight: .light)
            }
            // Cutting Atlas off answers in the hand at once.
            .hxSensoryFeedback(trigger: controller?.interruptions ?? 0) { old, new in
                new > old ? .impact(weight: .light) : nil
            }
            .sheet(isPresented: permissionSheetBinding, onDismiss: { onClose() }) {
                permissionSheet
            }
            .sheet(item: $sourcesSheet) { request in
                VoiceCallSourcesSheet(request: request, server: server, onAPIError: onAPIError)
            }
            .sheet(isPresented: $showsReply) { replySheet }
            .alert(
                startMessage ?? "",
                isPresented: Binding(get: { startMessage != nil }, set: { if !$0 { startMessage = nil } })
            ) {
                Button("Try again") { startOver() }
                Button("Back to chat", role: .cancel) { onClose() }
            }
    }

    private var startGate: VoiceCallStartGate {
        VoiceCallStartGate(isAppLocked: AppLock.shared.isLocked, waitsForTap: waitsForTap, tapped: isStartApproved)
    }

    /// Before Start call, on a call another app's link asked for.
    private var awaitsStartTap: Bool { controller == nil && waitsForTap && !isStartApproved }

    /// Adds what the running reply has drawn on to this turn's memories.
    private func absorbSources() {
        let found = VoiceCallChatSnapshot.sources(context: chat.liveContextSources, toolCalls: chat.liveToolCalls)
        scene.absorb(found, isStreaming: chat.activeStreamID != nil)
    }

    private func startCall() async {
        guard controller == nil else { return }
        guard !chat.isViewingCachedData else {
            startMessage = String(localized: "Reconnect to the server to send a message.")
            return
        }
        VoiceCallDiagnostics.beginCall()
        let controller = VoiceCallController(
            listener: AppleSpeechListener(
                levels: levels,
                vocabulary: { [client = chat.client] in await client.voiceVocabulary() },
                log: VoiceCallDiagnostics.write
            ),
            speaker: makeSpeaker(),
            chat: chat,
            bridge: CallSystemBridge(),
            openingTurn: openingTurnSent ? nil : openingTurn,
            log: VoiceCallDiagnostics.write
        )
        self.controller = controller
        await controller.start()
        switch controller.startError {
        case .recognitionUnavailable(let language):
            let name = Locale.current.localizedString(forIdentifier: language) ?? language
            startMessage = String(localized: "On-device speech recognition for \(name) isn't installed.")
        case .callDidNotConnect:
            startMessage = String(localized: "The call couldn't connect. Try again.")
        case .permissionDenied, nil:
            break
        }
    }

    private func makeSpeaker() -> SpeechSpeaking {
        let apple = AppleSpeechSpeaker(levels: levels, log: VoiceCallDiagnostics.write)
        guard usesServerVoice else { return apple }
        VoiceCallDiagnostics.write("speaker: server voice (openai engine)")
        let client = chat.client
        return ServerSpeechSpeaker(
            synthesize: { text in try await client.synthesizeSpeech(text: text, voice: nil, engine: .openai) },
            fallback: apple,
            levels: levels,
            log: VoiceCallDiagnostics.write
        )
    }

    // MARK: - Pieces

    private var state: VoiceCallState { controller?.state ?? .idle }

    private var scenePhase: VoiceCallScenePhase {
        .base(state: state, heardUser: scene.heardUser, sourceCount: scene.sources.count)
    }

    /// The canvas under the starfield, which says whose turn it is and what Atlas drew on.
    private var background: some View {
        ZStack {
            Color.hxCanvas
            VoiceCallStarfield(
                levels: levels,
                phase: scenePhase,
                sources: scene.sources,
                focus: orbSlot,
                interruptions: controller?.interruptions ?? 0,
                replyStarts: scene.replyStarts,
                dimmed: state == .reconnecting || (controller?.isMuted == true && state == .listening)
            )
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text(verbatim: CallSystemBridge.handle)
                .font(AppFont.headline(weight: .medium))
                .foregroundStyle(Color.hxTextPrimary)
            // The line keeps its height before the call connects, so the cloud never shifts.
            Group {
                if let connectedAt, !isEnded {
                    Text(timerInterval: connectedAt...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                } else {
                    Text(verbatim: " ").accessibilityHidden(true)
                }
            }
            .font(AppFont.footnote())
            .foregroundStyle(Color.hxTextSecondary)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .combine)
    }

    /// The cloud doubles as the one-tap shortcut: send now, take a turn back, or cut Atlas off.
    /// Under it, whose turn it is.
    private var orb: some View {
        let action = controller?.tapAction
        return VStack(spacing: 16) {
            ZStack {
                Button {
                    controller?.performTapAction()
                } label: {
                    // The starfield itself is drawn full screen behind everything, centered here.
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 380, maxHeight: 380)
                        .contentShape(Circle().scale(0.7))
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { orbSlot = $0 }
                }
                .buttonStyle(.plain)
                .disabled(action == nil)
                .accessibilityLabel(tapHint ?? "")
                .accessibilityHidden(action == nil)
            }

            VoiceCallStatus(word: stateWord, activity: toolActivity, sources: shownSources, hint: tapHint) { opened in
                sourcesSheet = VoiceCallSourcesSheet.Request(sources: shownSources, opened: opened)
            }
            captions
        }
    }

    /// The memories Atlas has found, as chips: while it thinks (between tool calls) and while it speaks.
    private var shownSources: [VoiceCallSource] {
        state == .speaking || state == .thinking ? scene.sources : []
    }

    private var tapHint: String? {
        switch controller?.tapAction {
        case .send: String(localized: "Tap to send")
        case .interrupt: String(localized: "Tap to interrupt")
        case .cancel: String(localized: "Tap to cancel")
        case nil: nil
        }
    }

    /// What Atlas is running while it works on a reply; otherwise a lookup it sent off and is still waiting on.
    private var toolActivity: VoiceCallToolActivity? {
        if controller?.currentTool != nil, state == .thinking || state == .speaking, let running = feed.toolActivity {
            return running
        }
        return controller?.digPending == true ? .digging : nil
    }

    private var captions: some View {
        VoiceCallCaptionsPanel(feed: feed, controller: controller, state: state) { showsReply = true }
    }

    private var replySheet: some View {
        VoiceCallReplySheet(feed: feed, controller: controller) { showsReply = false }
    }

    @ViewBuilder
    private var controls: some View {
        if let failure = controller?.failure {
            VoiceCallFailurePanel(
                reason: Self.reason(for: failure),
                onReconnect: startOver,
                onBack: onClose
            )
        } else if awaitsStartTap {
            VoiceCallFailurePanel(
                reason: String(localized: "Another app opened this call. The microphone stays off until you start it."),
                primaryTitle: "Start call",
                onReconnect: { isStartApproved = true },
                onBack: onClose
            )
        } else {
            callControls
        }
    }

    private var callControls: some View {
        let isMuted = controller?.isMuted ?? false
        return HStack(alignment: .top) {
            CallControl(title: "Audio") {
                CallAudioRoutePicker()
            }

            Spacer()

            CallControl(title: isMuted ? "Unmute" : "Mute", isOn: isMuted, action: {
                controller?.setMuted(!isMuted)
            }) {
                Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }

            Spacer()

            CallControl(title: "End", tint: .hxDanger, action: {
                userHungUp = true
                if let controller { controller.end() } else { onClose() }
            }) {
                Image(systemName: "phone.down.fill")
            }
        }
        .padding(.horizontal, 8)
    }

    private var isEnded: Bool {
        if case .ended = state { return true }
        return false
    }

    /// Whose turn it is, in one word under the cloud.
    private var stateWord: String {
        switch state {
        case .idle where awaitsStartTap: String(localized: "Ready to call")
        case .idle, .connecting: String(localized: "Connecting")
        case .listening: controller?.isMuted == true ? String(localized: "Muted") : String(localized: "Listening")
        case .thinking: String(localized: "Thinking")
        case .speaking: String(localized: "Speaking")
        case .awaitingApproval: String(localized: "Waiting for your approval")
        case .reconnecting: String(localized: "Reconnecting")
        case .ended: controller?.failure == nil ? String(localized: "Call ended") : String(localized: "Call dropped")
        }
    }

    /// What VoiceOver says as the turn changes: the state word, and why a call dropped.
    private var announcement: String? {
        guard controller != nil else { return nil }
        if let failure = controller?.failure {
            return stateWord + ". " + Self.reason(for: failure)
        }
        if state == .speaking, let found = scene.foundAnnouncement {
            return stateWord + ". " + found
        }
        return stateWord
    }

    static func reason(for failure: VoiceCallFailure) -> String {
        switch failure {
        case .connectionLost: String(localized: "Lost the connection to Atlas.")
        case .microphoneStopped: String(localized: "The microphone stopped working.")
        }
    }

    private var permissionSheetBinding: Binding<Bool> {
        Binding(
            get: { controller?.startError == .permissionDenied },
            set: { _ in }
        )
    }

    private var permissionSheet: some View {
        VStack(spacing: 20) {
            Image(systemName: "mic.slash")
                .font(AppFont.display(style: .largeTitle, weight: .regular))
                .foregroundStyle(Color.hxWarning)
                .accessibilityHidden(true)
            Text("Atlas needs the microphone and speech recognition for calls")
                .font(AppFont.headline())
                .multilineTextAlignment(.center)
            Button("Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.borderedProminent)
            Button("Close") { onClose() }
        }
        .padding(24)
        .presentationDetents([.medium])
    }
}

extension VoiceCallState {
    /// The call is up: past connecting and not ended.
    var isConnected: Bool {
        switch self {
        case .idle, .connecting, .ended: false
        case .listening, .thinking, .speaking, .awaitingApproval, .reconnecting: true
        }
    }
}

/// Which haptic a call's ending gets.
enum VoiceCallEndFeedback {
    /// An error unless the user hung up or a connected call ended without a failure.
    static func isError(everConnected: Bool, failed: Bool, userHungUp: Bool) -> Bool {
        if failed { return true }
        return !everConnected && !userHungUp
    }
}

/// Subtitles under the status. While Atlas speaks they re-read what it has said ten times a
/// second, which redraws only this text. A swipe up shows the turn as text. Its own view so
/// the reply's every token redraws only the subtitles.
private struct VoiceCallCaptionsPanel: View {
    let feed: VoiceCallReplyFeed
    let controller: VoiceCallController?
    let state: VoiceCallState
    let onShowReply: () -> Void

    var body: some View {
        let reply = feed.caption
        let hasTurnText = controller?.lastSentTurn != nil || reply != nil
        TimelineView(.animation(minimumInterval: 0.1, paused: state != .speaking)) { _ in
            VoiceCallCaptions(
                sent: controller?.lastSentTurn,
                live: controller?.partialTranscript ?? "",
                reply: reply,
                heard: controller?.heardReply ?? "",
                isSpeaking: state == .speaking,
                isReplying: [.thinking, .speaking, .reconnecting].contains(state)
            )
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 20).onEnded { drag in
            if drag.translation.height < -30, hasTurnText { onShowReply() }
        })
        .accessibilityAction(named: Text("Show the reply so far")) {
            if hasTurnText { onShowReply() }
        }
    }
}

/// The latest turn as text: what the user said, and Atlas's reply so far, live as it streams.
private struct VoiceCallReplySheet: View {
    let feed: VoiceCallReplyFeed
    let controller: VoiceCallController?
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let sent = controller?.lastSentTurn {
                        turnText(String(localized: "You"), sent)
                    }
                    if let reply = feed.caption {
                        turnText(CallSystemBridge.handle, reply)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .hxNavigationTitle(String(localized: "This turn"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done", action: onDone)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func turnText(_ speaker: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: speaker)
                .font(AppFont.caption(weight: .semibold))
                .foregroundStyle(Color.hxTextSecondary)
            Text(verbatim: text)
                .font(AppFont.body())
                .foregroundStyle(Color.hxTextPrimary)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}
