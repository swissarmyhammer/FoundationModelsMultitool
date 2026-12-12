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
// **One answerer.** A question goes to one place: the `ToolContext` that the
// calling run captured. `MCPServer.call(name:arguments:)` records it in the
// in-flight table. The request goes to the call that its `_meta.progressToken`
// names, else to the one run that has all the calls in flight; never to a
// guess among several runs (see `callingContext(linkedBy:)`).
// `context.elicit(_:)` suspends the run on the run plane of the session, and
// the question is an item of the Needs Input list of that session. With no
// such context, the server gets `cancel`, with the reason in `_meta`, and a
// log record. Never a throw into the transport. No question goes to a person
// by a way that the list does not see.
//
// **A headless session asks no one.** When the `userPresence` of this actor
// is `.headless`, each request gets `cancel` at once, with
// `RunPlane.noUserPresentReason` under the `reason` key of `_meta`. No run is
// asked. Each decline and each cancel that gives a reason carries it the same
// way. The `userPresence` of this actor is not the user presence of the
// session. When an interactive server in a headless session gets a question
// that `callingContext(linkedBy:)` links to a bound context, the headless run
// plane of that context cancels it with the same reason, at once. In the two
// cases, no elicitation event goes out and no Needs Input item opens.
//
// **A question of an old connection asks no one.** The handler of each
// client carries the connect generation of the attempt that made the client.
// When a disconnect or a newer connect moved the generation, a request that
// the old client still delivers gets `cancel` at once, with
// `oldConnectionQuestionReason` under the `reason` key of `_meta`. No run is
// asked: the question must not open on a run of the new connection.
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
// the `url` of a page that `tools.web` fetches. A request whose `url` does not obey it
// answers `decline`, with `invalidURLReason` under the `reason` key of
// `_meta`, and a log line. No run is asked.
//
// **URL mode is a three-message flow.** The `RunPlane` keeps the run
// suspended after the accept until the flow completes, so the accept reaches
// the wire only after the flow closed. The sink of the run gets the
// elicitation event, and then the completion. A disconnect and each new
// connect end the open URL questions of an older connect generation: each such
// flow answers `cancel`, with `connectionEndedReason` under the `reason` key
// of `_meta`, because its completion can no longer arrive. A URL flow whose
// connection ends before its question opens, because its replacement step
// suspended, gets the same cancel at once: the end of the connection ran
// already, thus nothing could end that flow. A newer URL flow under a wire id
// that an earlier flow still uses ends the earlier flow the same way, with
// `replacedByNewerFlowReason`. Thus a later completion of that id ends the
// newer flow, and each open question has the entry of its wire id.
//
// **A cancel of the handler ends the question.** The swift-sdk client runs
// each request handler in a task of its own. It cancels that task when the
// server cancels the question, and when the client closes; the close waits
// for the end of each handler. Thus the answer ends at once on the cancel,
// and the run plane of the bound context ends the question of the run with a
// cancel that gives `RunPlane.taskCancelledReason`. swift-sdk sends no
// response for a cancelled handler.
//
// **The relay of the completion.** The `DropObservingTransport` of the
// attempt reads each `notifications/elicitation/complete` before the message
// loop of the client does, and awaits `complete(elicitationId:generation:)`
// before it yields the next frame. Thus the completion is in order with the
// other frames of the connection. When an open question of a bound context
// has the wire id in `pendingContextElicitations` and is of the same connect
// generation, the completion goes to `ToolContext.complete(elicitationId:)`
// with the `ToolContext` id that this actor chose for the question. Else the
// completion is ignored, per the spec.
//
// A completion that comes before the accept gives `noPendingElicitation`, and
// the entry stays. A completion after the run ended is ignored: the entry
// left the map when `elicit(_:through:)` returned.

import Foundation
import FoundationModelsExtras
import Logging
import MCP
import Synchronization
import ULID

extension MCPServer {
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
    /// an `ElicitationRequest`, resolves it as the header of this file
    /// states, and encodes the answer back onto the wire.
    ///
    /// In a headless session (``userPresence`` is `.headless`), no person
    /// can answer. The answer is a cancel with `RunPlane.noUserPresentReason`
    /// at once: before the schema decode and the context.
    ///
    /// A request from the client of an old connection gets a cancel with
    /// ``oldConnectionQuestionReason`` at once, also before the schema
    /// decode and the context. The connection is old when
    /// `generation` is not the current ``connectGeneration``: a disconnect or
    /// a newer connect moved the generation, and the old client can still
    /// deliver a request while its teardown runs. Such a question must not
    /// open on a run of the new connection: the completion of
    /// its URL flow can come only on the old transport, whose relay names the
    /// old generation.
    ///
    /// The `typedSource` of the request is `ElicitationSource.mcpServer`
    /// with the ``name`` of this server, the noun that its tools have in
    /// `tools.<name>`, and the `source` text is that name. Thus the host shows
    /// the server as the one that asks, and not the `runCode` tool whose
    /// snippet made the call. `ToolContext.elicit` keeps a typed source that
    /// is set, and a relay keeps the two.
    ///
    /// A cancel of the calling task ends this function at once, also when the
    /// run does not stop on the cancel. The client cancels the task of its
    /// handler when the server cancels the question, and when the client
    /// closes. The close waits for the end of each handler, so a held question
    /// must not hold the close. swift-sdk sends no response for a cancelled
    /// handler, so the result of a cancel does not go to the server. A cancel
    /// that came before this call asks no run. A later cancel reaches the run
    /// of the bound context: `ToolContext.elicit(_:)` ends the question with
    /// a cancel that gives `RunPlane.taskCancelledReason`, the sink of the
    /// question gets the end, the run resumes, and the lease of its call is
    /// work again. A cancel that came before the question goes to the run
    /// opens no question and sends no event: the run plane checks the cancel
    /// in the same step that adds the question, thus no cancel lands between
    /// the check and the add.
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
                message: form.message, elicitationId: ULID(), requestedSchema: requestedSchema, source: name,
                typedSource: .mcpServer(name))
            // A form question of an MCP server is never sensitive, thus the
            // request keeps `sensitive: false`: the MCP specification does
            // not let a server ask for a secret in form mode. A server asks
            // for a secret in URL mode, whose answer has no content here.
            return Self.wireResult(
                of: await resolve(request, urlElicitationId: nil, linkedBy: form._meta, generation: generation))
        case .url(let url):
            // The url obeys the one URL rule of the web capability: an
            // absolute `http` or `https` URL with a host. Thus a relative url or a `javascript`
            // url does not go on to a run.
            guard let link = Fetch.httpURL(url.url) else {
                // The url is content of the server, thus the record holds the
                // wire id of the elicitation and not the url.
                record(
                    .mcpElicitationURLInvalid, level: .warning,
                    metadata: [MultitoolTelemetry.LogMetadataKey.elicitationID.rawValue: "\(url.elicitationId)"])
                return Self.wireResult(of: .decline(reason: Self.invalidURLReason))
            }
            let request = ElicitationRequest(
                message: url.message, elicitationId: ULID(), url: link, source: name, typedSource: .mcpServer(name))
            return Self.wireResult(
                of: await resolve(
                    request, urlElicitationId: url.elicitationId, linkedBy: url._meta, generation: generation))
        }
    }

    // MARK: - The resolution

    /// Resolves `request` through the context of the calling run, else with a
    /// `cancel` that gives the reason.
    ///
    /// - Parameters:
    ///   - request: The decoded request.
    ///   - urlElicitationId: The wire `elicitationId` of a URL-mode request;
    ///     `nil` in form mode.
    ///   - meta: The `_meta` of the request, which can name the call of the
    ///     question by its progress token.
    ///   - generation: The ``connectGeneration`` of the attempt whose client
    ///     got the request.
    /// - Returns: The answer.
    private func resolve(
        _ request: ElicitationRequest, urlElicitationId: String?, linkedBy meta: Metadata?, generation: Int
    ) async -> ElicitationResponse {
        guard let context = callingContext(linkedBy: meta) else {
            return cancelWithNoAnswerer()
        }
        // The call waits only for the answer of the user from here: its
        // lease is not work until the answer came.
        let lease = waitingCallLease(linkedBy: meta, of: context)
        lease?.suspend()
        defer { lease?.resume() }
        guard let urlElicitationId else {
            return await elicit(request, through: context)
        }
        guard
            await openContextElicitation(
                urlElicitationId, request: request, context: context, generation: generation)
        else {
            return cancelFlowAfterConnectionEnd(of: urlElicitationId)
        }
        // The end of an old connection can take the entry out first, and a
        // newer question can then use the same wire id and replace the entry.
        // Thus only the entry of this question leaves the map here.
        defer {
            if pendingContextElicitations[urlElicitationId]?.id == request.elicitationId {
                pendingContextElicitations.removeValue(forKey: urlElicitationId)
            }
        }
        return await elicit(request, through: context)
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
    /// 3. Else `nil`: the server gets a cancel.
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

    /// The cancel of a question that no run can answer, with the reason,
    /// after a log record.
    ///
    /// When two or more calls are in flight and one of them has a context,
    /// the question cannot be linked to one of them: the calls are from
    /// different runs, and the `_meta` named none. Else no call of a run is
    /// in flight.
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

    /// The reason of the cancel of a question that no run can answer.
    static let noAnswererReason = "no run can answer the question"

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
    /// When an earlier URL question still uses `wireId`, the newer question
    /// wins: ``replaceEarlierURLFlows(under:generation:)`` ends the earlier
    /// one, and then the entry of this question goes in. Thus each open
    /// question has an entry, which a completion and the end of its
    /// connection can end.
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

    /// Ends each earlier URL question that still uses `wireId`, before a
    /// newer question takes the id — the replacement step of
    /// ``openContextElicitation(_:request:context:generation:)``.
    ///
    /// This function writes a record with the wire id, and then ends the
    /// earlier question with a cancel that gives
    /// ``replacedByNewerFlowReason``, through
    /// ``endContextElicitations(where:reason:)``, the end step that the end of
    /// a connection uses too. The completion of the earlier flow did not come,
    /// and a later completion of that id ends the newer flow. Thus no earlier
    /// flow stays open with nothing to end it.
    ///
    /// The end of an open question suspends, and a further flow under the
    /// same id can come during that end. Thus the step repeats until no flow
    /// uses the id. Then the caller adds the entry of the newer flow with no
    /// suspension between, thus no flow is lost from the map.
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
        while generation == connectGeneration, pendingContextElicitations[wireId] != nil {
            record(
                .mcpElicitationWireIdInUse, level: .warning,
                metadata: [MultitoolTelemetry.LogMetadataKey.elicitationID.rawValue: "\(wireId)"])
            await endContextElicitations(
                where: { openWireId, _ in openWireId == wireId }, reason: Self.replacedByNewerFlowReason)
        }
        return generation == connectGeneration
    }

    /// The cancel of a URL flow whose connection ended before this actor
    /// could open its question, after a log record with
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

    /// Suspends the calling run on `request` through `context`.
    ///
    /// A cancel of the calling task ends the question in the run plane, and
    /// the answer is the cancel of ``answerThroughRun(_:)``.
    ///
    /// - Parameters:
    ///   - request: The decoded request.
    ///   - context: The context of the calling run.
    /// - Returns: The user's answer.
    private func elicit(_ request: ElicitationRequest, through context: ToolContext) async -> ElicitationResponse {
        await answerThroughRun { try await context.elicit(request) }
    }

    /// The answer that `ask` gives, or a cancel when `ask` throws.
    ///
    /// `ToolContext.elicit(_:)` throws `CancellationError` when the calling
    /// task is cancelled: the client cancelled the handler of the question.
    /// That throw answers `cancel` with ``handlerCancelledReason``, the
    /// reason of the cancel of ``answerElicitation(parameters:generation:)``.
    /// It is not a failure, thus it writes no log record here. Each other
    /// throw answers `cancel` with ``runFailedReason`` rather than an error
    /// into the transport.
    ///
    /// Internal, for `@testable import`: a test gives a question that throws
    /// to this function, and a task that is cancelled before it asks.
    ///
    /// - Parameter ask: The question to the calling run.
    /// - Returns: The answer of `ask`, or the cancel of its throw.
    func answerThroughRun(
        _ ask: @Sendable () async throws -> ElicitationResponse
    ) async -> ElicitationResponse {
        do {
            return try await ask()
        } catch is CancellationError {
            return .cancel(reason: Self.handlerCancelledReason)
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
    /// and the answer of ``answerThroughRun(_:)`` when the question of a
    /// bound run throws `CancellationError`.
    /// swift-sdk sends no response for a cancelled handler, so this reason
    /// does not go to the server. The question of a bound run ends in its run
    /// plane with `RunPlane.taskCancelledReason`, thus its run and its sink
    /// get that reason, not this one.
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

    // MARK: - The end of a URL flow

    /// The reason of the cancel that ends an open URL flow when its
    /// connection ends — see ``endOldContextElicitations()``. A URL flow
    /// whose connection ended before this actor could open its question gets
    /// the same reason — see ``cancelFlowAfterConnectionEnd(of:)``.
    static let connectionEndedReason = "the connection to the MCP server ended before the URL flow completed"

    /// The reason of the cancel that ends an open URL flow when a newer URL
    /// flow uses the same wire id — see
    /// ``openContextElicitation(_:request:context:generation:)``.
    static let replacedByNewerFlowReason = "a newer URL flow used the same elicitation id"

    /// Ends the URL-mode flow named `elicitationId`. The host calls this when
    /// the out-of-band interaction ends, and the relay of
    /// `notifications/elicitation/complete` calls it too.
    ///
    /// An open question of a bound `ToolContext` of the current connect
    /// generation completes through that context. Else the id is ignored, per
    /// the spec.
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

    /// Ends each open URL-mode question of a bound context whose connect
    /// generation is older than ``connectGeneration``, with a cancel that
    /// gives ``connectionEndedReason``, and takes its entry out of
    /// ``pendingContextElicitations``.
    ///
    /// `complete(elicitationId:generation:)` drops a completion of an old
    /// generation, thus the flow of such a question can never complete.
    /// `disconnect()` and each new connect move the generation first, and
    /// then each calls this. The end goes through `ToolContext.endElicitation(_:with:)`: the sink of the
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
