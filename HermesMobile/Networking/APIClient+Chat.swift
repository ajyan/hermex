import Foundation

extension APIClient {
    func startChat(
        sessionID: String,
        message: String,
        workspace: String?,
        model: String?,
        modelProvider: String? = nil,
        profile: String? = nil,
        explicitModelPick: Bool = false,
        attachments: [JSONValue]? = nil,
        traceparent: String? = nil
    ) async throws -> ChatStartResponse {
        try await send(
            endpoint: .chatStart,
            method: "POST",
            body: ChatStartRequest(
                sessionId: sessionID,
                message: message,
                workspace: workspace,
                model: model,
                modelProvider: modelProvider,
                profile: profile,
                explicitModelPick: explicitModelPick ? true : nil,
                attachments: attachments
            ),
            extraHeaders: traceparent.map { ["traceparent": $0] } ?? [:]
        )
    }

    nonisolated func chatStreamURL(streamID: String, replayAfterSeq: Int? = nil) -> URL {
        Endpoint.chatStream(streamID: streamID, replayAfterSeq: replayAfterSeq).url(relativeTo: baseURL)
    }

    nonisolated func sessionEventsURL(sessionID: String) -> URL {
        Endpoint.sessionEvents(sessionID: sessionID).url(relativeTo: baseURL)
    }

    func cancelChat(streamID: String) async throws -> ChatCancelResponse {
        try await send(endpoint: .chatCancel(streamID: streamID), method: "GET")
    }

    /// Status probes run inside the reconnect retry budget (#537), so they use a
    /// short explicit timeout instead of the 60s session default.
    private static let chatStreamStatusTimeout: TimeInterval = 10

    func chatStreamStatus(streamID: String) async throws -> ChatStreamStatusResponse {
        try await send(
            endpoint: .chatStreamStatus(streamID: streamID),
            method: "GET",
            timeout: Self.chatStreamStatusTimeout
        )
    }

    func approvalPending(sessionID: String) async throws -> ApprovalPendingResponse {
        try await send(endpoint: .approvalPending(sessionID: sessionID), method: "GET")
    }

    nonisolated func approvalStreamURL(sessionID: String) -> URL {
        Endpoint.approvalStream(sessionID: sessionID).url(relativeTo: baseURL)
    }

    func respondApproval(
        sessionID: String,
        choice: ApprovalChoice,
        approvalID: String?
    ) async throws -> ApprovalRespondResponse {
        try await send(
            endpoint: .approvalRespond,
            method: "POST",
            body: ApprovalRespondRequest(
                sessionId: sessionID,
                choice: choice,
                approvalId: approvalID
            )
        )
    }

    func clarifyPending(sessionID: String) async throws -> ClarificationPendingResponse {
        try await send(endpoint: .clarifyPending(sessionID: sessionID), method: "GET")
    }

    nonisolated func clarifyStreamURL(sessionID: String) -> URL {
        Endpoint.clarifyStream(sessionID: sessionID).url(relativeTo: baseURL)
    }

    func respondClarification(
        sessionID: String,
        response: String,
        clarifyID: String?
    ) async throws -> ClarificationRespondResponse {
        try await send(
            endpoint: .clarifyRespond,
            method: "POST",
            body: ClarificationRespondRequest(
                sessionId: sessionID,
                response: response,
                clarifyId: clarifyID
            )
        )
    }

    /// Puts the pages a turn filed back as they were before it. The server refuses (409) when
    /// every page changed again since, and never touches such a page.
    func undoFiling(sessionID: String, receiptID: String) async throws -> FilingUndoResponse {
        try await send(
            endpoint: .filingUndo,
            method: "POST",
            body: FilingUndoRequest(sessionId: sessionID, receiptId: receiptID)
        )
    }

    /// Takes a `phone_request` for this phone and gets its arguments. The server refuses (409) when another
    /// device has it, it was handled before, or the agent stopped waiting.
    func claimPhoneRequest(sessionID: String, id: String) async throws -> PhoneRequestClaim {
        try await send(endpoint: .phoneClaim, method: "POST", body: PhoneClaimRequest(sessionId: sessionID, id: id))
    }

    /// Tells the waiting agent what the phone did.
    func reportPhoneRequest(_ claim: PhoneRequestClaim, result: JSONValue?, error: String?) async throws {
        let _: PhoneResultResponse = try await send(
            endpoint: .phoneResult,
            method: "POST",
            body: PhoneResultRequest(id: claim.id, token: claim.token, result: result, error: error)
        )
    }

    /// Steers the session's active run and reports what became of the hint.
    /// Never throws: a failed request is a refusal carrying its error.
    func steerChat(sessionID: String, text: String) async -> ChatSteerOutcome {
        let response: ChatSteerResponse
        do {
            response = try await send(
                endpoint: .chatSteer,
                method: "POST",
                body: ChatSteerRequest(sessionId: sessionID, text: text)
            )
        } catch {
            return .refused(transportError: error)
        }

        if response.accepted == true {
            return .delivered
        }
        // Fallback codes from `_handle_chat_steer` (api/streaming.py).
        switch response.fallback {
        case "gateway_steer_queued":
            return .serverQueued
        case "not_running", "stream_dead":
            return .runEnded
        default:
            return .refused(transportError: nil)
        }
    }

    func submitGoal(
        sessionID: String,
        args: String,
        workspace: String?,
        model: String?,
        modelProvider: String?,
        profile: String?
    ) async throws -> GoalSubmissionResponse {
        try await send(
            endpoint: .submitGoal,
            method: "POST",
            body: GoalSubmissionRequest(
                sessionId: sessionID,
                args: args,
                workspace: workspace,
                model: model,
                modelProvider: modelProvider,
                profile: profile
            )
        )
    }

    func startBtw(sessionID: String, question: String) async throws -> BtwStartResponse {
        try await send(
            endpoint: .btw,
            method: "POST",
            body: BtwRequest(sessionId: sessionID, question: question)
        )
    }

    func startBackground(sessionID: String, prompt: String) async throws -> BackgroundStartResponse {
        try await send(
            endpoint: .background,
            method: "POST",
            body: BackgroundRequest(sessionId: sessionID, prompt: prompt)
        )
    }

    func backgroundStatus(sessionID: String) async throws -> BackgroundStatusResponse {
        try await send(endpoint: .backgroundStatus(sessionID: sessionID), method: "GET")
    }
}

private struct ChatStartRequest: Encodable {
    let sessionId: String
    let message: String
    let workspace: String?
    let model: String?
    let modelProvider: String?
    let profile: String?
    let explicitModelPick: Bool?
    let attachments: [JSONValue]?
}

private struct ChatSteerRequest: Encodable {
    let sessionId: String
    let text: String
}

private struct GoalSubmissionRequest: Encodable {
    let sessionId: String
    let args: String
    let workspace: String?
    let model: String?
    let modelProvider: String?
    let profile: String?
}

private struct ApprovalRespondRequest: Encodable {
    let sessionId: String
    let choice: ApprovalChoice
    let approvalId: String?
}

private struct ClarificationRespondRequest: Encodable {
    let sessionId: String
    let response: String
    let clarifyId: String?
}

private struct FilingUndoRequest: Encodable {
    let sessionId: String
    let receiptId: String
}

private struct PhoneClaimRequest: Encodable {
    let sessionId: String
    let id: String
}

private struct PhoneResultRequest: Encodable {
    let id: String
    let token: String
    let result: JSONValue?
    let error: String?
}

private struct PhoneResultResponse: Decodable {
    let ok: Bool?
}

private struct BtwRequest: Encodable {
    let sessionId: String
    let question: String
}

private struct BackgroundRequest: Encodable {
    let sessionId: String
    let prompt: String
}
