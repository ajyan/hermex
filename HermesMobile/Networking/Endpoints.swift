import Foundation

enum Endpoint {
    case health
    case authStatus
    case login
    case logout
    case sessions(includeArchived: Bool = false, archivedLimit: Int? = nil)
    case sessionsSearch(query: String, content: Bool, depth: Int)
    case session(id: String, includeMessages: Bool, messageLimit: Int?, messageBefore: Int?, expandRenderable: Bool = false)
    case sessionStatus(id: String)
    case importCLISession
    case newSession
    case renameSession
    case deleteSession
    case pinSession
    case archiveSession
    case branchSession
    /// A real copy: independent messages, tool calls and usage counters, and no
    /// fork lineage. `branchSession` means "fork a child from here" (#25).
    case duplicateSession
    case compressSession
    /// Truncates the session to empty on the server, resetting the title.
    /// Destructive and irreversible: always confirm before calling it (#389).
    case clearSession
    case undoSession
    case retrySession
    case truncateSession
    case updateSession
    case moveSession
    case sessionYolo(sessionID: String?)
    case exportSession(sessionID: String, format: SessionExportFormat)
    case projects
    case createProject
    case renameProject
    case deleteProject
    case chatStart
    case telemetryTurn
    case chatStream(streamID: String, replayAfterSeq: Int? = nil)
    case chatCancel(streamID: String)
    case chatStreamStatus(streamID: String)
    /// SSE of every run in one session (fork): replays the session journal after the
    /// `Last-Event-ID` cursor, then attaches to the active run, including ones the server
    /// started by itself. The server closes it after each run's terminal event.
    case sessionEvents(sessionID: String)
    case chatSteer
    case submitGoal
    case approvalPending(sessionID: String)
    case approvalStream(sessionID: String)
    case approvalRespond
    case clarifyPending(sessionID: String)
    case clarifyStream(sessionID: String)
    case clarifyRespond
    /// Undoes one turn's filing receipt (fork-only).
    case filingUndo
    /// The agent's requests of this phone (fork-only).
    case phoneClaim
    case phoneResult
    case btw
    case background
    case backgroundStatus(sessionID: String)
    case workspaces
    case workspaceSuggestions(prefix: String)
    case workspaceAdd
    case workspaceRemove
    case workspaceRename
    case workspaceReorder
    case directoryList(sessionID: String, path: String?)
    case file(sessionID: String, path: String)
    case rawFile(sessionID: String, path: String)
    case media(sessionID: String, path: String)
    case gitInfo(sessionID: String)
    case gitStatus(sessionID: String)
    case gitBranches(sessionID: String)
    case gitDiff(sessionID: String, path: String, kind: String)
    case gitFetch
    case gitPull
    case gitPush
    case gitCheckout
    case gitStashCheckout
    case gitStage
    case gitUnstage
    case gitDiscard
    case gitCommit
    case gitCommitSelected
    case gitCommitMessage
    case gitCommitMessageSelected
    case models
    case modelsLive
    case commands
    case defaultModel
    case reasoning(model: String? = nil, provider: String? = nil)
    case personalities
    case setPersonality
    case profiles
    case switchProfile
    case createProfile
    case providers
    /// `GET /api/provider/quota` — subscription limits or credits for one
    /// provider. `refresh` bypasses the server's 45 s probe cache; a cold probe
    /// can take several seconds, so only explicit refresh gestures pass it.
    case providerQuota(provider: String, refresh: Bool = false)
    case settings
    case updatesCheck
    case updatesApply
    case insights(days: Int)
    /// Proxied Atlas sidecar: one page of activity events, newest first.
    /// `filter` is `.all` (no `filter` item) or one of the sidecar's named
    /// filters. `before` is the cursor from the previous page's `next_before`.
    case atlasActivityEvents(before: Int?, limit: Int, filter: AtlasActivityFilter)
    /// Proxied Atlas sidecar: one page of attention episodes, newest first.
    /// Same `filter`/`before` semantics as `atlasActivityEvents`.
    case atlasActivityEpisodes(before: Int?, limit: Int, filter: AtlasActivityFilter)
    /// Proxied Atlas sidecar: the current ruleset, or the sidecar's own
    /// error reason when the rules could not be loaded.
    case atlasRules
    case crons
    case cronCreate
    case cronUpdate
    case cronDelete
    /// POST: triggers a run. `/api/crons/run` also serves a GET that reads one
    /// past run's output — that is `cronRunDetail`, a separate case.
    case cronRun
    /// GET on `/api/crons/run`: one past run's full output.
    case cronRunDetail(jobID: String, filename: String)
    case cronHistory(jobID: String, offset: Int, limit: Int)
    case cronPause
    case cronResume
    case cronStatus(jobID: String?)
    case cronOutput(jobID: String, limit: Int?)
    case cronDeliveryOptions
    /// GET: every job's latest completion, for the Tasks list's recent-runs
    /// group. Upstream also accepts `since` for polling; this app does not poll.
    case cronRecent
    case kanbanConfig
    case kanbanBoards
    case kanbanCreateBoard
    case kanbanEditBoard(KanbanEditBoardRequest)
    case kanbanArchiveBoard(KanbanBoardMutationRequest)
    case kanbanMakeBoardActive(KanbanBoardMutationRequest)
    case kanbanDispatch(KanbanDispatchRequest)
    case kanbanBoard(KanbanBoardRequest)
    case kanbanStats(board: String)
    case kanbanAssignees(board: String)
    case kanbanEvents(KanbanEventsRequest)
    case kanbanEventsStream(KanbanEventsStreamRequest)
    case kanbanCardDetail(KanbanCardDetailRequest)
    case kanbanWorkerLog(KanbanWorkerLogRequest)
    case kanbanAddComment(KanbanAddCommentRequest)
    case kanbanCreateCard(KanbanCreateCardRequest)
    case kanbanBulkAction(KanbanBulkActionRequest)
    case kanbanEditCard(KanbanEditCardRequest)
    case kanbanCardStatus(KanbanCardStatusRequest)
    case kanbanBlockCard(KanbanCardActionRequest)
    case kanbanUnblockCard(KanbanCardActionRequest)
    case kanbanAddDependency(KanbanDependencyMutationRequest)
    case kanbanRemoveDependency(KanbanDependencyMutationRequest)
    case memory
    case memoryWrite
    case skills
    case skillContent(name: String, file: String?)
    case toggleSkill
    case upload
    case transcribe
    /// Names and words the voice call's recognizer should expect (fork route `api/voice_vocabulary.py`).
    case voiceVocabulary
    /// One dictated passage tidied on the local model (fork route `api/dictation_tidy.py`).
    case dictationTidy
    /// One dictated passage, with its audio, transcribed again and rewritten (fork route `api/dictation_polish.py`).
    case dictationPolish
    /// How a dictation's words ended up, for the server's quality log.
    case dictationOutcome
    /// Names and words the dictation recognizer should expect; unlike `voiceVocabulary` it marks no call live.
    case dictationVocabulary
    case tts
    /// The Brain module library (`api/brain_catalog.py`): module counts, item lists, one page (optionally
    /// placed in a given hub), search, the home's daily deck of bites, and the People screen's sections.
    case brainModules
    case brainList(module: String, tag: String?, cursor: Int?)
    case brainPage(module: String, id: String, hub: String?)
    case brainSearch(query: String, module: String?)
    case brainHome(batch: Int)
    case brainPeopleHome
    case brainPersonLog
    /// The shelf for his writing (`kind`: letters, takes or memories), read-only.
    case brainShelf(kind: String)
    case brainPersonFacts
    /// The Prep interview tutor (`api/tutor.py`): today's run, home, a track map, one item, answer submission,
    /// the gap ledger (all gaps and one gap) and flagging a coach-written card.
    case tutorHome
    case tutorToday
    /// A test out (`run: "testout"` with its unit), a mock run (`run: "mock"`) or one story rep
    /// (`run: "story"` with its story id) of `/api/tutor/today`.
    case tutorRun(run: String, unit: String?)
    case tutorCourse
    case tutorOverride
    /// One tutor dialogue step after a question rep, streamed as SSE (`graded`, `delta`, `turn`, `done`, `error`).
    case tutorDialogue
    /// "Show me": closes a rep's tutor dialogue.
    case tutorDialogueEnd
    case tutorLesson(id: String)
    /// One behavioral story to review on its page.
    case tutorStory(id: String)
    case tutorDiagram(topic: String)
    case tutorAttempt
    case tutorGaps
    case tutorGap(id: String)
    case tutorFlag
    case tutorStories
    case tutorStoryCandidate
    /// The voice mock ladders (`api/tutor_mock.py`): both ladders with recent mocks, starting one
    /// (its brief), and asking for its grade after the call.
    case tutorMocks
    case tutorMockStart
    case tutorMockGrade
    /// The feedback loop (`api/feedback.py`): list or create entries, read a plan, decide on an entry.
    case feedbackList
    case feedbackPlan(id: String)
    case feedbackDecision(id: String)
    /// Good/not-good labels on generated content (`api/labels.py`): read with a feature (and item), or POST one.
    case labels(feature: String?, item: String?)
    /// Personal goals from the vault (`api/vault_goals.py`): home, one goal, a check-in, and
    /// confirming next week's commitments.
    case goalsHome
    case goalDetail(slug: String)
    case goalCheckIn
    case goalWeek
    case goalFinish
    /// Reopens a finished goal; answers like `goalDetail`.
    case goalReopen
    case goalRecord(slug: String)
    case goalReflection
    /// Today's job-search Ask (`api/vault_jobs.py`): GET today's three roles and lock state, POST an action.
    case jobsAsk
    /// The job pipeline (`api/vault_jobs.py` over the vault's `tools/job_pipeline.py`): GET the search at a
    /// glance, POST an action (add, stage, interview, note, reopen).
    case jobsPipeline
    /// One application in the pipeline, with its interview one-pager.
    case jobsPipelineItem(id: String)
    /// Body, the lifting tracker (`api/vault_body.py` on this user's webui fork, over the vault's
    /// `tools/gym.py`): GET home, GET `prescription?day=`, GET `session?id=` or POST a session
    /// document to save it, POST `session/finish {id, check}`, GET `sessions?before=` (a bare
    /// array), GET `lift?id=`, GET or POST `plan`, POST `proposal {id, decision}` with decision
    /// `accept` or `skip`, GET `sleep` (404 when there is no history), and POST `cue {lift, cue}` to
    /// pick which of a lift's cues Hulcher uses (it answers with the lift's form card).
    case bodyHome
    case bodyPrescription(day: String?)
    case bodySession(id: String?)
    case bodySessionFinish
    case bodySessions(before: String?)
    case bodyLift(id: String)
    case bodyPlan
    case bodyProposal
    case bodySleep
    case bodyCue
    /// POST: log something done with no watch on (`kind`, `minutes`) or take one back (`remove`).
    case bodyActivity
    /// The Meals screen (same fork module): GET the week around the phone's local `day`, GET the
    /// dish library, POST a week's nights, POST a logged night, POST a new dish without a recipe.
    case mealsHome(day: String)
    case mealsDishes
    case mealsNights
    case mealsLog
    case mealsDish
    /// POST a category fix (`/api/money/fix`) or take one back (`/api/money/fix/remove`), or POST
    /// money in as paying back a charge (`/api/money/payback`).
    case moneyFix
    case moneyFixRemove
    case moneyPayback
    /// Recipes (same fork module): GET the recipe book for the phone's local `day`, GET a dish's
    /// page (`?slug=`), POST `/api/meals/recipe` with his edits, POST a fix's Use this or Keep as
    /// is, POST a link to preview or save.
    case mealsBook(day: String)
    case mealsRecipe(slug: String)
    case mealsRecipeEdit
    case mealsFix
    case mealsLinkPreview
    case mealsLink
    /// The weekend planner (same fork module): GET the review for the phone's local `day` and POST
    /// his answers; GET what's left for the `target` week and POST what he ticked; POST start (places
    /// carried meals, answers suggestions); GET the target week's groceries; POST finish.
    case mealsPlanReview(day: String)
    case mealsPlanReviewSave
    case mealsPlanLeft(target: String)
    case mealsPlanLeftSave
    case mealsPlanStart
    case mealsPlanGroceries(target: String)
    case mealsPlanFinish
    /// A season's record for any `day` in it, its weeks drawn up to the phone's `today`.
    case mealsSeason(day: String, today: String)
    /// Files a Daily Deck's answers without the model (this user's webui fork):
    /// POST `{date, kind, answers}`. Servers without it answer 404.
    case briefFile
    /// The morning book (this user's webui fork): GET a day's book, POST `{on}` for the Mac's switch, and POST
    /// `{date, question, answer}` for one question that follows from his answer.
    /// Servers without it answer 404.
    case bookToday(date: String)
    case bookSettings
    case bookFollowUp
    /// GET one letter to her by its day, and POST `{date, opens}` for when she may open it.
    case bookLetter(date: String)
    case bookLetterOpening
    /// The Brain pages an answer touches (this user's webui fork): POST `{text, date}`, read-only.
    /// Servers without it answer 404.
    case briefConnects
    /// Every file in the vault's `briefs/`, uncapped, in `/api/list`'s entry shape plus `workspace`
    /// (this user's webui fork): GET. Servers without it answer 404.
    case briefsList
    /// Drafts the Sunday review's intention from its answers so far (this user's webui fork):
    /// POST `{date, answers}`; answers `{thread?, intention?, obstacle?, if_then?}`, or `{}` when the model can't.
    case briefIntention
    /// The week's photo (this user's webui fork): POST a raw JPEG or DELETE, `?week_ending=YYYY-MM-DD`.
    case briefPhoto(weekEnding: String)
    /// A Tell a story telling heard back (this user's webui fork, `api/stories_listen.py`): POST multipart
    /// `audio` (m4a), `date`, `technique`, `question`; answers `{transcript, observation: {text, at}?}`.
    case storiesListen
    /// The week's best telling kept on the Mac (this user's webui fork, `api/stories_keep.py`): POST the raw
    /// .mov or DELETE, `?date=YYYY-MM-DD`.
    case storiesKeep(date: String)
    /// A Looking back card's photo (this user's webui fork, `api/photos.py`): GET the kept JPEG by its 12-hex id.
    case photo(id: String)
    /// "Not this one" on a Looking back photo (same fork): POST hides it for good, DELETE undoes it, `?id=`.
    case photoHide(id: String)
    /// The Daily Deck's Mandarin card, live (`api/vault_mandarin.py` on this user's webui fork):
    /// POST `{date, text, question?, again?}`: the retelling and its upgrades, or which he used.
    case mandarinAnswer
    /// The Status screen (`api/vault_status.py` on this user's webui fork): GET the watcher's and
    /// health checks' verdicts from the vault ledger as six tiles. Stock servers answer 404.
    case atlasStatus

    var path: String {
        switch self {
        case .health:
            return "/health"
        case .authStatus:
            return "/api/auth/status"
        case .login:
            return "/api/auth/login"
        case .logout:
            return "/api/auth/logout"
        case .sessions:
            return "/api/sessions"
        case .sessionsSearch:
            return "/api/sessions/search"
        case .session:
            return "/api/session"
        case .sessionStatus:
            return "/api/session/status"
        case .importCLISession:
            return "/api/session/import_cli"
        case .newSession:
            return "/api/session/new"
        case .renameSession:
            return "/api/session/rename"
        case .deleteSession:
            return "/api/session/delete"
        case .pinSession:
            return "/api/session/pin"
        case .archiveSession:
            return "/api/session/archive"
        case .branchSession:
            return "/api/session/branch"
        case .duplicateSession:
            return "/api/session/duplicate"
        case .compressSession:
            return "/api/session/compress"
        case .clearSession:
            return "/api/session/clear"
        case .undoSession:
            return "/api/session/undo"
        case .retrySession:
            return "/api/session/retry"
        case .truncateSession:
            return "/api/session/truncate"
        case .updateSession:
            return "/api/session/update"
        case .moveSession:
            return "/api/session/move"
        case .sessionYolo:
            return "/api/session/yolo"
        case .exportSession:
            return "/api/session/export"
        case .projects:
            return "/api/projects"
        case .createProject:
            return "/api/projects/create"
        case .renameProject:
            return "/api/projects/rename"
        case .deleteProject:
            return "/api/projects/delete"
        case .chatStart:
            return "/api/chat/start"
        case .telemetryTurn:
            return "/api/telemetry/turn"
        case .chatStream:
            return "/api/chat/stream"
        case .chatCancel:
            return "/api/chat/cancel"
        case .chatStreamStatus:
            return "/api/chat/stream/status"
        case let .sessionEvents(sessionID):
            return "/api/sessions/\(sessionID)/events"
        case .chatSteer:
            return "/api/chat/steer"
        case .submitGoal:
            return "/api/goal"
        case .approvalPending:
            return "/api/approval/pending"
        case .approvalStream:
            return "/api/approval/stream"
        case .approvalRespond:
            return "/api/approval/respond"
        case .clarifyPending:
            return "/api/clarify/pending"
        case .clarifyStream:
            return "/api/clarify/stream"
        case .clarifyRespond:
            return "/api/clarify/respond"
        case .filingUndo:
            return "/api/filing/undo"
        case .phoneClaim:
            return "/api/phone/claim"
        case .phoneResult:
            return "/api/phone/result"
        case .btw:
            return "/api/btw"
        case .background:
            return "/api/background"
        case .backgroundStatus:
            return "/api/background/status"
        case .workspaces:
            return "/api/workspaces"
        case .workspaceSuggestions:
            return "/api/workspaces/suggest"
        case .workspaceAdd:
            return "/api/workspaces/add"
        case .workspaceRemove:
            return "/api/workspaces/remove"
        case .workspaceRename:
            return "/api/workspaces/rename"
        case .workspaceReorder:
            return "/api/workspaces/reorder"
        case .directoryList:
            return "/api/list"
        case .file:
            return "/api/file"
        case .rawFile:
            return "/api/file/raw"
        case .media:
            return "/api/media"
        case .gitInfo:
            return "/api/git-info"
        case .gitStatus:
            return "/api/git/status"
        case .gitBranches:
            return "/api/git/branches"
        case .gitDiff:
            return "/api/git/diff"
        case .gitFetch:
            return "/api/git/fetch"
        case .gitPull:
            return "/api/git/pull"
        case .gitPush:
            return "/api/git/push"
        case .gitCheckout:
            return "/api/git/checkout"
        case .gitStashCheckout:
            return "/api/git/stash-checkout"
        case .gitStage:
            return "/api/git/stage"
        case .gitUnstage:
            return "/api/git/unstage"
        case .gitDiscard:
            return "/api/git/discard"
        case .gitCommit:
            return "/api/git/commit"
        case .gitCommitSelected:
            return "/api/git/commit-selected"
        case .gitCommitMessage:
            return "/api/git/commit-message"
        case .gitCommitMessageSelected:
            return "/api/git/commit-message-selected"
        case .models:
            return "/api/models"
        case .modelsLive:
            return "/api/models/live"
        case .commands:
            return "/api/commands"
        case .defaultModel:
            return "/api/default-model"
        case .reasoning:
            return "/api/reasoning"
        case .personalities:
            return "/api/personalities"
        case .setPersonality:
            return "/api/personality/set"
        case .profiles:
            return "/api/profiles"
        case .switchProfile:
            return "/api/profile/switch"
        case .createProfile:
            return "/api/profile/create"
        case .providers:
            return "/api/providers"
        case .providerQuota:
            return "/api/provider/quota"
        case .settings:
            return "/api/settings"
        case .updatesCheck:
            return "/api/updates/check"
        case .updatesApply:
            return "/api/updates/apply"
        case .insights:
            return "/api/insights"
        case .atlasActivityEvents:
            return "/api/extensions/atlas-activity/sidecar/events"
        case .atlasActivityEpisodes:
            return "/api/extensions/atlas-activity/sidecar/episodes"
        case .atlasRules:
            return "/api/extensions/atlas-activity/sidecar/rules"
        case .crons:
            return "/api/crons"
        case .cronCreate:
            return "/api/crons/create"
        case .cronUpdate:
            return "/api/crons/update"
        case .cronDelete:
            return "/api/crons/delete"
        case .cronRun, .cronRunDetail:
            return "/api/crons/run"
        case .cronHistory:
            return "/api/crons/history"
        case .cronPause:
            return "/api/crons/pause"
        case .cronResume:
            return "/api/crons/resume"
        case .cronStatus:
            return "/api/crons/status"
        case .cronOutput:
            return "/api/crons/output"
        case .cronDeliveryOptions:
            return "/api/crons/delivery-options"
        case .cronRecent:
            return "/api/crons/recent"
        case .kanbanConfig:
            return "/api/kanban/config"
        case .kanbanBoards, .kanbanCreateBoard:
            return "/api/kanban/boards"
        case let .kanbanEditBoard(request):
            return "/api/kanban/boards/\(request.slug)"
        case let .kanbanArchiveBoard(request):
            return "/api/kanban/boards/\(request.slug)"
        case let .kanbanMakeBoardActive(request):
            return "/api/kanban/boards/\(request.slug)/switch"
        case .kanbanDispatch:
            return "/api/kanban/dispatch"
        case .kanbanBoard:
            return "/api/kanban/board"
        case .kanbanStats:
            return "/api/kanban/stats"
        case .kanbanAssignees:
            return "/api/kanban/assignees"
        case .kanbanEvents:
            return "/api/kanban/events"
        case .kanbanEventsStream:
            return "/api/kanban/events/stream"
        case let .kanbanCardDetail(request):
            return "/api/kanban/tasks/\(request.cardID)"
        case let .kanbanWorkerLog(request):
            return "/api/kanban/tasks/\(request.cardID)/log"
        case let .kanbanAddComment(request):
            return "/api/kanban/tasks/\(request.cardID)/comments"
        case .kanbanCreateCard:
            return "/api/kanban/tasks"
        case .kanbanBulkAction:
            return "/api/kanban/tasks/bulk"
        case let .kanbanEditCard(request):
            return "/api/kanban/tasks/\(request.cardID)"
        case let .kanbanCardStatus(request):
            return "/api/kanban/tasks/\(request.cardID)"
        case let .kanbanBlockCard(request):
            return "/api/kanban/tasks/\(request.cardID)/block"
        case let .kanbanUnblockCard(request):
            return "/api/kanban/tasks/\(request.cardID)/unblock"
        case .kanbanAddDependency:
            return "/api/kanban/links"
        case .kanbanRemoveDependency:
            return "/api/kanban/links/delete"
        case .memory:
            return "/api/memory"
        case .memoryWrite:
            return "/api/memory/write"
        case .skills:
            return "/api/skills"
        case .skillContent:
            return "/api/skills/content"
        case .toggleSkill:
            return "/api/skills/toggle"
        case .upload:
            return "/api/upload"
        case .transcribe:
            return "/api/transcribe"
        case .voiceVocabulary:
            return "/api/voice/vocabulary"
        case .dictationTidy:
            return "/api/dictation/tidy"
        case .dictationPolish:
            return "/api/dictation/polish"
        case .dictationOutcome:
            return "/api/dictation/outcome"
        case .dictationVocabulary:
            return "/api/dictation/vocabulary"
        case .tts:
            return "/api/tts"
        case .brainModules:
            return "/api/brain/modules"
        case .brainList:
            return "/api/brain/list"
        case .brainPage:
            return "/api/brain/page"
        case .brainSearch:
            return "/api/brain/search"
        case .brainHome:
            return "/api/brain/home"
        case .brainPeopleHome:
            return "/api/brain/people/home"
        case .brainPersonLog:
            return "/api/brain/person/log"
        case .brainShelf:
            return "/api/brain/shelf"
        case .brainPersonFacts:
            return "/api/brain/person/facts"
        case .tutorHome:
            return "/api/tutor/home"
        case .tutorToday, .tutorRun:
            return "/api/tutor/today"
        case .tutorCourse:
            return "/api/tutor/course"
        case .tutorOverride:
            return "/api/tutor/override"
        case .tutorDialogue:
            return "/api/tutor/dialogue"
        case .tutorDialogueEnd:
            return "/api/tutor/dialogue/end"
        case .tutorLesson:
            return "/api/tutor/lesson"
        case .tutorStory:
            return "/api/tutor/story"
        case .tutorDiagram:
            return "/api/tutor/diagram"
        case .tutorAttempt:
            return "/api/tutor/attempt"
        case .tutorGaps:
            return "/api/tutor/gaps"
        case .tutorGap:
            return "/api/tutor/gap"
        case .tutorFlag:
            return "/api/tutor/flag"
        case .tutorStories:
            return "/api/tutor/stories"
        case .tutorStoryCandidate:
            return "/api/tutor/stories/candidate"
        case .tutorMocks:
            return "/api/tutor/mocks"
        case .tutorMockStart:
            return "/api/tutor/mock/start"
        case .tutorMockGrade:
            return "/api/tutor/mock/grade"
        case .feedbackList:
            return "/api/feedback"
        case let .feedbackPlan(id):
            return "/api/feedback/\(id)/plan"
        case let .feedbackDecision(id):
            return "/api/feedback/\(id)/decision"
        case .labels:
            return "/api/labels"
        case .goalsHome:
            return "/api/goals"
        case .goalDetail:
            return "/api/goals/detail"
        case .goalCheckIn:
            return "/api/goals/checkin"
        case .goalWeek:
            return "/api/goals/week"
        case .goalFinish:
            return "/api/goals/finish"
        case .goalReopen:
            return "/api/goals/reopen"
        case .goalRecord:
            return "/api/goals/record"
        case .goalReflection:
            return "/api/goals/reflection"
        case .jobsAsk:
            return "/api/jobs/ask"
        case .jobsPipeline:
            return "/api/jobs/pipeline"
        case let .jobsPipelineItem(id):
            return "/api/jobs/pipeline/\(id)"
        case .bodyHome:
            return "/api/body/home"
        case .bodyPrescription:
            return "/api/body/prescription"
        case .bodySession:
            return "/api/body/session"
        case .bodySessionFinish:
            return "/api/body/session/finish"
        case .bodySessions:
            return "/api/body/sessions"
        case .bodyLift:
            return "/api/body/lift"
        case .bodyPlan:
            return "/api/body/plan"
        case .bodyProposal:
            return "/api/body/proposal"
        case .bodySleep:
            return "/api/body/sleep"
        case .bodyCue:
            return "/api/body/cue"
        case .bodyActivity:
            return "/api/body/activity"
        case .mealsHome:
            return "/api/meals/home"
        case .moneyFix:
            return "/api/money/fix"
        case .moneyFixRemove:
            return "/api/money/fix/remove"
        case .moneyPayback:
            return "/api/money/payback"
        case .mealsDishes:
            return "/api/meals/dishes"
        case .mealsNights:
            return "/api/meals/nights"
        case .mealsLog:
            return "/api/meals/log"
        case .mealsDish:
            return "/api/meals/dish"
        case .mealsBook:
            return "/api/meals/book"
        case .mealsRecipe, .mealsRecipeEdit:
            return "/api/meals/recipe"
        case .mealsFix:
            return "/api/meals/fix"
        case .mealsLinkPreview:
            return "/api/meals/link/preview"
        case .mealsLink:
            return "/api/meals/link"
        case .mealsPlanReview, .mealsPlanReviewSave:
            return "/api/meals/plan/review"
        case .mealsPlanLeft, .mealsPlanLeftSave:
            return "/api/meals/plan/left"
        case .mealsPlanStart:
            return "/api/meals/plan/start"
        case .mealsPlanGroceries:
            return "/api/meals/plan/groceries"
        case .mealsPlanFinish:
            return "/api/meals/plan/finish"
        case .mealsSeason:
            return "/api/meals/season"
        case .briefFile:
            return "/api/brief/file"
        case .bookToday:
            return "/api/book/today"
        case .bookSettings:
            return "/api/book/settings"
        case .bookFollowUp:
            return "/api/book/follow-up"
        case .bookLetter:
            return "/api/book/letter"
        case .bookLetterOpening:
            return "/api/book/letter-opening"
        case .briefConnects:
            return "/api/brief/connects"
        case .briefsList:
            return "/api/briefs"
        case .briefIntention:
            return "/api/brief/intention"
        case .briefPhoto:
            return "/api/brief/photo"
        case .storiesListen:
            return "/api/stories/listen"
        case .storiesKeep:
            return "/api/stories/keep"
        case let .photo(id):
            return "/api/photos/\(id)"
        case .photoHide:
            return "/api/photos/hide"
        case .mandarinAnswer:
            return "/api/mandarin/answer"
        case .atlasStatus:
            return "/api/atlas/status"
        }
    }

    var queryItems: [URLQueryItem] {
        switch self {
        case let .sessions(includeArchived, archivedLimit):
            // Opt-in (issue #17): the server's default response excludes archived
            // rows, so the main list request stays byte-identical when off.
            // `archived_limit` only means something alongside `include_archived=1`
            // (`_query_positive_int` in upstream routes.py), so it is only sent then.
            guard includeArchived else { return [] }

            var items = [URLQueryItem(name: "include_archived", value: "1")]
            if let archivedLimit {
                items.append(URLQueryItem(name: "archived_limit", value: "\(archivedLimit)"))
            }
            return items
        case let .sessionsSearch(query, content, depth):
            return [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "content", value: content ? "1" : "0"),
                URLQueryItem(name: "depth", value: "\(depth)")
            ]
        case let .session(id, includeMessages, messageLimit, messageBefore, expandRenderable):
            var items = [
                URLQueryItem(name: "session_id", value: id),
                URLQueryItem(name: "messages", value: includeMessages ? "1" : "0")
            ]

            if let messageLimit {
                items.append(URLQueryItem(name: "msg_limit", value: "\(messageLimit)"))
            }

            if let messageBefore {
                items.append(URLQueryItem(name: "msg_before", value: "\(messageBefore)"))
            }

            // Opt-in (upstream #3790): on cold load only, ask the server to widen the
            // window until it holds ~msg_limit *renderable* rows so tool-heavy sessions
            // don't open showing 1–2 bubbles. Omitted when false; older servers ignore it.
            if expandRenderable {
                items.append(URLQueryItem(name: "expand_renderable", value: "1"))
            }

            return items
        case let .sessionStatus(id):
            return [URLQueryItem(name: "session_id", value: id)]
        case let .chatStream(streamID, replayAfterSeq):
            var items = [URLQueryItem(name: "stream_id", value: streamID)]
            // Opt-in reconnect: omitted on a live attach so the URL stays
            // byte-identical. Negative cursors clamp to 0.
            if let replayAfterSeq {
                items.append(URLQueryItem(name: "replay", value: "1"))
                items.append(URLQueryItem(name: "after_seq", value: "\(max(0, replayAfterSeq))"))
            }
            return items
        case let .chatCancel(streamID),
            let .chatStreamStatus(streamID):
            return [URLQueryItem(name: "stream_id", value: streamID)]
        case let .sessionYolo(sessionID):
            guard let sessionID else { return [] }
            return [URLQueryItem(name: "session_id", value: sessionID)]
        case let .exportSession(sessionID, format):
            return [
                URLQueryItem(name: "session_id", value: sessionID),
                URLQueryItem(name: "format", value: format.rawValue)
            ]
        case let .approvalPending(sessionID),
            let .approvalStream(sessionID),
            let .clarifyPending(sessionID),
            let .clarifyStream(sessionID):
            return [URLQueryItem(name: "session_id", value: sessionID)]
        case let .backgroundStatus(sessionID):
            return [URLQueryItem(name: "session_id", value: sessionID)]
        case let .directoryList(sessionID, path):
            var items = [URLQueryItem(name: "session_id", value: sessionID)]
            if let path {
                items.append(URLQueryItem(name: "path", value: path))
            }
            return items
        case let .workspaceSuggestions(prefix):
            return [URLQueryItem(name: "prefix", value: prefix)]
        case let .file(sessionID, path),
            let .rawFile(sessionID, path):
            return [
                URLQueryItem(name: "session_id", value: sessionID),
                URLQueryItem(name: "path", value: path)
            ]
        case let .media(sessionID, path):
            return [
                URLQueryItem(name: "session_id", value: sessionID),
                URLQueryItem(name: "path", value: path)
            ]
        case let .gitInfo(sessionID),
            let .gitStatus(sessionID),
            let .gitBranches(sessionID):
            return [URLQueryItem(name: "session_id", value: sessionID)]
        case let .gitDiff(sessionID, path, kind):
            return [
                URLQueryItem(name: "session_id", value: sessionID),
                URLQueryItem(name: "path", value: path),
                URLQueryItem(name: "kind", value: kind)
            ]
        case let .cronStatus(jobID):
            guard let jobID else { return [] }
            return [URLQueryItem(name: "job_id", value: jobID)]
        case let .cronRunDetail(jobID, filename):
            return [
                URLQueryItem(name: "job_id", value: jobID),
                URLQueryItem(name: "filename", value: filename)
            ]
        case let .cronHistory(jobID, offset, limit):
            return [
                URLQueryItem(name: "job_id", value: jobID),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "\(limit)")
            ]
        case let .cronOutput(jobID, limit):
            var items = [URLQueryItem(name: "job_id", value: jobID)]
            if let limit {
                items.append(URLQueryItem(name: "limit", value: "\(limit)"))
            }
            return items
        case let .kanbanBoard(request):
            return request.queryItems
        case let .kanbanDispatch(request):
            return request.queryItems
        case let .kanbanStats(board), let .kanbanAssignees(board):
            return [URLQueryItem(name: "board", value: board)]
        case let .kanbanEvents(request):
            return request.queryItems
        case let .kanbanEventsStream(request):
            return request.queryItems
        case let .kanbanCardDetail(request):
            return request.queryItems
        case let .kanbanWorkerLog(request):
            return request.queryItems
        case let .kanbanAddComment(request):
            return request.queryItems
        case let .kanbanCreateCard(request):
            return request.queryItems
        case let .kanbanBulkAction(request):
            return request.queryItems
        case let .kanbanEditCard(request):
            return request.queryItems
        case let .kanbanCardStatus(request):
            return request.queryItems
        case let .kanbanBlockCard(request), let .kanbanUnblockCard(request):
            return request.queryItems
        case let .kanbanAddDependency(request), let .kanbanRemoveDependency(request):
            return request.queryItems
        case let .reasoning(model, provider):
            var items: [URLQueryItem] = []
            if let model, !model.isEmpty {
                items.append(URLQueryItem(name: "model", value: model))
            }
            if let provider, !provider.isEmpty {
                items.append(URLQueryItem(name: "provider", value: provider))
            }
            return items
        case let .insights(days):
            return [URLQueryItem(name: "days", value: "\(days)")]
        case let .atlasActivityEvents(before, limit, filter):
            // `filter` is omitted for `.all` so the wire format stays
            // byte-identical to a sidecar request without the parameter.
            var items = [URLQueryItem(name: "limit", value: "\(limit)")]
            if let before {
                items.append(URLQueryItem(name: "before", value: "\(before)"))
            }
            if filter != .all {
                items.append(URLQueryItem(name: "filter", value: filter.rawValue))
            }
            return items
        case let .atlasActivityEpisodes(before, limit, filter):
            // Mirrors `atlasActivityEvents`: `filter` omitted for `.all`.
            var items = [URLQueryItem(name: "limit", value: "\(limit)")]
            if let before {
                items.append(URLQueryItem(name: "before", value: "\(before)"))
            }
            if filter != .all {
                items.append(URLQueryItem(name: "filter", value: filter.rawValue))
            }
            return items
        case .atlasRules:
            return []
        case let .providerQuota(provider, refresh):
            var items = [URLQueryItem(name: "provider", value: provider)]
            if refresh {
                items.append(URLQueryItem(name: "refresh", value: "1"))
            }
            return items
        case let .skillContent(name, file):
            var items = [URLQueryItem(name: "name", value: name)]
            if let file {
                items.append(URLQueryItem(name: "file", value: file))
            }
            return items
        case let .brainList(module, tag, cursor):
            var items = [URLQueryItem(name: "module", value: module)]
            if let tag { items.append(URLQueryItem(name: "tag", value: tag)) }
            if let cursor { items.append(URLQueryItem(name: "cursor", value: String(cursor))) }
            return items
        case let .brainPage(module, id, hub):
            var items = [URLQueryItem(name: "module", value: module), URLQueryItem(name: "id", value: id)]
            if let hub { items.append(URLQueryItem(name: "hub", value: hub)) }
            return items
        case let .brainSearch(query, module):
            var items = [URLQueryItem(name: "q", value: query)]
            if let module { items.append(URLQueryItem(name: "module", value: module)) }
            return items
        case let .brainShelf(kind):
            return [URLQueryItem(name: "kind", value: kind)]
        case let .brainHome(batch):
            return batch > 0 ? [URLQueryItem(name: "batch", value: String(batch))] : []
        case let .tutorGap(id), let .tutorLesson(id), let .tutorStory(id):
            return [URLQueryItem(name: "id", value: id)]
        case let .tutorDiagram(topic):
            return [URLQueryItem(name: "topic", value: topic)]
        case let .tutorRun(run, unit):
            var items = [URLQueryItem(name: "run", value: run)]
            if let unit { items.append(URLQueryItem(name: "unit", value: unit)) }
            return items
        case let .goalDetail(slug), let .goalRecord(slug):
            return [URLQueryItem(name: "slug", value: slug)]
        case let .briefPhoto(weekEnding):
            return [URLQueryItem(name: "week_ending", value: weekEnding)]
        case let .storiesKeep(date):
            return [URLQueryItem(name: "date", value: date)]
        case let .photoHide(id):
            return [URLQueryItem(name: "id", value: id)]
        case let .bodyPrescription(day):
            return day.map { [URLQueryItem(name: "day", value: $0)] } ?? []
        case let .bodySession(id):
            return id.map { [URLQueryItem(name: "id", value: $0)] } ?? []
        case let .bodySessions(before):
            return before.map { [URLQueryItem(name: "before", value: $0)] } ?? []
        case let .bodyLift(id):
            return [URLQueryItem(name: "id", value: id)]
        case let .mealsHome(day), let .mealsBook(day), let .mealsPlanReview(day):
            return [URLQueryItem(name: "day", value: day)]
        case let .bookToday(date), let .bookLetter(date):
            return [URLQueryItem(name: "date", value: date)]
        case let .mealsRecipe(slug):
            return [URLQueryItem(name: "slug", value: slug)]
        case let .mealsSeason(day, today):
            return [URLQueryItem(name: "day", value: day), URLQueryItem(name: "today", value: today)]
        case let .mealsPlanLeft(target), let .mealsPlanGroceries(target):
            return [URLQueryItem(name: "target", value: target)]
        case let .labels(feature, item):
            var items: [URLQueryItem] = []
            if let feature { items.append(URLQueryItem(name: "feature", value: feature)) }
            if let item { items.append(URLQueryItem(name: "item", value: item)) }
            return items
        default:
            return []
        }
    }

    func url(relativeTo baseURL: URL) -> URL {
        let url: URL
        switch self {
        case let .sessionEvents(sessionID):
            url = segmentURL(relativeTo: baseURL, root: "/api/sessions", segment: sessionID, suffix: "/events")
        case let .kanbanCardDetail(request):
            url = kanbanTaskURL(relativeTo: baseURL, cardID: request.cardID)
        case let .kanbanEditBoard(request):
            url = kanbanBoardURL(relativeTo: baseURL, slug: request.slug)
        case let .kanbanArchiveBoard(request):
            url = kanbanBoardURL(relativeTo: baseURL, slug: request.slug)
        case let .kanbanMakeBoardActive(request):
            url = kanbanBoardURL(relativeTo: baseURL, slug: request.slug, suffix: "/switch")
        case let .kanbanWorkerLog(request):
            url = kanbanTaskURL(relativeTo: baseURL, cardID: request.cardID, suffix: "/log")
        case let .kanbanAddComment(request):
            url = kanbanTaskURL(relativeTo: baseURL, cardID: request.cardID, suffix: "/comments")
        case let .kanbanEditCard(request):
            url = kanbanTaskURL(relativeTo: baseURL, cardID: request.cardID)
        case let .kanbanCardStatus(request):
            url = kanbanTaskURL(relativeTo: baseURL, cardID: request.cardID)
        case let .kanbanBlockCard(request):
            url = kanbanTaskURL(relativeTo: baseURL, cardID: request.cardID, suffix: "/block")
        case let .kanbanUnblockCard(request):
            url = kanbanTaskURL(relativeTo: baseURL, cardID: request.cardID, suffix: "/unblock")
        default:
            url = baseURL.appending(path: path)
        }
        guard !queryItems.isEmpty else {
            return url
        }

        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        components.queryItems = queryItems
        // `queryItems` leaves `+` raw, and form decoders on the server (Python's
        // `parse_qs`) read it as a space, so "c++" would arrive as "c". Apple's
        // documented workaround: encode `+` after assigning the items.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url ?? url
    }

    private func kanbanTaskURL(relativeTo baseURL: URL, cardID: String, suffix: String = "") -> URL {
        segmentURL(relativeTo: baseURL, root: "/api/kanban/tasks", segment: cardID, suffix: suffix)
    }

    private func kanbanBoardURL(relativeTo baseURL: URL, slug: String, suffix: String = "") -> URL {
        segmentURL(relativeTo: baseURL, root: "/api/kanban/boards", segment: slug, suffix: suffix)
    }

    /// `root/<segment><suffix>`, with the identifier encoded as one path segment.
    private func segmentURL(relativeTo baseURL: URL, root path: String, segment: String, suffix: String) -> URL {
        let root = baseURL.appending(path: path)
        guard var components = URLComponents(url: root, resolvingAgainstBaseURL: false),
              let encodedSegment = segment.addingPercentEncoding(withAllowedCharacters: Self.pathSegmentAllowed)
        else {
            return root
        }
        components.percentEncodedPath += "/\(encodedSegment)\(suffix)"
        return components.url ?? root
    }

    /// RFC 3986 unreserved characters minus `.`. Encoding dots as well keeps
    /// the special `.` and `..` path segments inert while preserving the exact
    /// Card identity after the server decodes the segment.
    private static let pathSegmentAllowed = CharacterSet.alphanumerics
        .union(CharacterSet(charactersIn: "-_~"))
}
