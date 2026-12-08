// `MCPServer+Elicitation` — the passthrough of a server-initiated
// `elicitation/create` to the one elicitation machinery of
// FoundationModelsExtras, and the relay of
// `notifications/elicitation/complete`.
//
// eventplan.md § "Phases", phase 4: "The `ElicitationCoordinator` protocol
// becomes the host seam of `ToolContext.elicit`, URL mode included." The
// sibling's `ElicitationCoordinator` and `MCPElicitationTool` are gone.
// The `ElicitationRequest` / `ElicitationResponse` pair and the `RunPlane` of
// FoundationModelsExtras are the one machinery; this file decodes the wire request
// into the first, and encodes the second back onto the wire.
//
// **Three answerers, one order.** A question needs an answerer, and the verb
// is a plain `Tool` that must work on a bare `LanguageModelSession` too:
//
// 1. The `ToolContext` the calling run captured — `MCPServer.call(name:arguments:)`
//    records it in the in-flight table. The request goes to the call that
//    its `_meta.progressToken` names, else to the one run that has all the
//    calls in flight; never to a guess among several runs (see
//    `callingContext(linkedBy:)`). `context.elicit(_:)` suspends the run on
//    the run plane of the session. The answer is not held.
// 2. Else the host's `elicitationHandler` — the bare-session path. Apple's
//    tool call holds the turn while the user answers: the ordinary cost of a
//    plain tool on a plain session.
// 3. Else `cancel` to the server, with the reason in `_meta`, and a log
//    record. Never a throw into the transport.
//
// A bound context wins when present, so a Router host never sets the handler.
//
// **A headless session asks no one.** When the `userPresence` of this actor
// is `.headless`, each request gets `cancel` at once, with
// `RunPlane.noUserPresentReason` under the `reason` key of `_meta`. The
// three answerers are not asked. Each decline and each cancel that gives a
// reason carries it the same way.
//
// **A question of an old connection asks no one.** The handler of each
// client carries the connect generation of the attempt that made the client.
// When a disconnect or a newer connect moved the generation, a request that
// the old client still delivers gets `cancel` at once, with
// `oldConnectionQuestionReason` under the `reason` key of `_meta`. The three
// answerers are not asked: the question must not open on a run or on the
// handler of the new connection.
//
// **The restricted form schema.** eventplan.md: "Our boundary enforces the
// restricted form schema for each elicitor." The wire schema is decoded by
// the `ElicitationRequestedSchema` of FoundationModelsExtras, which refuses a
// nested object and every type outside the subset; a request that fails that
// decode answers `decline`, with `schemaOutsideTheSubsetReason` under the
// `reason` key of `_meta`, and a log line.
//
// **The URL rule.** The `url` of a URL-mode request must be an absolute
// `http` or `https` URL with a host — `Fetch.httpURL(_:)`, the same rule as
// the `url` of an `elicit()` request. A request whose `url` does not obey it
// answers `decline`, with `invalidURLReason` under the `reason` key of
// `_meta`, and a log line. The context and the host's handler are not asked.
//
// **URL mode is a three-message flow**, and both answerers hold the accept
// until the flow ends. Under a context, the `RunPlane` keeps the run
// suspended after the accept until the flow completes, so the accept reaches
// the wire only after the flow closed. Under the handler, this actor holds
// the accept the same way until `complete(elicitationId:)`. A disconnect and
// each new connect end the held accepts of the handler, and the open
// questions of a context of an older connect generation: each such flow
// answers `cancel`, with `connectionEndedReason` under the `reason` key of
// `_meta`, because its completion can no longer arrive. A URL flow whose
// connection ends before this actor holds the flow or opens its question —
// an accept that the handler returns late, or a question whose replacement
// step suspended — gets the same cancel at once: the end of the connection
// ran already, thus nothing could end that flow. A newer URL flow
// under a wire id that an earlier flow still uses ends the earlier flow the
// same way, with `replacedByNewerFlowReason`. The two flows can be of
// either kind: a held flow of the handler, or an open question of a
// context. Thus a later completion of that id ends the newer flow, a held
// flow never sends `accept` when its completion did not come, and each open
// question of a context has the entry of its wire id.
//
// **A cancel of the handler ends the question.** The swift-sdk client runs
// each request handler in a task of its own. It cancels that task when the
// server cancels the question, and when the client closes; the close waits
// for the end of each handler. Thus the answer ends at once on the cancel,
// and the question ends where it is held: the run of a bound context gets a
// cancel with `handlerCancelledReason`, the host's handler gets the cancel of
// its task, and a held URL flow of the handler ends. swift-sdk sends no
// response for a cancelled handler.
//
// **The relay of the completion.** The `DropObservingTransport` of the
// attempt reads each `notifications/elicitation/complete` before the message
// loop of the client does, and awaits `complete(elicitationId:generation:)`
// before it yields the next frame. Thus the completion is in order with the
// other frames of the connection. That function ends the flow in this order:
//
// 1. A held accept of the handler, keyed by the wire id.
// 2. An open question of a bound context, keyed by the wire id in
//    `pendingContextElicitations` and of the same connect generation: the
//    completion goes to `ToolContext.complete(elicitationId:)` with the
//    `ToolContext` id that this actor chose for the question.
// 3. Else the completion is ignored, per the spec.
//
// A completion that comes before the accept gives `noPendingElicitation`, and
// the entry stays. A completion after the run ended is ignored: the entry
// left the map when `elicit(_:through:)` returned. `complete(elicitationId:)`
// is the one end of a held flow, whether the host calls it or the relay does.

import Foundation
import FoundationModelsExtras
import Logging
import MCP
import Synchronization
import ULID

extension MCPServer {
    /// The host's answerer for a bare session — case 2 of the resolution
    /// order in the header of this file. Never called while a `ToolContext`
    /// is bound around the call the request belongs to.
    public typealias ElicitationHandler = @Sendable (ElicitationRequest) async -> ElicitationResponse

    // MARK: - The handler the client calls

    /// Registers the `elicitation/create` handler on `client`, the new client
    /// of one connect attempt — the one registration `setupHandlers(on:generation:)`
    /// makes for a request, beside the notification handlers.
    ///
    /// `[weak self]`, as `registerNotificationHandler(_:on:handler:)`
    /// captures: the client retains the closure, and this actor retains the
    /// client. A request that arrives after this actor is gone answers
    /// `cancel` with ``hostGoneReason``, so the server never waits on a host
    /// that no longer exists.
    ///
    /// Each question of `client` carries `generation`, the connect generation
    /// of the attempt that made `client` — see
    /// ``answerElicitation(parameters:generation:)``.
    ///
    /// - Parameters:
    ///   - client: The client to register the handler on.
    ///   - generation: The ``connectGeneration`` of the attempt that made
    ///     `client`.
    func registerElicitationHandler(on client: MCP.Client, generation: Int) async {
        await client.withElicitationHandler { [weak self] parameters in
            guard let self else {
                return MCPServer.wireResult(of: .cancel(reason: MCPServer.hostGoneReason))
            }
            return await self.answerElicitation(parameters: parameters, generation: generation)
        }
    }

    /// Answers one `elicitation/create`: decodes the wire request into
    /// an `ElicitationRequest`, resolves it in the order the header of
    /// this file states, and encodes the answer back onto the wire.
    ///
    /// In a headless session (``userPresence`` is `.headless`), no person
    /// can answer. The answer is a cancel with `RunPlane.noUserPresentReason`
    /// at once: before the schema decode, the context and the host's
    /// handler.
    ///
    /// A request from the client of an old connection gets a cancel with
    /// ``oldConnectionQuestionReason`` at once, also before the schema
    /// decode, the context and the host's handler. The connection is old when
    /// `generation` is not the current ``connectGeneration``: a disconnect or
    /// a newer connect moved the generation, and the old client can still
    /// deliver a request while its teardown runs. Such a question must not
    /// open on a run or a handler of the new connection: the completion of
    /// its URL flow can come only on the old transport, whose relay names the
    /// old generation.
    ///
    /// The `source` of the request is the ``name`` of this server, the noun
    /// that its tools have in `tools.<name>`. Thus the host shows the server
    /// as the one that asks, and not the `runCode` tool whose snippet made
    /// the call. A relay keeps a `source` that is set.
    ///
    /// A cancel of the calling task ends this function at once, also when the
    /// answerer does not stop on the cancel. The client cancels the task of its
    /// handler when the server cancels the question, and when the client
    /// closes. The close waits for the end of each handler, so a held question
    /// must not hold the close. swift-sdk sends no response for a cancelled
    /// handler, so the result of a cancel does not go to the server. A cancel
    /// that came before this call starts no answerer. A later cancel reaches
    /// the answerer, and ends the question there:
    ///
    /// - The run of a bound context gets a cancel through
    ///   `ToolContext.endElicitation(_:with:)`: the sink of the question gets
    ///   the end, the run resumes, and the lease of its call is work again.
    ///   A cancel that came before the question goes to the run opens no
    ///   question. One gap stays: a cancel between that check and the add of
    ///   the question in the run plane does not find the question, and then
    ///   the question stays open until the run ends it. Only
    ///   `RunPlane.awaitAnswer` of FoundationModelsExtras can close this gap,
    ///   with a check of the cancel when it adds the question.
    /// - The host's handler gets the cancel of its task. A handler that does
    ///   not stop on it ends later, and its answer has no effect.
    /// - A URL flow that this actor holds for the host's handler ends: it
    ///   leaves ``pendingHostElicitations``, thus a later completion of its
    ///   wire id is ignored, and a newer flow can use the id.
    ///
    /// Each cancel writes a log record.
    ///
    /// - Parameters:
    ///   - parameters: The request as the server sent it — form mode with a
    ///     `requestedSchema`, or URL mode with a `url` and an
    ///     `elicitationId`.
    ///   - generation: The ``connectGeneration`` of the attempt whose client
    ///     got the request.
    /// - Returns: The result the server reads.
    func answerElicitation(
        parameters: CreateElicitation.Parameters, generation: Int
    ) async -> CreateElicitation.Result {
        let cancelResult = Self.wireResult(of: .cancel(reason: Self.handlerCancelledReason))
        // The answer of the work, or the cancel: the first one ends the wait.
        // The work starts in the wait, thus a cancel that came before starts
        // no work. The wait goes in its slot before the check of the cancel,
        // thus a later cancel finds it. A cancel before the store of the work
        // finds no work, thus the check after the store cancels the work.
        let slots = Mutex<(first: SingleResume<CreateElicitation.Result, Never>?, work: Task<Void, Never>?)>(
            (nil, nil))
        let answer = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<CreateElicitation.Result, Never>) in
                let first = SingleResume(continuation)
                slots.withLock { $0.first = first }
                guard !Task.isCancelled else {
                    first.resume(with: .success(cancelResult))
                    return
                }
                let work = Task {
                    first.resume(with: .success(await self.resolveAnswer(parameters: parameters, generation: generation)))
                }
                slots.withLock { $0.work = work }
                // A cancel between the check above and the store read no
                // work to cancel, thus this cancels the work itself.
                if Task.isCancelled {
                    work.cancel()
                }
            }
        } onCancel: {
            let (first, work) = slots.withLock { $0 }
            first?.resume(with: .success(cancelResult))
            work?.cancel()
        }
        if Task.isCancelled {
            record(.mcpElicitationHandlerCancelled, level: .debug)
        }
        return answer
    }

    /// Answers one `elicitation/create` as ``answerElicitation(parameters:generation:)``
    /// states, with no race against a cancel.
    ///
    /// - Parameters:
    ///   - parameters: The request as the server sent it.
    ///   - generation: The ``connectGeneration`` of the attempt whose client
    ///     got the request.
    /// - Returns: The result the server reads.
    private func resolveAnswer(
        parameters: CreateElicitation.Parameters, generation: Int
    ) async -> CreateElicitation.Result {
        guard userPresence == .interactive else {
            record(.mcpElicitationCancelledNoUserPresent, level: .debug)
            return Self.wireResult(of: .cancel(reason: RunPlane.noUserPresentReason))
        }
        guard generation == connectGeneration else {
            record(.mcpElicitationCancelledOldConnection, level: .debug)
            return Self.wireResult(of: .cancel(reason: Self.oldConnectionQuestionReason))
        }
        switch parameters {
        case .form(let form):
            guard let requestedSchema = decodeRestrictedSchema(form.requestedSchema) else {
                return Self.wireResult(of: .decline(reason: Self.schemaOutsideTheSubsetReason))
            }
            let request = ElicitationRequest(
                message: form.message, elicitationId: ULID(), requestedSchema: requestedSchema, source: name)
            return Self.wireResult(
                of: await resolve(request, urlElicitationId: nil, linkedBy: form._meta, generation: generation))
        case .url(let url):
            // The url obeys the one URL rule of the web capability, the rule
            // of the url of an `elicit()` request: an absolute `http` or
            // `https` URL with a host. Thus a relative url or a `javascript`
            // url does not go on to the context or the host's handler.
            guard let link = Fetch.httpURL(url.url) else {
                // The url is content of the server, thus the record holds the
                // wire id of the elicitation and not the url.
                record(
                    .mcpElicitationURLInvalid, level: .warning,
                    metadata: [MultitoolTelemetry.LogMetadataKey.elicitationID.rawValue: "\(url.elicitationId)"])
                return Self.wireResult(of: .decline(reason: Self.invalidURLReason))
            }
            let request = ElicitationRequest(message: url.message, elicitationId: ULID(), url: link, source: name)
            return Self.wireResult(
                of: await resolve(
                    request, urlElicitationId: url.elicitationId, linkedBy: url._meta, generation: generation))
        }
    }

    // MARK: - The resolution order

    /// Resolves `request` through the first answerer that stands: the
    /// calling run's context, else the host's handler, else `cancel` with
    /// the reason.
    ///
    /// - Parameters:
    ///   - request: The decoded request.
    ///   - urlElicitationId: The wire `elicitationId` of a URL-mode request,
    ///     which a held accept under the handler is keyed by; `nil` in form
    ///     mode.
    ///   - meta: The `_meta` of the request, which can name the call of the
    ///     question by its progress token.
    ///   - generation: The ``connectGeneration`` of the attempt whose client
    ///     got the request.
    /// - Returns: The answer.
    private func resolve(
        _ request: ElicitationRequest, urlElicitationId: String?, linkedBy meta: Metadata?, generation: Int
    ) async -> ElicitationResponse {
        if let context = callingContext(linkedBy: meta) {
            // The call waits only for the answer of the user from here: its
            // lease is not work until the answer came.
            let lease = waitingCallLease(linkedBy: meta, of: context)
            lease?.suspend()
            defer { lease?.resume() }
            guard let urlElicitationId else {
                return await elicitEndingOnCancel(request, through: context)
            }
            guard
                await openContextElicitation(
                    urlElicitationId, request: request, context: context, generation: generation)
            else {
                return cancelFlowAfterConnectionEnd(of: urlElicitationId)
            }
            // The end of an old connection can take the entry out first, and
            // a newer question can then use the same wire id and replace the
            // entry. Thus only the entry of this question leaves the map here.
            defer {
                if pendingContextElicitations[urlElicitationId]?.id == request.elicitationId {
                    pendingContextElicitations.removeValue(forKey: urlElicitationId)
                }
            }
            return await elicitEndingOnCancel(request, through: context)
        }
        guard let elicitationHandler else {
            return cancelWithNoAnswerer()
        }
        let response = await elicitationHandler(request)
        guard let urlElicitationId, response.action == .accept else {
            return response
        }
        return await awaitHostCompletion(of: urlElicitationId, id: request.elicitationId, generation: generation)
            ?? response
    }

    /// Suspends the calling run on `request` through `context`, as
    /// ``elicit(_:through:)`` does, and ends the question of the run with a
    /// cancel when the calling task is cancelled.
    ///
    /// A task that is cancelled already gets the cancel at once, and the
    /// question does not go to the run: the end of a question that the run
    /// plane does not hold yet finds nothing. A cancel after this check and
    /// before the run plane adds the question does not find it either; see
    /// ``answerElicitation(parameters:generation:)``.
    ///
    /// The run plane waits for the answer in a task of its own, which a
    /// cancel of this task does not end. Thus the cancel ends the question
    /// through `ToolContext.endElicitation(_:with:)`: the sink of the question
    /// gets the end, and the run resumes with the cancel. A question that
    /// already has an answer does not change.
    ///
    /// - Parameters:
    ///   - request: The decoded request.
    ///   - context: The context of the calling run.
    /// - Returns: The answer of the user, or the cancel.
    private func elicitEndingOnCancel(
        _ request: ElicitationRequest, through context: ToolContext
    ) async -> ElicitationResponse {
        guard !Task.isCancelled else {
            return .cancel(reason: Self.handlerCancelledReason)
        }
        return await withTaskCancellationHandler {
            await elicit(request, through: context)
        } onCancel: {
            Task {
                await context.endElicitation(
                    request.elicitationId, with: .cancel(reason: Self.handlerCancelledReason))
            }
        }
    }

    /// The context of the call that a server elicitation belongs to, or
    /// `nil` when no context can answer it. The rules, in order:
    ///
    /// 1. When `meta` has the standard `progressToken` key and the token
    ///    names a call in flight that was made under a context, the context
    ///    of that call.
    /// 2. Else, when all calls in flight were made under the context of one
    ///    run, that context. Thus one call in flight gives its context. A
    ///    token that names no call in flight comes to this rule too.
    /// 3. Else `nil`: the host's handler, or a cancel, answers.
    ///
    /// Two contexts are of one run when their `holdingRunToken` is the same.
    /// That token is the completion token of the run that holds the call,
    /// and each run gets a new one. The session id, the tool name and the op
    /// do not tell two runs apart, because two runs can share them. The
    /// `completionToken` of a context does not tell it either: each inner
    /// `tools.*` call of a `runCode` snippet has its own completion token,
    /// but the snippet runs each of them to completion, thus the `runCode`
    /// run holds each of them. Two inner calls of one snippet come to rule 2,
    /// and the question goes to the `runCode` run. A call that a run mounts
    /// in the background is a run of its own, with its own holding token.
    ///
    /// A server is linked to one of two calls from different runs only when
    /// it echoes the `progressToken` of the call in the `_meta` of
    /// `elicitation/create`. MCP gives no standard link otherwise: stdio has
    /// no wire link from a request to a request, and the swift-sdk does not
    /// use the link of the POST stream of streamable HTTP, because its server
    /// sends requests on the GET stream and its client merges the streams.
    ///
    /// - Parameter meta: The `_meta` of the `elicitation/create`, or `nil`.
    /// - Returns: The context, or `nil`.
    private func callingContext(linkedBy meta: Metadata?) -> ToolContext? {
        if let token = meta?.progressToken, let context = inFlightCalls[Self.requestID(of: token)]?.context {
            return context
        }
        return contextOfTheOneRunInFlight()
    }

    /// The `mcpCall` lease of the call in flight that waits for the answer
    /// to a question of `context`, or `nil` when no one call can be named.
    /// The rules, in order:
    ///
    /// 1. When `meta` has the standard `progressToken` key and the token
    ///    names a call in flight of `context`, the lease of that call.
    /// 2. Else, when one call in flight of the run of `context` holds a
    ///    lease, the lease of that call.
    /// 3. Else `nil`. Two or more calls of the run are in flight, and the
    ///    question does not tell which one waits for the user. Each call
    ///    then stays work, because a call that does not wait for the user
    ///    must not leave the session idle.
    ///
    /// - Parameters:
    ///   - meta: The `_meta` of the `elicitation/create`, or `nil`.
    ///   - context: The context that answers the question.
    /// - Returns: The lease, or `nil`.
    private func waitingCallLease(linkedBy meta: Metadata?, of context: ToolContext) -> BackgroundWork? {
        if let token = meta?.progressToken, let call = inFlightCalls[Self.requestID(of: token)],
            call.context?.holdingRunToken == context.holdingRunToken
        {
            return call.lease
        }
        let leases = inFlightCalls.values
            .filter { $0.context?.holdingRunToken == context.holdingRunToken }
            .compactMap(\.lease)
        return leases.count == 1 ? leases.first : nil
    }

    /// The context of the one run that made each call in flight, or `nil`
    /// when no call is in flight, when a call has no context, or when two
    /// calls are of different runs. Two contexts are of one run when their
    /// `holdingRunToken` is the same — see ``callingContext(linkedBy:)``.
    ///
    /// - Returns: The context, or `nil`.
    private func contextOfTheOneRunInFlight() -> ToolContext? {
        let contexts = inFlightCalls.values.map(\.context)
        guard let first = contexts.first, let context = first,
            contexts.allSatisfy({ $0?.holdingRunToken == context.holdingRunToken })
        else {
            return nil
        }
        return context
    }

    /// The cancel of a question that no context and no handler can answer,
    /// with the reason, after a log record.
    ///
    /// When two or more calls are in flight and one of them has a context,
    /// the question cannot be linked to one of them: the calls are from
    /// different runs, and the `_meta` named none. Else no call of a run is
    /// in flight, and the host has no handler.
    ///
    /// - Returns: The cancel.
    private func cancelWithNoAnswerer() -> ElicitationResponse {
        let callCount = inFlightCalls.count
        let metadata: Logger.Metadata = [MultitoolTelemetry.LogMetadataKey.itemCount.rawValue: "\(callCount)"]
        guard callCount > 1, inFlightCalls.values.contains(where: { $0.context != nil }) else {
            record(.mcpElicitationNoAnswerer, level: .warning, metadata: metadata)
            return .cancel(reason: Self.noAnswererReason)
        }
        record(.mcpElicitationNotLinked, level: .warning, metadata: metadata)
        return .cancel(reason: Self.notLinkedReason(callCount: callCount))
    }

    /// The reason of the cancel of a question that no run and no handler can
    /// answer.
    static let noAnswererReason = "no run and no host handler can answer the question"

    /// The reason of the cancel of a question that cannot be linked to one
    /// of the calls in flight.
    ///
    /// - Parameter callCount: The count of calls in flight.
    /// - Returns: The reason.
    static func notLinkedReason(callCount: Int) -> String {
        "the question cannot be linked to one tool call: \(callCount) calls in flight from different runs"
    }

    /// Adds the URL-mode question `request` of `context` to
    /// ``pendingContextElicitations`` under its wire id, before
    /// `context.elicit(_:)` posts the question. Thus a completion that the
    /// relay reads at any time after the post finds the entry.
    ///
    /// When an earlier URL flow of either kind still uses `wireId` — an open
    /// question of a context, or a held flow of the handler — the newer
    /// question wins, the same rule as ``awaitHostCompletion(of:generation:)``:
    /// ``replaceEarlierURLFlows(under:generation:)`` ends each earlier flow,
    /// and then the entry of this question goes in. Thus each open question
    /// has an entry, which a completion and the end of its connection can
    /// end.
    ///
    /// When the connection of `generation` ended before the entry can go
    /// in, no entry goes in, and the caller must not open the question: the
    /// end of that connection ran already, thus nothing could end the
    /// question.
    ///
    /// - Parameters:
    ///   - wireId: The wire `elicitationId` of the request.
    ///   - request: The decoded request. Its `elicitationId` is the id that
    ///     this actor chose.
    ///   - context: The context of the calling run.
    ///   - generation: The ``connectGeneration`` of the attempt whose client
    ///     got the request. The entry records it, thus only a completion
    ///     that the transport of that attempt relays reaches the question.
    /// - Returns: `true` when the entry went in. `false` when a disconnect or
    ///   a newer connect moved the generation first.
    private func openContextElicitation(
        _ wireId: String, request: ElicitationRequest, context: ToolContext, generation: Int
    ) async -> Bool {
        guard await replaceEarlierURLFlows(under: wireId, generation: generation) else {
            return false
        }
        pendingContextElicitations[wireId] = (context, request.elicitationId, generation)
        return true
    }

    /// Ends each earlier URL flow that still uses `wireId`, before a newer
    /// flow takes the id — the one replacement step of
    /// ``openContextElicitation(_:request:context:generation:)`` and
    /// ``awaitHostCompletion(of:generation:)``.
    ///
    /// The earlier flow can be of either kind, whichever kind the newer flow
    /// is: a held flow of the handler, or an open question of a context.
    /// For each one, this function writes a record with the wire id, and then
    /// ends the flow with a cancel that gives ``replacedByNewerFlowReason``,
    /// through the same end steps that the end of a connection uses:
    /// ``endHeldHostElicitations(where:reason:)`` for a held flow, and
    /// ``endContextElicitations(where:reason:)`` for an open question. The
    /// completion of the earlier flow did not come, and a later completion of
    /// that id ends the newer flow. Thus no earlier flow stays open with
    /// nothing to end it.
    ///
    /// The end of an open question suspends, and a further flow under the
    /// same id can come during that end. Thus the step repeats until no flow
    /// uses the id. Then the caller adds the entry of the newer flow with no
    /// suspension between, thus no flow is lost from the maps.
    ///
    /// A disconnect or a newer connect can also come before this step, or
    /// during the end of an open question. Then the connection of the newer
    /// flow ended, and its end ran already. Thus the step stops at once,
    /// ends no flow, and gives `false`: the newer flow must not take the id,
    /// and an earlier flow that still uses the id is a flow of the new
    /// connection.
    ///
    /// - Parameters:
    ///   - wireId: The wire id that the newer flow takes.
    ///   - generation: The ``connectGeneration`` of the attempt whose client
    ///     got the newer flow.
    /// - Returns: `true` when no flow uses the id and the connection of
    ///   `generation` is still current. `false` when a disconnect or a newer
    ///   connect moved the generation.
    private func replaceEarlierURLFlows(under wireId: String, generation: Int) async -> Bool {
        while generation == connectGeneration,
            pendingHostElicitations[wireId] != nil || pendingContextElicitations[wireId] != nil
        {
            record(
                .mcpElicitationWireIdInUse, level: .warning,
                metadata: [MultitoolTelemetry.LogMetadataKey.elicitationID.rawValue: "\(wireId)"])
            endHeldHostElicitations(where: { $0 == wireId }, reason: Self.replacedByNewerFlowReason)
            await endContextElicitations(
                where: { openWireId, _ in openWireId == wireId }, reason: Self.replacedByNewerFlowReason)
        }
        return generation == connectGeneration
    }

    /// The cancel of a URL flow whose connection ended before this actor
    /// could hold the flow or open its question, after a log record with
    /// the wire id. The end of that connection ran already, thus nothing
    /// could end the flow: the server gets the cancel with
    /// ``connectionEndedReason`` at once.
    ///
    /// - Parameter wireId: The wire id of the flow.
    /// - Returns: The cancel.
    private func cancelFlowAfterConnectionEnd(of wireId: String) -> ElicitationResponse {
        record(
            .mcpElicitationURLFlowAfterConnectionEnd, level: .debug,
            metadata: [MultitoolTelemetry.LogMetadataKey.elicitationID.rawValue: "\(wireId)"])
        return .cancel(reason: Self.connectionEndedReason)
    }

    /// Suspends the calling run on `request` through `context` — case 1.
    ///
    /// - Parameters:
    ///   - request: The decoded request.
    ///   - context: The context of the calling run.
    /// - Returns: The user's answer.
    private func elicit(_ request: ElicitationRequest, through context: ToolContext) async -> ElicitationResponse {
        await answerThroughRun { try await context.elicit(request) }
    }

    /// The answer that `ask` gives, or a cancel when `ask` throws.
    /// `ToolContext.elicit(_:)` never throws today; a throw, should one ever
    /// come, answers `cancel` with ``runFailedReason`` rather than an error
    /// into the transport.
    ///
    /// Internal, for `@testable import`: `ToolContext` is a struct whose
    /// `elicit(_:)` has no path that throws, thus a test reaches the
    /// cancel of a throw only through this function.
    ///
    /// - Parameter ask: The question to the calling run.
    /// - Returns: The answer of `ask`, or the cancel of its throw.
    func answerThroughRun(
        _ ask: @Sendable () async throws -> ElicitationResponse
    ) async -> ElicitationResponse {
        do {
            return try await ask()
        } catch {
            record(
                .mcpElicitationThroughRunFailed, level: .warning,
                metadata: MultitoolTelemetry.errorMetadata(of: error))
            return .cancel(reason: Self.runFailedReason)
        }
    }

    // MARK: - The reasons of the refusals of this actor

    /// The reason of the cancel when the client cancelled the handler of a
    /// question: the answer of ``answerElicitation(parameters:generation:)``,
    /// the end of the question of a bound run, and the end of a held URL flow.
    /// swift-sdk sends no response for a cancelled handler, so this reason
    /// does not go to the server. The run and the sink of the question get it.
    static let handlerCancelledReason = "the client cancelled the handler of the question"

    /// The reason of the cancel of a request that arrives after this actor
    /// is gone — see ``registerElicitationHandler(on:generation:)``.
    static let hostGoneReason = "the host side of the MCP connection no longer exists"

    /// The reason of the cancel of a request that the client of an old
    /// connection delivers after a disconnect or a newer connect moved the
    /// connect generation — see ``answerElicitation(parameters:generation:)``.
    static let oldConnectionQuestionReason = "the connection to the MCP server ended before the question"

    /// The reason of the decline of a form-mode request whose
    /// `requestedSchema` stands outside the restricted subset. The log
    /// record of the decline holds the decode error.
    static let schemaOutsideTheSubsetReason =
        "the requested schema is outside the supported subset of the form schema"

    /// The reason of the decline of a URL-mode request whose `url` is not a
    /// valid URL: not an absolute `http` or `https` URL with a host, the rule
    /// of ``Fetch/httpURL(_:)``.
    static let invalidURLReason = "the url of the URL-mode request is not a valid URL"

    /// The reason of the cancel of a question that the calling run threw on
    /// — see ``answerThroughRun(_:)``. The log record of the cancel holds
    /// the error.
    static let runFailedReason = "the calling run failed to ask the question"

    // MARK: - The URL flow under the handler

    /// The reason of the cancel that ends a held URL flow of the handler, or
    /// an open URL flow of a context, when its connection ends — see
    /// ``endHeldHostElicitations()`` and ``endOldContextElicitations()``. A
    /// URL flow whose connection ended before this actor could hold it or
    /// open its question gets the same reason — see
    /// ``cancelFlowAfterConnectionEnd(of:)``.
    static let connectionEndedReason = "the connection to the MCP server ended before the URL flow completed"

    /// The reason of the cancel that ends a held URL flow of the handler, or
    /// an open URL flow of a context, when a newer URL flow uses the same
    /// wire id — see ``awaitHostCompletion(of:generation:)`` and
    /// ``openContextElicitation(_:request:context:generation:)``.
    static let replacedByNewerFlowReason = "a newer URL flow used the same elicitation id"

    /// Holds a URL-mode accept the handler gave until ``complete(elicitationId:)``
    /// names `elicitationId` — the third message of the flow, on the host's
    /// side — or until the connection of the flow ends.
    ///
    /// When an earlier URL flow of either kind still uses the id — a held
    /// flow of the handler, or an open question of a context — the newer flow
    /// wins, the same rule as
    /// ``openContextElicitation(_:request:context:generation:)``:
    /// ``replaceEarlierURLFlows(under:generation:)`` ends each earlier flow,
    /// and then this actor holds the newer flow. Thus no earlier flow waits
    /// forever, and a held flow never sends an accept with no completion.
    ///
    /// The handler can return the accept after a disconnect or a newer
    /// connect moved the generation. The end of that connection ran
    /// already, thus nothing could end a flow that this actor holds then.
    /// Such a flow gets the cancel with ``connectionEndedReason`` at once,
    /// and this actor does not hold it.
    ///
    /// A task that is cancelled already gets that cancel at once: the flow is
    /// not held, and it does not end an earlier flow under the same wire id.
    /// A later cancel of the calling task ends the hold with a cancel that
    /// gives ``handlerCancelledReason``, and the flow leaves
    /// ``pendingHostElicitations``. Thus a later completion of the wire id is
    /// ignored, and a newer flow can use the id. Only the hold of this flow
    /// ends: a newer flow under the same wire id has a different `id`. The end
    /// writes a log record with the wire id.
    ///
    /// - Parameters:
    ///   - elicitationId: The wire id of the flow.
    ///   - id: The id of the question of the flow, which tells this hold from
    ///     a newer hold under the same wire id.
    ///   - generation: The ``connectGeneration`` of the attempt whose client
    ///     got the request.
    /// - Returns: `nil` when the flow completed, thus the accept goes to the
    ///   server. Else the cancel that ended the flow, which goes to the
    ///   server in place of the accept.
    private func awaitHostCompletion(of elicitationId: String, id: ULID, generation: Int) async -> ElicitationResponse? {
        // A cancelled flow must not end a live earlier flow under the same
        // wire id, thus the check comes before the replacement.
        guard !Task.isCancelled else {
            recordCancelledHold(of: elicitationId)
            return .cancel(reason: Self.handlerCancelledReason)
        }
        guard await replaceEarlierURLFlows(under: elicitationId, generation: generation) else {
            return cancelFlowAfterConnectionEnd(of: elicitationId)
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    // A cancel during the replacement of earlier flows: no hold starts, and the record says so.
                    recordCancelledHold(of: elicitationId)
                    continuation.resume(returning: .cancel(reason: Self.handlerCancelledReason))
                    return
                }
                pendingHostElicitations[elicitationId] = (id: id, continuation: continuation)
                hostElicitationHeldWaiters.resume(where: { $0 == elicitationId }, with: true)
            }
        } onCancel: {
            Task { await self.endCancelledHold(of: elicitationId, id: id) }
        }
    }

    /// Ends the held URL flow of the wire id `elicitationId` with a cancel
    /// that gives ``handlerCancelledReason``, when the hold is the hold of the
    /// question `id`. A no-op when the flow ended before, or when a newer flow
    /// holds the wire id.
    ///
    /// - Parameters:
    ///   - elicitationId: The wire id of the flow.
    ///   - id: The id of the question of the flow.
    private func endCancelledHold(of elicitationId: String, id: ULID) {
        guard pendingHostElicitations[elicitationId]?.id == id else { return }
        endHeldHostElicitations(where: { $0 == elicitationId }, reason: Self.handlerCancelledReason)
        recordCancelledHold(of: elicitationId)
    }

    /// Writes the log record of a URL flow of the host's handler that a cancel
    /// of the handler ended, before its hold or during it.
    ///
    /// - Parameter elicitationId: The wire id of the flow.
    private func recordCancelledHold(of elicitationId: String) {
        record(
            .mcpElicitationURLHoldCancelled, level: .debug,
            metadata: [MultitoolTelemetry.LogMetadataKey.elicitationID.rawValue: "\(elicitationId)"])
    }

    /// Waits until this actor holds the URL-mode flow named `elicitationId`
    /// — the event a test waits on in place of a poll of
    /// ``pendingHostElicitationIds``. Returns at once when the flow is
    /// already held.
    ///
    /// A cancel of the calling task ends the wait, also a cancel that came
    /// before the call. Thus a test that cancels its wait when the flow
    /// ended with no hold leaves no continuation open.
    ///
    /// Internal, for `@testable import`: no product code waits here.
    ///
    /// - Parameter elicitationId: The wire id of the flow.
    /// - Returns: `true` when this actor holds the flow. `false` when a
    ///   cancel ended the wait first.
    @discardableResult
    func waitUntilHostElicitationHeld(elicitationId: String) async -> Bool {
        await TestHookWait.suspend(
            on: self,
            in: { server, access in access(&server.hostElicitationHeldWaiters) },
            detail: elicitationId,
            cancelValue: false,
            resolvedValue: { pendingHostElicitations[elicitationId] != nil ? true : nil },
            didRecord: {
                hostElicitationHeldWaitRecordedWaiters.resume(where: { $0 == elicitationId }, with: ())
            })
    }

    /// Waits until ``hostElicitationHeldWaiters`` records a wait of
    /// ``waitUntilHostElicitationHeld(elicitationId:)`` for `elicitationId` —
    /// the event a test waits on before it cancels that wait. Returns at once
    /// when such a wait is recorded already. A cancel of the calling task
    /// ends the wait, also a cancel that came before the call.
    ///
    /// Internal, for `@testable import`: no product code waits here.
    ///
    /// - Parameter elicitationId: The wire id of the flow that the recorded
    ///   wait waits for.
    func waitUntilHostElicitationHeldWaitIsRecorded(elicitationId: String) async {
        await TestHookWait.suspend(
            on: self,
            in: { server, access in access(&server.hostElicitationHeldWaitRecordedWaiters) },
            detail: elicitationId,
            cancelValue: (),
            resolvedValue: { hostElicitationHeldWaiters.contains(where: { $0 == elicitationId }) ? () : nil })
    }

    /// Ends the URL-mode flow named `elicitationId`. The host calls this when
    /// the out-of-band interaction ends, and the relay of
    /// `notifications/elicitation/complete` calls it too.
    ///
    /// The order is the order of the header of this file: a held accept of
    /// the host's handler goes to the server; else an open question of a
    /// bound `ToolContext` of the current connect generation completes
    /// through that context; else the id is ignored, per the spec.
    ///
    /// - Parameter elicitationId: The wire id of the flow.
    public func complete(elicitationId: String) async {
        await complete(elicitationId: elicitationId, generation: connectGeneration)
    }

    /// Ends the URL-mode flow named `elicitationId` as
    /// ``complete(elicitationId:)`` does, for the connect attempt of
    /// `generation`. The relay of the `DropObservingTransport` of an attempt
    /// calls this with the generation of that attempt. Thus a completion
    /// that an old transport relays does not reach a question of a newer
    /// connection.
    ///
    /// - Parameters:
    ///   - elicitationId: The wire id of the flow.
    ///   - generation: The ``connectGeneration`` of the attempt that read
    ///     the completion.
    func complete(elicitationId: String, generation: Int) async {
        let metadata: Logger.Metadata = [
            MultitoolTelemetry.LogMetadataKey.elicitationID.rawValue: "\(elicitationId)"
        ]
        if let held = pendingHostElicitations.removeValue(forKey: elicitationId) {
            held.continuation.resume(returning: nil)
            return
        }
        guard let open = pendingContextElicitations[elicitationId], open.generation == generation else {
            record(.mcpElicitationCompletionIgnored, level: .debug, metadata: metadata)
            return
        }
        let delivery = await open.context.complete(elicitationId: open.id)
        record(
            .mcpElicitationCompletionRelayed, level: .debug,
            metadata: metadata.merging([
                MultitoolTelemetry.LogMetadataKey.elicitationCompletionDelivery.rawValue: "\(delivery)"
            ]) { wireId, _ in wireId })
    }

    /// Ends each URL-mode flow that the handler accepted and this actor
    /// holds, with a cancel that gives ``connectionEndedReason``. The
    /// handler of each flow then returns that cancel to the server, in place
    /// of the accept.
    ///
    /// A held flow waits for a completion that only its connection can
    /// carry. `disconnect()` and each new connect end that connection, and
    /// each calls this first. Thus no handler waits for ever, and the
    /// teardown of the old client, which waits for its handlers, can end.
    func endHeldHostElicitations() {
        endHeldHostElicitations(where: { _ in true }, reason: Self.connectionEndedReason)
    }

    /// Ends each held URL-mode flow of the handler whose wire id `isEnded`
    /// selects, with a cancel that gives `reason` — the one end step of a
    /// held flow. ``endHeldHostElicitations()`` selects each flow, and
    /// ``replaceEarlierURLFlows(under:generation:)`` selects the flow of one
    /// wire id.
    ///
    /// The selected flows leave ``pendingHostElicitations`` before the first
    /// resume. Thus no completion can reach a flow that this call ends.
    ///
    /// - Parameters:
    ///   - isEnded: Gives `true` for the wire id of each flow to end.
    ///   - reason: The reason of the cancel.
    private func endHeldHostElicitations(where isEnded: (_ wireId: String) -> Bool, reason: String) {
        let ended = pendingHostElicitations.filter { isEnded($0.key) }
        for wireId in ended.keys {
            pendingHostElicitations.removeValue(forKey: wireId)
        }
        for held in ended.values {
            held.continuation.resume(returning: .cancel(reason: reason))
        }
    }

    /// Ends each open URL-mode question of a bound context whose connect
    /// generation is older than ``connectGeneration``, with a cancel that
    /// gives ``connectionEndedReason``, and takes its entry out of
    /// ``pendingContextElicitations``.
    ///
    /// `complete(elicitationId:generation:)` drops a completion of an old
    /// generation, thus the flow of such a question can never complete.
    /// `disconnect()` and each new connect move the generation first, and
    /// then each calls this, after ``endHeldHostElicitations()``. The end goes
    /// through `ToolContext.endElicitation(_:with:)`: the sink of the
    /// question gets the end, and the run then gets the cancel with its
    /// reason. Thus the handler of the question returns that cancel to the
    /// server. The entries leave the map before the first end, thus no
    /// completion can reach them during the ends.
    func endOldContextElicitations() async {
        let generation = connectGeneration
        await endContextElicitations(
            where: { _, entryGeneration in entryGeneration < generation }, reason: Self.connectionEndedReason)
    }

    /// Ends each open URL-mode question of a bound context whose wire id and
    /// connect generation `isEnded` selects, with a cancel that gives
    /// `reason` — the one end step of an open question.
    /// ``endOldContextElicitations()`` selects each question of an older
    /// generation, and ``replaceEarlierURLFlows(under:generation:)`` selects
    /// the question of one wire id.
    ///
    /// The end goes through `ToolContext.endElicitation(_:with:)`. The
    /// selected entries leave ``pendingContextElicitations`` before the first
    /// end, thus no completion can reach them during the ends.
    ///
    /// - Parameters:
    ///   - isEnded: Gives `true` for the wire id and the connect generation
    ///     of each question to end.
    ///   - reason: The reason of the cancel.
    private func endContextElicitations(
        where isEnded: (_ wireId: String, _ generation: Int) -> Bool, reason: String
    ) async {
        let ended = pendingContextElicitations.filter { isEnded($0.key, $0.value.generation) }
        for wireId in ended.keys {
            pendingContextElicitations.removeValue(forKey: wireId)
        }
        for open in ended.values {
            await open.context.endElicitation(open.id, with: .cancel(reason: reason))
        }
    }

    /// The wire ids of the URL-mode flows the handler accepted and this actor
    /// still holds — what a test reads to know a flow is held.
    var pendingHostElicitationIds: [String] {
        Array(pendingHostElicitations.keys)
    }

    // MARK: - The wire shapes

    /// Decodes the wire `requestedSchema` into the restricted subset of
    /// FoundationModelsExtras, or logs why it stands outside it and returns
    /// `nil`.
    ///
    /// The wire schema is re-encoded as JSON and read by the decoder of
    /// `ElicitationRequestedSchema`, so this boundary enforces exactly the subset every other
    /// elicitor does.
    ///
    /// - Parameter schema: The schema the server sent.
    /// - Returns: The restricted schema, or `nil`.
    private func decodeRestrictedSchema(_ schema: Elicitation.RequestSchema) -> ElicitationRequestedSchema? {
        do {
            let encoded = try JSONEncoder().encode(schema)
            return try JSONDecoder().decode(ElicitationRequestedSchema.self, from: encoded)
        } catch {
            record(
                .mcpElicitationSchemaDeclined, level: .warning,
                metadata: MultitoolTelemetry.errorMetadata(of: error))
            return nil
        }
    }

    /// The key of the reason in the `_meta` of a decline or a cancel on the
    /// wire. It is the same key as `ACPClient.elicitationReasonMetaKey` of
    /// FoundationModelsACPClient, thus the two sides of an agent read one
    /// key.
    static let elicitationReasonMetaKey = "reason"

    /// Encodes an answer as the `CreateElicitation.Result` the server reads.
    ///
    /// A decline or a cancel that gives a reason carries it in `_meta`,
    /// under ``elicitationReasonMetaKey``. One with no reason has no `_meta`.
    ///
    /// - Parameter response: The answer.
    /// - Returns: The wire result.
    static func wireResult(of response: ElicitationResponse) -> CreateElicitation.Result {
        switch response.action {
        case .accept:
            return CreateElicitation.Result(
                action: .accept, content: response.content.map { $0.mapValues(wireValue) })
        case .decline:
            return CreateElicitation.Result(action: .decline, _meta: reasonMetadata(of: response))
        case .cancel:
            return CreateElicitation.Result(action: .cancel, _meta: reasonMetadata(of: response))
        }
    }

    /// The `_meta` that carries the reason of `response`.
    ///
    /// - Parameter response: A decline or a cancel.
    /// - Returns: The metadata with the reason under
    ///   ``elicitationReasonMetaKey``, or `nil` when `response` gives no
    ///   reason.
    private static func reasonMetadata(of response: ElicitationResponse) -> Metadata? {
        response.reason.map { Metadata(additionalFields: [elicitationReasonMetaKey: .string($0)]) }
    }

    /// One filled form value on the wire.
    ///
    /// - Parameter value: The answered value.
    /// - Returns: Its wire form.
    private static func wireValue(_ value: ElicitationValue) -> Value {
        switch value {
        case .string(let text):
            return .string(text)
        case .number(let number):
            return .double(number)
        case .boolean(let flag):
            return .bool(flag)
        case .stringArray(let texts):
            return .array(texts.map { .string($0) })
        }
    }
}
