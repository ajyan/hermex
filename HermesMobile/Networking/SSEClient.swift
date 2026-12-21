import Foundation
import LDSwiftEventSource
import OSLog

@MainActor
protocol SSEStreamingClient: AnyObject {
    var lastEventID: String? { get }

    func start(url: URL, onEvent: @escaping @MainActor (SSEEvent) -> Void)
    func stop()
}

@MainActor
final class SSEClient: SSEStreamingClient {
    private let baseConfiguration: URLSessionConfiguration
    private var eventSource: EventSource?
    /// The connection whose callbacks may still reach the caller. A stopped or
    /// replaced connection can have callbacks already queued for the main actor;
    /// they are dropped instead of being delivered as the new connection's.
    private var currentConnection: UUID?
    private(set) var lastEventID: String?
    /// Read at stream start so a new stream picks up the latest headers (#255).
    private let customHeaderProvider: @MainActor () -> [CustomHeader]
    /// LDSwiftEventSource reopens a connection the server or a proxy closed
    /// cleanly, using the original URL. With `false`, that close is reported as
    /// `.transportError` and the caller owns the reconnect instead: a resume
    /// cursor in the URL (`replay=1&after_seq=N`) is stale by then, and the
    /// server would replay events the caller already rendered.
    private let reconnectsAfterServerClose: Bool

    init(
        urlSessionConfiguration: URLSessionConfiguration = .default,
        reconnectsAfterServerClose: Bool = true,
        customHeaderProvider: @escaping @MainActor () -> [CustomHeader] = { CustomHeaderStore.shared.snapshot() }
    ) {
        baseConfiguration = urlSessionConfiguration
        self.reconnectsAfterServerClose = reconnectsAfterServerClose
        self.customHeaderProvider = customHeaderProvider
    }

    func start(url: URL, onEvent: @escaping @MainActor (SSEEvent) -> Void) {
        stop()
        lastEventID = nil
        let connection = UUID()
        currentConnection = connection

        let handler = SSEEventHandler(
            onEventID: { [weak self] eventID in
                guard let self, self.currentConnection == connection else { return }
                self.lastEventID = eventID
            },
            onEvent: { [weak self] event in
                guard let self, self.currentConnection == connection else { return }
                onEvent(event)
            },
            onClosed: { [weak self] in
                guard let self, self.currentConnection == connection, !self.reconnectsAfterServerClose else { return }
                self.stop()
                onEvent(.transportError(URLError(.networkConnectionLost).localizedDescription))
            }
        )
        var config = EventSource.Config(handler: handler, url: url)
        config.connectionErrorHandler = { [handler, reconnectsAfterServerClose] error in
            // A clean server close (LDSwiftEventSource 3.4 reports it here) is not a
            // failure: the library reopens it, or `onClosed` reports it to a caller
            // that owns the reconnect.
            if error is StreamClosedByServerError {
                return reconnectsAfterServerClose ? .proceed : .shutdown
            }
            // Reconnection is owned by the consumers (chat stream resume, approval and
            // clarify fallback polling), so the library must not retry on its own.
            // LDSwiftEventSource skips `handler.onError` when this returns `.shutdown`
            // (see `dispatchError`), which left a dropped socket silent: the consumer kept
            // treating the stream as attached and never fell back or reopened it.
            // Deliver the error ourselves so `.transportError` reaches the consumer.
            handler.onError(error: error)
            return .shutdown
        }
        config.headers = StreamSession.headers(for: url, custom: customHeaderProvider())
        config.urlSessionConfiguration = StreamSession.configuration(from: baseConfiguration)

        let source = EventSource(config: config)
        eventSource = source
        source.start()
    }

    func stop() {
        currentConnection = nil
        eventSource?.stop()
        eventSource = nil
    }
}

/// The request headers and session configuration every webui event stream
/// (`SSEClient`, `SessionEventStreamClient`, `KanbanEventStreamClient`) opens with.
enum StreamSession {
    /// The user's custom headers merged underneath the built-ins, so the built-ins win
    /// on collision (#255), plus the `StreamRedirectGuard` origin marker.
    static func headers(for url: URL, custom: [CustomHeader]) -> [String: String] {
        var builtIns = [
            "Accept": "text/event-stream",
            "Cache-Control": "no-cache, no-transform",
            "Accept-Encoding": "identity"
        ]
        if let origin = StreamRedirectGuard.origin(of: url) {
            builtIns[StreamRedirectGuard.originHeader] = origin
        }
        return custom.merged(under: builtIns)
    }

    /// A copy of `base` that sends `WebUICookieJar`'s cookies, like `APIClient`, and
    /// refuses cross-origin redirects (`StreamRedirectGuard`) ahead of `base`'s own
    /// protocol classes.
    static func configuration(from base: URLSessionConfiguration) -> URLSessionConfiguration {
        let configuration = base.copy() as? URLSessionConfiguration ?? .default
        configuration.httpCookieStorage = WebUICookieJar.shared.storage
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.protocolClasses = [StreamRedirectGuard.self] + (configuration.protocolClasses ?? [])
        return configuration
    }
}

/// Fails a stream request that a redirect points at another origin, so the user's
/// custom headers (which may hold a proxy secret) never follow it off the server.
/// `APIClient` does this with a `URLSessionTaskDelegate` (`CrossOriginHeaderStripper`),
/// but LDSwiftEventSource owns its session's delegate and offers no redirect hook, so
/// streams get a protocol class instead. The stream request carries its own origin in
/// `originHeader`, and URLSession copies every header onto a redirect, so a redirected
/// request whose URL is off that origin is claimed here and fails with
/// `URLError(.badServerResponse)` before anything is sent. Same-origin requests and
/// requests without the marker pass through untouched.
final class StreamRedirectGuard: URLProtocol {
    /// Names the origin the stream was opened for. It only ever reaches that origin.
    static let originHeader = "X-Hermex-Stream-Origin"

    static func origin(of url: URL) -> String? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = host
        parts.port = url.port
        return parts.url?.absoluteString
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let marker = request.value(forHTTPHeaderField: originHeader),
              let origin = URL(string: marker), let url = request.url else { return false }
        return !APIClient.isSameOrigin(url, as: origin)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
    }

    override func stopLoading() {}
}

enum SSEEvent: Equatable {
    case token(String)
    case interimAssistant(InterimAssistantStreamEvent)
    case reasoning(String)
    case toolStarted(ToolStreamEvent)
    case toolCompleted(ToolStreamEvent)
    /// The notes and people the server put in front of the agent for this run (fork-only,
    /// optional): at most once per run, before its first token or tool call.
    case contextSources(ContextSourcesStreamEvent)
    /// The vault pages the turn wrote (fork-only, optional): at most once per run, after the
    /// turn settles and before `done`.
    case filed(FiledStreamEvent)
    /// The agent asked this phone for an alarm, a timer or its location (fork-only, optional).
    case phoneRequest(PhoneRequestStreamEvent)
    case title(TitleStreamEvent)
    case metering(MeteringStreamEvent)
    case done(DoneStreamEvent)
    case approvalPending(ApprovalPendingResponse)
    case clarificationPending(ClarificationPendingResponse)
    case pendingSteerLeftover(String)
    case streamEnd
    case cancelled
    case error(String)
    case transportError(String)
    case heartbeat
    case ignored
}

struct TitleStreamEvent: Decodable, Equatable {
    let sessionId: String?
    let title: String?

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case title
    }
}

struct ToolStreamEvent: Decodable, Equatable {
    let eventType: String?
    let name: String?
    let preview: String?
    let args: [String: JSONValue]?
    let duration: Double?
    let isError: Bool?
    let stableID: String?

    enum CodingKeys: String, CodingKey {
        case eventType = "event_type"
        case name
        case preview
        case args
        case duration
        case isError = "is_error"
        case tid
        case id
        case toolCallID = "tool_call_id"
        case toolUseID = "tool_use_id"
        case callID = "call_id"
    }

    init(
        eventType: String?,
        name: String?,
        preview: String?,
        args: [String: JSONValue]?,
        duration: Double?,
        isError: Bool?,
        stableID: String? = nil
    ) {
        self.eventType = eventType
        self.name = name
        self.preview = preview
        self.args = args
        self.duration = duration
        self.isError = isError
        self.stableID = stableID?.nonEmptyToolStreamID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        eventType = container.decodeLossyStringIfPresent(forKey: .eventType)
        name = container.decodeLossyStringIfPresent(forKey: .name)
        preview = container.decodeLossyStringIfPresent(forKey: .preview)
        args = try? container.decodeIfPresent([String: JSONValue].self, forKey: .args)
        duration = container.decodeLossyDoubleIfPresent(forKey: .duration)
        isError = container.decodeLossyBoolIfPresent(forKey: .isError)
        stableID = [
            container.decodeLossyStringIfPresent(forKey: .tid),
            container.decodeLossyStringIfPresent(forKey: .id),
            container.decodeLossyStringIfPresent(forKey: .toolCallID),
            container.decodeLossyStringIfPresent(forKey: .toolUseID),
            container.decodeLossyStringIfPresent(forKey: .callID)
        ].compactMap { $0?.nonEmptyToolStreamID }.first
    }
}

/// `context_sources`: `{"sources":[{"kind","label","path"}]}`. Every field is optional and an
/// entry that doesn't decode is skipped, so a new kind or a missing path never drops the rest.
struct ContextSourcesStreamEvent: Decodable, Equatable {
    struct Source: Decodable, Equatable {
        /// journal, wiki, person, note, article, or book; anything else reads as a note.
        let kind: String?
        /// Already formatted by the server ("Journal · 22 Oct").
        let label: String?
        /// Vault-relative; absent for a person.
        let path: String?

        init(kind: String?, label: String?, path: String?) {
            self.kind = kind
            self.label = label
            self.path = path
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = container.decodeLossyStringIfPresent(forKey: .kind)
            label = container.decodeLossyStringIfPresent(forKey: .label)
            path = container.decodeLossyStringIfPresent(forKey: .path)
        }

        private enum CodingKeys: String, CodingKey { case kind, label, path }
    }

    let sources: [Source]

    init(sources: [Source] = []) {
        self.sources = sources
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let items = (try? container.decodeIfPresent([Lossy].self, forKey: .sources)) ?? []
        sources = items.compactMap(\.source)
    }

    private enum CodingKeys: String, CodingKey { case sources }

    private struct Lossy: Decodable {
        let source: Source?
        init(from decoder: Decoder) throws { source = try? Source(from: decoder) }
    }
}

/// `filed`: `{"session_id", "receipt": <FilingReceipt>}`. A payload with no readable receipt is
/// ignored.
struct FiledStreamEvent: Decodable, Equatable {
    let sessionID: String?
    let receipt: FilingReceipt?

    init(sessionID: String? = nil, receipt: FilingReceipt?) {
        self.sessionID = sessionID
        self.receipt = receipt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = container.decodeLossyStringIfPresent(forKey: .sessionID)
        receipt = try? container.decodeIfPresent(FilingReceipt.self, forKey: .receipt)
    }

    private enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case receipt
    }
}

struct InterimAssistantStreamEvent: Decodable, Equatable {
    let text: String?
    let alreadyStreamed: Bool?

    enum CodingKeys: String, CodingKey {
        case text
        case alreadyStreamed = "already_streamed"
    }

    init(text: String? = nil, alreadyStreamed: Bool? = nil) {
        self.text = text
        self.alreadyStreamed = alreadyStreamed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = container.decodeLossyStringIfPresent(forKey: .text)
        alreadyStreamed = container.decodeLossyBoolIfPresent(forKey: .alreadyStreamed)
    }
}

struct MeteringStreamEvent: Decodable, Equatable {
    let tokensPerSecond: Double?
    let isTokensPerSecondAvailable: Bool?
    let isEstimated: Bool?
    let sessionId: String?

    enum CodingKeys: String, CodingKey {
        case tokensPerSecond = "tps"
        case isTokensPerSecondAvailable = "tps_available"
        case isEstimated = "estimated"
        case sessionId = "session_id"
    }

    init(
        tokensPerSecond: Double? = nil,
        isTokensPerSecondAvailable: Bool? = nil,
        isEstimated: Bool? = nil,
        sessionId: String? = nil
    ) {
        self.tokensPerSecond = tokensPerSecond
        self.isTokensPerSecondAvailable = isTokensPerSecondAvailable
        self.isEstimated = isEstimated
        self.sessionId = sessionId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tokensPerSecond = container.decodeLossyDoubleIfPresent(forKey: .tokensPerSecond)
        isTokensPerSecondAvailable = container.decodeLossyBoolIfPresent(forKey: .isTokensPerSecondAvailable)
        isEstimated = container.decodeLossyBoolIfPresent(forKey: .isEstimated)
        sessionId = container.decodeLossyStringIfPresent(forKey: .sessionId)
    }

    var displayableTokensPerSecond: Double? {
        guard isTokensPerSecondAvailable == true,
              isEstimated != true,
              let tokensPerSecond,
              tokensPerSecond.isFinite,
              tokensPerSecond > 0
        else {
            return nil
        }
        return tokensPerSecond
    }
}

struct SSEEventDecoder {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "HermesMobile",
        category: "SSEEventDecoder"
    )

    static func decode(eventType: String, data: String) -> SSEEvent {
        let eventData = Data(data.utf8)
        let decoder = JSONDecoder()

        switch eventType {
        case "token":
            let payload = decodePayload(TokenPayload.self, eventType: eventType, from: eventData, decoder: decoder)
            return .token(payload?.text ?? "")
        case "interim_assistant":
            let payload = decodePayload(
                InterimAssistantStreamEvent.self,
                eventType: eventType,
                from: eventData,
                decoder: decoder
            )
            return .interimAssistant(payload ?? InterimAssistantStreamEvent())
        case "reasoning":
            let payload = decodePayload(ReasoningPayload.self, eventType: eventType, from: eventData, decoder: decoder)
            return .reasoning(payload?.text ?? "")
        case "tool":
            let payload = decodePayload(ToolStreamEvent.self, eventType: eventType, from: eventData, decoder: decoder)
            return .toolStarted(payload ?? ToolStreamEvent())
        case "tool_complete":
            let payload = decodePayload(ToolStreamEvent.self, eventType: eventType, from: eventData, decoder: decoder)
            return .toolCompleted(payload ?? ToolStreamEvent())
        case "context_sources":
            let payload = decodePayload(ContextSourcesStreamEvent.self, eventType: eventType, from: eventData, decoder: decoder)
            return .contextSources(payload ?? ContextSourcesStreamEvent())
        case "filed":
            guard let payload = decodePayload(FiledStreamEvent.self, eventType: eventType, from: eventData, decoder: decoder),
                  payload.receipt != nil
            else { return .ignored }
            return .filed(payload)
        case "phone_request":
            guard let payload = decodePayload(PhoneRequestStreamEvent.self, eventType: eventType, from: eventData, decoder: decoder),
                  payload.id != nil
            else { return .ignored }
            return .phoneRequest(payload)
        case "title":
            let payload = decodePayload(TitleStreamEvent.self, eventType: eventType, from: eventData, decoder: decoder)
            return .title(payload ?? TitleStreamEvent())
        case "metering":
            let payload = decodePayload(
                MeteringStreamEvent.self,
                eventType: eventType,
                from: eventData,
                decoder: decoder
            )
            return .metering(payload ?? MeteringStreamEvent())
        case "done":
            guard let payload = decodePayload(DonePayload.self, eventType: eventType, from: eventData, decoder: decoder) else {
                return .transportError("The stream returned a malformed completion event.")
            }
            return .done(payload.event)
        case "initial":
            logInvalidJSONIfNeeded(eventType: eventType, payloadName: "pending stream payload", data: eventData)
            if ClarificationPendingResponse.containsClarificationMarkers(in: eventData) {
                return .clarificationPending(ClarificationPendingResponse.streamPayload(from: eventData, decoder: decoder))
            }
            return .approvalPending(ApprovalPendingResponse.streamPayload(from: eventData, decoder: decoder))
        case "approval":
            logInvalidJSONIfNeeded(eventType: eventType, payloadName: "approval stream payload", data: eventData)
            return .approvalPending(ApprovalPendingResponse.streamPayload(from: eventData, decoder: decoder))
        case "clarify":
            logInvalidJSONIfNeeded(eventType: eventType, payloadName: "clarification stream payload", data: eventData)
            return .clarificationPending(ClarificationPendingResponse.streamPayload(from: eventData, decoder: decoder))
        case "pending_steer_leftover":
            let payload = decodePayload(
                PendingSteerLeftoverPayload.self,
                eventType: eventType,
                from: eventData,
                decoder: decoder
            )
            return .pendingSteerLeftover(payload?.text ?? "")
        case "stream_end":
            return .streamEnd
        case "cancel":
            return .cancelled
        case "error", "apperror":
            // "apperror" is one of the four socket-closing frames (stream_end, cancel,
            // error, apperror). The docs describe its payload as {error, type, session,
            // terminal_state?} while the pinned upstream emits {message, type, hint,
            // details, …}; decoding both `error` and `message` covers either shape.
            // Mapping it onto `.error` reuses the existing terminal error path
            // (surface the message, finish the stream) unchanged.
            guard let payload = decodePayload(ErrorPayload.self, eventType: eventType, from: eventData, decoder: decoder) else {
                return .error(String(localized: "The stream returned a malformed error event."))
            }
            return .error(payload.error ?? payload.message ?? String(localized: "The stream returned an error."))
        default:
            logger.debug("Ignoring unknown SSE event type '\(eventType, privacy: .public)'.")
            return .ignored
        }
    }

    private static func decodePayload<Payload: Decodable>(
        _ type: Payload.Type,
        eventType: String,
        from data: Data,
        decoder: JSONDecoder
    ) -> Payload? {
        do {
            return try decoder.decode(type, from: data)
        } catch {
            logDecodeFailure(eventType: eventType, payloadName: String(describing: type), error: error, data: data)
            return nil
        }
    }

    private static func logInvalidJSONIfNeeded(eventType: String, payloadName: String, data: Data) {
        do {
            _ = try JSONSerialization.jsonObject(with: data)
        } catch {
            logDecodeFailure(eventType: eventType, payloadName: payloadName, error: error, data: data)
        }
    }

    private static func logDecodeFailure(eventType: String, payloadName: String, error: Error, data: Data) {
        logger.debug(
            """
            Failed to decode SSE event '\(eventType, privacy: .public)' as \(payloadName, privacy: .public) \
            (\(data.count, privacy: .public) bytes): \(String(describing: error), privacy: .public)
            """
        )
    }
}

private extension TitleStreamEvent {
    init() {
        sessionId = nil
        title = nil
    }
}

private extension ToolStreamEvent {
    init() {
        eventType = nil
        name = nil
        preview = nil
        args = nil
        duration = nil
        isError = nil
        stableID = nil
    }
}

private extension String {
    var nonEmptyToolStreamID: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private final class SSEEventHandler: EventHandler {
    private let onEventID: @MainActor (String) -> Void
    private let onEvent: @MainActor (SSEEvent) -> Void
    private let onClosedHandler: @MainActor () -> Void

    init(
        onEventID: @escaping @MainActor (String) -> Void,
        onEvent: @escaping @MainActor (SSEEvent) -> Void,
        onClosed: @escaping @MainActor () -> Void
    ) {
        self.onEventID = onEventID
        self.onEvent = onEvent
        self.onClosedHandler = onClosed
    }

    func onOpened() {}

    /// Also called for our own `stop()`; `SSEClient` drops that one because the
    /// connection is no longer current by the time it reaches the main actor.
    func onClosed() {
        Task { @MainActor in
            onClosedHandler()
        }
    }

    func onMessage(eventType: String, messageEvent: MessageEvent) {
        let event = SSEEventDecoder.decode(eventType: eventType, data: messageEvent.data)

        Task { @MainActor in
            let eventID = messageEvent.lastEventId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !eventID.isEmpty {
                onEventID(eventID)
            }
            onEvent(event)
        }
    }

    func onComment(comment _: String) {
        Task { @MainActor in
            onEvent(.heartbeat)
        }
    }

    func onError(error: Error) {
        // `.proceed` on a clean close lands here too; the library reopens it.
        guard !(error is StreamClosedByServerError) else { return }
        Task { @MainActor in
            onEvent(.transportError(error.localizedDescription))
        }
    }
}

private struct TokenPayload: Decodable {
    let text: String?
}

private struct ReasoningPayload: Decodable {
    let text: String?
}

private struct ErrorPayload: Decodable {
    let error: String?
    let message: String?
}

struct DoneStreamEvent: Equatable {
    let usage: ContextWindowSnapshot?
    let session: SessionDetail?

    init(usage: ContextWindowSnapshot? = nil, session: SessionDetail? = nil) {
        self.usage = usage
        self.session = session
    }
}

private struct DonePayload: Decodable {
    let event: DoneStreamEvent

    enum CodingKeys: String, CodingKey {
        case usage
        case session
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        event = DoneStreamEvent(
            usage: try Self.decodeUsage(from: container),
            session: try Self.decodeSession(from: container)
        )
    }

    private static func decodeUsage(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> ContextWindowSnapshot? {
        guard container.contains(.usage) else {
            return nil
        }

        return try container.decodeIfPresent(ContextWindowSnapshot.self, forKey: .usage)
    }

    private static func decodeSession(from container: KeyedDecodingContainer<CodingKeys>) throws -> SessionDetail? {
        guard container.contains(.session),
              let value = try container.decodeIfPresent(JSONValue.self, forKey: .session)
        else {
            return nil
        }

        let data = try JSONEncoder().encode(value)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(SessionDetail.self, from: data)
    }
}

private struct PendingSteerLeftoverPayload: Decodable {
    let text: String?
}
