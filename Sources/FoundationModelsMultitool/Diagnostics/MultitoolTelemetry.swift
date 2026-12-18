// The tasks OTel 2 to OTel 7 read these names. This task adds the vocabulary
// before its readers, thus periphery must keep each declaration of the file.
// periphery:ignore:all

/// The telemetry vocabulary of the library target: the span names, the
/// attribute keys, the span event names, the metric names with their dimension
/// keys, the log label, the log metadata keys and the constant log messages.
///
/// Rule 3 of the OpenTelemetry design of 2026-09-28: each package keeps all of
/// its telemetry names in one vocabulary file. No other source file of the
/// library target writes a telemetry name as a string literal. The model is
/// `RouterTelemetry` of FoundationModelsRouter.
///
/// Each name starts with the module name, `FoundationModelsMultitool.`, thus a
/// name of this library stays apart from the names of the host application
/// and of the other packages of the family. No two names are the same.
/// `MultitoolTelemetryTests` reads each name and fails on a name without the
/// prefix and on two equal names. A name here is part of the observable
/// surface of the library: a dashboard, a query or an alert of a host can
/// use it. Thus change a name only as a deliberate break.
///
/// The library uses the telemetry APIs only: `swift-distributed-tracing` for
/// spans, `swift-log` for logs and `swift-metrics` for metrics. It bootstraps
/// no backend. An executable bootstraps the backend. Until one does, each span
/// goes to a no-op tracer, each logger writes through the default handler of
/// swift-log, and each metric does nothing.
///
/// ## No content in the telemetry
///
/// A span attribute, a log message, a log metadata value and a metric
/// dimension value must never carry:
///
/// - prompt text or response text,
/// - tool arguments or tool output,
/// - JS source,
/// - embed input text,
/// - MCP payloads.
///
/// A span and a log record leave the process through the backend of the host,
/// and the library cannot know where that backend sends them. Identifiers,
/// names, counts and sizes are safe. Content is not safe. Thus each key below
/// names an identifier, a name, an outcome, a count or a size.
///
/// `TelemetryContentSafetyTests` is the proof of this rule. It drives a
/// `runCode` call, a `tools.*` call, a JS run that throws, a `searchTools`
/// call, an MCP call and a failed MCP call inside the `TelemetryCapture` of
/// FoundationModelsExtras, with a unique marker as each input and output. It
/// reads each span name, attribute and event, each log message and metadata
/// value, and each metric name and dimension, and it fails on each of them
/// that holds a marker. Each new span, log record or metric of the library
/// must pass that test.
enum MultitoolTelemetry {
    /// The label of each logger of the library target.
    static let logLabel = "FoundationModelsMultitool.log"

    /// The name of each span that the library target opens.
    ///
    /// Each case names one call that can suspend for a long time. The span of
    /// the mounted tool call itself is not in this list: FoundationModelsExtras
    /// opens it with the name `FoundationModelsExtras.tool`, and the spans
    /// here name the work inside that call. Read
    /// `MultitoolTelemetry+Tracing.swift` for why each asynchronous span also
    /// writes an "enter" log record, and for how to read a hang.
    enum SpanName: String, CaseIterable, Sendable {
        /// One `runCode` call: `MultiTool.call(arguments:)`.
        case runCode = "FoundationModelsMultitool.runCode"

        /// One `searchTools` call: `SearchToolsTool.call(arguments:)`.
        case searchTools = "FoundationModelsMultitool.searchTools"

        /// The catalog search of one `searchTools` call. It drives the
        /// selection tier.
        case searchToolsSearch = "FoundationModelsMultitool.searchTools.search"

        /// The sample generation of one `searchTools` call. It drives a
        /// generation session.
        case searchToolsSample = "FoundationModelsMultitool.searchTools.sample"

        /// One inner `tools.*` dispatch of a snippet: `MultiTool.invokeAsync`.
        /// It holds both mounts of the call: the native call, and
        /// `RunBinding.invoke(_:arguments:journalOp:)` when a session binds a
        /// context.
        case toolsDispatch = "FoundationModelsMultitool.tools.dispatch"

        /// One `respond(to:)` call of a sample-snippet session:
        /// `SampleSnippet.respond(to:in:)`. The selection tier makes and
        /// prompts its own sessions inside FoundationModelsRanker, thus
        /// ``searchToolsSearch`` is the span of a selection.
        case agentSessionRespond = "FoundationModelsMultitool.agent_session.respond"

        /// One client call to a tool of an MCP server:
        /// `MCPServer.call(name:arguments:)`.
        case mcpClientCall = "FoundationModelsMultitool.mcp.call"
    }

    /// The key of each attribute that a span of the library target carries.
    ///
    /// A metric dimension that records the same fact uses the same key (see
    /// ``MetricName/dimensionKeys``). Read the no-content rule of
    /// ``MultitoolTelemetry`` before you add a key.
    enum AttributeKey: String, CaseIterable, Sendable {
        /// The model-facing name of a tool: `runCode`, `searchTools`, or the
        /// `noun.verb` of an inner tool.
        case toolName = "FoundationModelsMultitool.tool.name"

        /// The verb of an inner `tools.<noun>.<verb>` call.
        case verb = "FoundationModelsMultitool.tool.verb"

        /// The journal operation of an inner call, when the call has one.
        case operation = "FoundationModelsMultitool.tool.operation"

        /// The noun of an inner `tools.<noun>.<verb>` call.
        case noun = "FoundationModelsMultitool.tool.noun"

        /// The name of an MCP server.
        case serverName = "FoundationModelsMultitool.mcp.server_name"

        /// How a call ended: for example `succeeded`, `failed`, `cancelled`,
        /// `timedOut` or `threw`.
        case outcome = "FoundationModelsMultitool.outcome"

        /// The kind of a failure: for example `transport`, `timeout`,
        /// `isError` or `protocol`.
        case errorKind = "FoundationModelsMultitool.error.kind"

        /// The completion token of the ambient tool call.
        case completionToken = "FoundationModelsMultitool.tool.completion_token"

        /// The largest count of matches that a search can give.
        case searchLimit = "FoundationModelsMultitool.search.limit"

        /// The count of matches that a search gave.
        case matchCount = "FoundationModelsMultitool.search.match_count"

        /// The role of a session: what the library uses it for.
        case sessionRole = "FoundationModelsMultitool.agent_session.role"

        /// The size of a prompt, in characters.
        case promptCharacters = "FoundationModelsMultitool.agent_session.prompt_characters"

        /// The size of the full output of a tool call, in characters. The model
        /// can read less: see `ToolContext.modelTextBudget`.
        case outputCharacters = "FoundationModelsMultitool.tool.output_characters"

        /// The id of an MCP request. For a `tools/call` it is also the
        /// progress token of the request.
        case requestID = "FoundationModelsMultitool.mcp.request_id"

        /// The count of the content blocks of the result of an MCP call.
        case contentCount = "FoundationModelsMultitool.mcp.result.content_count"

        /// The size of the content blocks of the result of an MCP call: the
        /// count of bytes of their JSON encoding.
        case contentBytes = "FoundationModelsMultitool.mcp.result.content_bytes"
    }

    /// Each value that a span of the library target gives under
    /// ``AttributeKey/outcome``.
    ///
    /// A value is not a name of the vocabulary, thus it has no module prefix.
    enum OutcomeValue: String, CaseIterable, Sendable {
        /// The call returned.
        case succeeded

        /// The call threw an error that is not a `CancellationError`.
        case threw

        /// The call threw a `CancellationError`.
        case cancelled

        /// The call returned a result that tells of a failure: for example an
        /// MCP result with `isError` set.
        case failed

        /// The call did not end in its time limit, and it returned a result
        /// that tells of the timeout.
        case timedOut
    }

    /// Each value that a span of the library target gives under
    /// ``AttributeKey/errorKind``.
    ///
    /// A value is not a name of the vocabulary, thus it has no module prefix.
    enum ErrorKindValue: String, CaseIterable, Sendable {
        /// The transport dropped, or the host disconnected it, under the call.
        case transport

        /// The call did not end in its time limit.
        case timeout

        /// The server answered with a result that has `isError` set.
        case isError

        /// The call threw an error that is not a transport error: for example
        /// a JSON-RPC error of the server.
        case protocolError = "protocol"
    }

    /// The name of each span event that the library target records.
    ///
    /// An event marks a thing that occurred during a span, and that is not
    /// a call of its own. Thus it is an event, not a new span.
    enum SpanEventName: String, CaseIterable, Sendable {
        /// The transport of an MCP server dropped under a call. A server
        /// process that stopped, for example before a restart, drops its
        /// transport.
        case mcpTransportDropped = "FoundationModelsMultitool.mcp.transport_dropped"

        /// A connect to an MCP server started under a call: for example a
        /// reconnect, or the restart of a server process.
        case mcpReconnectStarted = "FoundationModelsMultitool.mcp.reconnect_started"
    }

    /// The name of each metric that the library target records.
    ///
    /// FoundationModelsExtras records the metrics of the mounted tool call
    /// (`FoundationModelsExtras.tool.calls` and
    /// `FoundationModelsExtras.tool.duration`): the `runCode` call, the
    /// `searchTools` call, and each inner `tools.*` call that a session
    /// mounts. The metrics here count only what no Extras mount holds, and
    /// each name starts with the prefix of this module. Read
    /// `MultitoolTelemetry+Metrics.swift` for the helpers that record them.
    enum MetricName: String, CaseIterable, Sendable {
        /// The counter of the native inner `tools.*` calls: the calls of a
        /// snippet when no session bound a context, which no Extras mount
        /// holds.
        case toolCalls = "FoundationModelsMultitool.tool.calls"

        /// The timer of the calls that ``toolCalls`` counts.
        case toolDuration = "FoundationModelsMultitool.tool.duration"

        /// The counter of the failed calls to an MCP server.
        case mcpServerErrors = "FoundationModelsMultitool.mcp.server.errors"

        /// The counter of the restarts and the reconnects of an MCP server.
        case mcpServerRestarts = "FoundationModelsMultitool.mcp.server.restarts"

        /// The timer of each run of the JS interpreter.
        case interpreterRunDuration = "FoundationModelsMultitool.interpreter.run.duration"

        /// The keys of the dimensions of this metric, in order.
        ///
        /// Each value set of a dimension is small: tool names, server names,
        /// outcomes and error kinds. No metric has a dimension for a request
        /// id or a completion token, because those sets have no bound.
        var dimensionKeys: [AttributeKey] {
            switch self {
            case .toolCalls, .toolDuration:
                [.toolName, .outcome]
            case .mcpServerErrors:
                [.serverName, .errorKind]
            case .mcpServerRestarts:
                [.serverName]
            case .interpreterRunDuration:
                [.outcome]
            }
        }
    }

    /// The key of each log metadata value that no ``AttributeKey`` names.
    ///
    /// A log record that carries the fact of an attribute (for example the
    /// tool name or the server name) uses the ``AttributeKey`` of that fact.
    /// A log message is a constant text, and each variable value goes into
    /// the metadata under a key. An error goes into the metadata as its type
    /// and its code, never as its description, because a description can
    /// carry content.
    enum LogMetadataKey: String, CaseIterable, Sendable {
        /// The type of an error.
        case errorType = "FoundationModelsMultitool.error.type"

        /// The code of an error.
        case errorCode = "FoundationModelsMultitool.error.code"

        /// The POSIX code of an error, or of the error below it.
        case posixCode = "FoundationModelsMultitool.error.posix_code"

        /// Which file of the output of a shell command an operation was for:
        /// `stdout`, `stderr` or `index`. It is a name, and not a path.
        case shellOutputFile = "FoundationModelsMultitool.shell.output_file"

        /// The operation on a file of the output of a shell command: `make`,
        /// `write` or `read`.
        case shellOutputAction = "FoundationModelsMultitool.shell.output_action"

        /// The name of an MCP method, for example `tools/call`.
        case methodName = "FoundationModelsMultitool.mcp.method"

        /// A size, in bytes.
        case byteCount = "FoundationModelsMultitool.size.bytes"

        /// A count of items.
        case itemCount = "FoundationModelsMultitool.count.items"

        /// A size, in characters. For JS source it is the size only, never
        /// the source.
        case characterCount = "FoundationModelsMultitool.size.characters"

        /// A duration, in whole milliseconds.
        case durationMilliseconds = "FoundationModelsMultitool.duration.ms"

        /// The `tools.*` path that a snippet called and that the catalog does
        /// not have, without its `tools.` prefix. The model makes this name
        /// up. It is a name, not an argument and not a value.
        case imaginedPath = "FoundationModelsMultitool.hint.imagined_path"

        /// What answered an imagined path: `relevance`, `none`, `group`,
        /// `alias` or `top-level`.
        case suggestionTier = "FoundationModelsMultitool.hint.tier"

        /// The catalog paths that the hint of an imagined path names, as an
        /// array of names.
        case suggestedPaths = "FoundationModelsMultitool.hint.suggested_paths"

        /// The type name of the embedder of a ``LogMessage/catalogEmbeddingNotShared``
        /// record. The name is a constant of the host code.
        case embedderType = "FoundationModelsMultitool.search.embedder_type"

        /// Where and why a schema element widened to `any`. The text holds
        /// schema names only: the property path, the `$ref` name or the type
        /// name. It holds no value, no description and no default of the
        /// schema.
        case wideningDetail = "FoundationModelsMultitool.schema.widening"

        /// The number of one connect attempt to an MCP server. The first
        /// attempt is `1`.
        case connectAttempt = "FoundationModelsMultitool.mcp.connect.attempt"

        /// The largest count of connect attempts that the backoff policy of a
        /// connect permits.
        case connectAttemptLimit = "FoundationModelsMultitool.mcp.connect.attempt_limit"

        /// The name that an MCP server gives for itself at `initialize`. It
        /// is a name, not a payload.
        case peerServerName = "FoundationModelsMultitool.mcp.peer_server_name"

        /// The wire id of a URL-mode elicitation.
        case elicitationID = "FoundationModelsMultitool.mcp.elicitation_id"

        /// The delivery of a completion that the server relayed to a bound
        /// `ToolContext`: `completed` or `noPendingElicitation`.
        case elicitationCompletionDelivery = "FoundationModelsMultitool.mcp.elicitation_completion_delivery"
    }

    /// The message of each log record of the library target.
    ///
    /// A message is a constant text. Each variable value of a record goes into
    /// its metadata under a ``LogMetadataKey`` or an ``AttributeKey``. Thus a
    /// reader can find all records of one event with one message, and no
    /// message can carry content. A message is not a name of the vocabulary,
    /// thus it has no module prefix.
    enum LogMessage: String, CaseIterable, Sendable {
        /// One `tools.*` call of a snippet started. Level: `debug`.
        case toolInvocationStarted = "tools invocation started"

        /// One `tools.*` call of a snippet finished. Level: `debug`.
        case toolInvocationFinished = "tools invocation finished"

        /// The arguments of a `tools.*` call failed the validation before the
        /// call. Level: `warning`.
        case toolArgumentValidationFailed = "tools argument validation failed"

        /// The arguments of a `tools.*` call could not be marshaled. Level:
        /// `warning`.
        case toolArgumentMarshalingFailed = "tools argument marshaling failed"

        /// A `tools.*` call threw an error of the tool itself. Level: `error`.
        case toolInvocationFailed = "tools invocation failed"

        /// The check of the host denied a `tools.*` call, which did not run.
        /// Level: `notice`. The record has the name of the tool and the code
        /// of the denial, and no argument.
        case toolInvocationDenied = "tools invocation denied"

        /// A snippet called a `tools.*` path that the catalog does not have.
        /// Level: `notice`. A host collects these records to learn the names
        /// that its model expects.
        case imaginedTool = "imaginedTool"

        /// The search of the hint of an imagined `tools.*` path failed, so the
        /// hint has no guess. Level: `notice`. The record has the imagined path
        /// (a name that the model made up) and the type and code of the error,
        /// and no text of the error.
        case hintSearchFailed = "hint search failed"

        /// The embedder of a session has no `embeddingIdentity`, thus the
        /// vectors of the tool catalog are not shared, and each session embeds
        /// the catalog again. Level: `notice`.
        case catalogEmbeddingNotShared = "catalog embedding not shared"

        /// The token counter of the host failed for the result of a call. The
        /// model then reads the full result. Level: `error`.
        case modelTokenCountFailed = "model token count failed"

        /// The interpreter started one snippet. Level: `debug`.
        case snippetStarted = "runCode snippet started"

        /// The interpreter finished one snippet with a value. Level: `debug`.
        case snippetFinished = "runCode snippet finished"

        /// The interpreter ended one snippet with an error. Level: `debug`.
        case snippetEnded = "runCode snippet ended with an error"

        /// A host function of the interpreter was called after the
        /// interpreter let it go: after the end of its run, or a second time
        /// for one bridge call. No path makes this call. The call fails, and
        /// the snippet sees the error. Level: `error`.
        case hostFunctionUsedAfterRelease = "host function used after its release"

        /// The renderer widened a schema element to `any`. Level: `warning`.
        case schemaWidened = "schema element widened to any"

        /// The git status reader could not read HEAD. The status gives no
        /// branch, and its lists stand. Level: `error`.
        case gitBranchReadFailed = "git branch read failed"

        /// libgit2 could not open the repository of a walk root, or could not
        /// read its file listing. The walk of the files capability then uses
        /// a plain walk of the folder. A folder that no repository contains
        /// is the usual case, and gives no record. Level: `error`.
        case fileListingReadFailed = "file listing read failed"

        /// The file tree of the `files` GraphQL endpoint could not read the
        /// attributes of a file that is still at its path. The item of the
        /// file then has no size and no time of change. A file that went away
        /// during the read gives no record. Level: `error`.
        case fileAttributesReadFailed = "file attributes read failed"

        /// The shared folder watcher could not start the watch of the session
        /// folder of the `files` GraphQL endpoint. The feed then gives no
        /// change of the disk, and each `changes` subscription ends with
        /// `WATCH_NOT_STARTED`. Level: `error`. The record has the type and the code
        /// of the error.
        case filesWatchNotStarted = "files watch not started"

        /// The system refused the marker of the session folder of the `files`
        /// GraphQL endpoint, so no proof of the stream can come: the folder is
        /// "not watched". Its events still come, and the feed still reads the
        /// tree at each of them. Level: `warning`, one time for each feed. The
        /// record has the POSIX code of the refusal under
        /// ``LogMetadataKey/posixCode``.
        case filesFolderNotWatched = "files folder not watched"

        /// The shared folder watcher could not start the watch of the
        /// repository of the `git` GraphQL endpoint. The feed then gives no
        /// change, and each `changes` subscription ends with
        /// `WATCH_NOT_STARTED`. Level: `error`. The record has the type and
        /// the code of the error.
        case gitWatchNotStarted = "git watch not started"

        /// The stream of the watch of the repository of the `git` GraphQL
        /// endpoint ended after it started (the host stopped its folder
        /// watcher). The feed then refuses with `WATCH_ENDED`. Level: `error`.
        case gitWatchEnded = "git watch ended"

        /// A temporary file of a write could not be removed. It stays in the
        /// folder of the written file, and the caller of the write gets its
        /// path. Level: `error`.
        case temporaryFileRemovalFailed = "temporary file removal failed"

        /// The undo of a patch that failed also failed. A part of the patch
        /// stays on the disk, and the caller of the patch gets the cause and
        /// the paths. Level: `error`.
        case patchUndoFailed = "patch undo failed"

        /// The diffs of the `files` GraphQL endpoint could not read a file of
        /// the work tree. The diff then shows the work-tree side of the file
        /// as binary. Level: `error`.
        case diffWorkTreeReadFailed = "diff work tree file read failed"

        /// The `os` verb of the environment capability could not read the
        /// name of the host. The result gives an empty host name, and its
        /// other facts stand. Level: `error`.
        case hostNameReadFailed = "host name read failed"

        /// The report of a `shell` `execute` call is not a JSON object. The
        /// snippet then gets the text of the report and no fields. Level:
        /// `error`.
        case shellReportDecodeFailed = "shell report decode failed"

        /// The files with the output of a shell command could not be made,
        /// written or read. The record has the completion token, the kind of
        /// the file, the action and the codes of the error, and no path. Level:
        /// `error`.
        case shellOutputFileFailed = "shell output file failed"

        /// A rebuild of the surface after a change of an MCP server failed,
        /// and the old surface stays. Level: `warning`.
        case surfaceRebuildFailed = "surfaceRebuildFailed"

        /// One connect attempt to an MCP server succeeded. Level: `info`.
        case mcpConnectAttemptSucceeded = "mcp connect attempt succeeded"

        /// One connect attempt to an MCP server failed, and the backoff policy
        /// can retry it. Level: `warning`.
        case mcpConnectAttemptFailed = "mcp connect attempt failed"

        /// One connect attempt to an MCP server failed with a configuration
        /// error, and no retry follows. Level: `error`.
        case mcpConnectAttemptRefused = "mcp connect attempt failed with a configuration error"

        /// The connect waits for the backoff delay before the next attempt.
        /// Level: `info`.
        case mcpConnectRetryScheduled = "mcp connect retry scheduled"

        /// Each connect attempt that the backoff policy permits failed. Level:
        /// `error`.
        case mcpConnectBackoffExhausted = "mcp connect backoff exhausted"

        /// The task of a connect was cancelled. The connect closes its
        /// transports after this record. Level: `info`.
        case mcpConnectCancelled = "mcp connect cancelled"

        /// A host reconnect of an MCP server succeeded. Level: `info`.
        case mcpReconnected = "mcp server reconnected"

        /// A new connect of an MCP server after an enable failed, and the
        /// server stays off or faulted. Level: `warning`.
        case mcpReconnectAfterEnableFailed = "mcp server reconnect after enable failed"

        /// The `initialize` handshake and the tool discovery of a connect
        /// succeeded. Level: `debug`.
        case mcpServerInitialized = "mcp server initialized"

        /// A connect attempt was replaced or cancelled before it called its
        /// factory, thus it did not start its connect. Level: `warning`.
        case mcpStaleAttemptSkipped = "mcp stale connect attempt skipped"

        /// A connect attempt was replaced, was cancelled or timed out, thus its late
        /// success was discarded. Level: `warning`.
        case mcpStaleSuccessDiscarded = "mcp stale connect success discarded"

        /// A connect attempt was replaced, was cancelled or timed out, thus its late
        /// failure was discarded. Level: `warning`.
        case mcpStaleFailureDiscarded = "mcp stale connect failure discarded"

        /// A connect attempt was replaced, was cancelled or timed out, thus the
        /// transport that its factory gave was discarded. Level: `warning`.
        case mcpStaleTransportDiscarded = "mcp stale transport discarded"

        /// A newer connect replaced a transport, thus the end of the receive
        /// stream of the old transport was ignored. Level: `warning`.
        case mcpStaleStreamEndIgnored = "mcp stale receive stream end ignored"

        /// The `notifications/cancelled` of a call could not be sent. Level:
        /// `warning`.
        case mcpCancelNoticeFailed = "mcp cancel notice failed"

        /// The transport of an MCP server dropped, and each call in flight
        /// failed as lost. Level: `warning`.
        case mcpTransportDropped = "mcp transport dropped"

        /// A URL-mode elicitation was declined because its url is not a URL.
        /// Level: `warning`.
        case mcpElicitationURLInvalid = "mcp url elicitation declined: the url is not valid"

        /// An elicitation through the calling run failed, and the answer is
        /// `cancel`. Level: `warning`.
        case mcpElicitationThroughRunFailed = "mcp elicitation through the calling run failed"

        /// A completion named an elicitation that the server does not hold.
        /// Level: `debug`.
        case mcpElicitationCompletionIgnored = "mcp elicitation completion ignored"

        /// A completion named a URL-mode elicitation that a bound
        /// `ToolContext` answers, and the server relayed it to that context.
        /// The record holds the delivery. Level: `debug`.
        case mcpElicitationCompletionRelayed = "mcp elicitation completion relayed to the run"

        /// A URL-mode elicitation came with a wire id that an open URL
        /// elicitation still uses. The earlier one ends with `cancel` and the
        /// reason, because its completion can no longer be told apart from
        /// the completion of the newer one, and the newer one gets the wire
        /// id. Thus a completion of that wire id reaches the newer one.
        /// Level: `warning`.
        case mcpElicitationWireIdInUse = "mcp url elicitation wire id already in use"

        /// An elicitation came in a headless session, and the answer is
        /// `cancel` with the no-user-present reason. Level: `debug`.
        case mcpElicitationCancelledNoUserPresent = "mcp elicitation cancelled: no user is present"

        /// An elicitation came from the client of a connect attempt whose
        /// generation is not current: a disconnect or a newer connect ended
        /// that connection. The answer is `cancel` with the reason, and no
        /// answerer is asked. Level: `debug`.
        case mcpElicitationCancelledOldConnection = "mcp elicitation cancelled: its connection ended"

        /// The client cancelled the handler of an elicitation: the server
        /// cancelled the question, or the client closed. The answer of the
        /// handler is a cancel, and swift-sdk sends no response. Level: `debug`.
        case mcpElicitationHandlerCancelled = "mcp elicitation cancelled: the client cancelled its handler"

        /// A URL-mode elicitation came on a connection that was current, but
        /// a disconnect or a newer connect ended that connection before the
        /// question opened: the end of an earlier flow under the same wire id
        /// suspended. The end of the connection ran already, thus nothing
        /// could end the flow. The answer is `cancel` with the reason, and
        /// the question does not open. The record holds the wire id. Level:
        /// `debug`.
        case mcpElicitationURLFlowAfterConnectionEnd =
            "mcp url elicitation cancelled: its connection ended before the question opened"

        /// An elicitation came while two or more calls from different runs
        /// were in flight, and its `_meta` named none of them by its progress
        /// token. The answer is `cancel` with the reason. The record holds the count of calls in flight. Level:
        /// `warning`.
        case mcpElicitationNotLinked = "mcp elicitation cancelled: the question cannot be linked to one tool call"

        /// An elicitation came with no call of a run to answer it. The answer
        /// is `cancel` with the reason. The
        /// record holds the count of calls in flight. Level: `warning`.
        case mcpElicitationNoAnswerer = "mcp elicitation cancelled: no run can answer"

        /// A form-mode elicitation was declined because its schema is outside
        /// the restricted subset. Level: `warning`.
        case mcpElicitationSchemaDeclined = "mcp form elicitation declined: the schema is not supported"

        /// A `notifications/tools/list_changed` came in. Level: `debug`.
        case mcpToolListChanged = "mcp tools list changed"

        /// The re-list of the tools after a `tools/list_changed` failed.
        /// Level: `warning`.
        case mcpToolRelistFailed = "mcp tools re-list failed"
    }
}
