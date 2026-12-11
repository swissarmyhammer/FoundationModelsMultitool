// The reads of content that a call of the `sessions` tool runs, and the check
// of a direct call of the tool (card ^rcafsch).
//
// The operations come from the one table of the content of the endpoint
// (`SessionsGraph.contentReads(ofToolOperation:)`), so a rule on a read stops
// the same content in the tool and in GraphQL.
//
// Each check also gets the session that it is about, in a proved form
// (`SessionCheckArguments`).
//
// A call inside a `runCode` snippet gets these reads from the check of the
// registry. A direct call of the tool does not go through the registry, so the
// host gives the tool the check
// (``SessionsTool/checkingContentReads(with:)``).

import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

extension SessionsTool: ContentReadingTool {
    /// The other reads that a call of one operation runs, for example `read
    /// message` for `read session`. Each read gets the arguments as the tool
    /// reads them (``argumentsAsRead(_:of:)``), and `read message` gets the
    /// session of the call as its `sessionId`.
    ///
    /// - Parameters:
    ///   - operation: The operation of the call.
    ///   - argumentsJSON: The arguments of the call as JSON, with the names of
    ///     the parameters of `operation`.
    ///   - caller: The caller session, or `nil`.
    /// - Returns: The reads.
    func contentReads(of operation: OperationDescriptor, argumentsJSON: String, caller: ULID?) -> [ContentRead] {
        let checked = checkedArgumentsJSON(of: operation, argumentsJSON: argumentsJSON, caller: caller)
        var reads = SessionsGraph.contentReads(ofToolOperation: operation.opString)
        // `show session` with no session gives the list of the sessions, as the operation tool of Extras runs it.
        if operation.opString == ShowSession.opString, SessionCheckArguments.namesNoSession(checked) {
            reads.append(ListSessions.opString)
        }
        return reads.compactMap { opString in
            operationDescriptors.first { $0.opString == opString }.map { read in
                ContentRead(
                    operation: read,
                    // A read of content marks no message read, so `read inbox` only reads here.
                    facts: opString == ReadInbox.opString ? [.read] : InnerCallFacts.facts(of: read),
                    argumentsJSON: SessionCheckArguments.ofRead(opString, ofCall: checked, caller: caller))
            }
        }
    }

    /// The arguments of a call with its session proved
    /// (``SessionCheckArguments/ofToolCall(_:argumentsJSON:caller:)``), from
    /// the arguments as the tool reads them (``argumentsAsRead(_:of:)``).
    ///
    /// - Parameters:
    ///   - operation: The operation of the call.
    ///   - argumentsJSON: The arguments of the call as JSON.
    ///   - caller: The caller session, or `nil`.
    /// - Returns: The arguments.
    func checkedArgumentsJSON(of operation: OperationDescriptor, argumentsJSON: String, caller: ULID?) -> String {
        SessionCheckArguments.ofToolCall(
            operation.opString, argumentsJSON: argumentsAsRead(argumentsJSON, of: operation), caller: caller)
    }

    /// The arguments of a call as the tool reads them: one value for each
    /// parameter, under its name (``SessionsPayloadReader``). So an `id` with
    /// no value does not hide the session that an alias names, and a rule about
    /// that session selects each read.
    ///
    /// - Parameters:
    ///   - argumentsJSON: The arguments of the call as JSON.
    ///   - operation: The operation of the call.
    /// - Returns: The arguments with no `op`, or `argumentsJSON` when it is
    ///   not a JSON object.
    private func argumentsAsRead(_ argumentsJSON: String, of operation: OperationDescriptor) -> String {
        var call = ArgumentsObject.object(of: argumentsJSON)
        call[OperationKeys.opFieldName] = operation.opString
        guard let given = try? GeneratedContent(json: ArgumentsObject.json(call)),
            case .structure(var fields, _) = ParameterReader.payload(of: payloadReader.payload(of: given)).kind
        else {
            return argumentsJSON
        }
        fields[OperationKeys.opFieldName] = nil
        return GeneratedContent(kind: .structure(properties: fields, orderedKeys: fields.keys.sorted())).jsonString
    }

    /// A copy of the tool whose direct calls ask `check` about each read of
    /// the content that they give, before they run.
    ///
    /// A host checks a direct call of the tool itself, with the one operation
    /// of the call, for example `read session`. That call also gives the text
    /// of messages, which a rule on `read message` must stop. So the tool asks
    /// `check` about each such read, as a call inside a `runCode` snippet does
    /// (`MultiTool.Builder.withInnerCallCheck(_:)`): give the same check to
    /// the two. A denial is the answer of the call, and the call does not run.
    ///
    /// The host sees only the arguments that the model wrote. When they do not
    /// name the session of the call in a proved form, for example a `read
    /// inbox`, which acts on the caller session, the tool first asks `check`
    /// about the call itself, with the session in that form. It does so too
    /// when the call runs another operation than the one that the model named:
    /// `show session` with no `id` runs `list sessions`.
    ///
    /// A call inside a snippet, and ``perform(_:)``, do not ask this check:
    /// the check of the registry sees them.
    ///
    /// - Parameter check: The check of the host.
    /// - Returns: The tool. It shares each state with this tool.
    public func checkingContentReads(with check: @escaping InnerCallCheck) -> SessionsTool {
        var tool = self
        tool.contentReadCheck = check
        return tool
    }

    /// The denial of a direct call: the first denial of ``contentReadCheck``
    /// for the call, when the check must see its session or its operation, and
    /// for the reads of the content that the call gives.
    ///
    /// - Parameters:
    ///   - payload: The payload that the operation tool runs.
    ///   - arguments: The payload of the model, which the host sees.
    /// - Returns: The text of the denial, or `nil` when the call can run: the
    ///   tool has no check, the payload names no operation, or the check
    ///   allows each question.
    /// - Throws: `CancellationError` when the call was cancelled during a
    ///   check, and what `OperationVerbTool.init` throws.
    func contentReadDenial(of payload: GeneratedContent, writtenAs arguments: GeneratedContent) async throws -> String? {
        guard let contentReadCheck, let operation = operationTool.operationDescriptor(for: payload) else {
            return nil
        }
        let verb = try OperationVerbTool(parent: self, descriptor: operation)
        let gate = InnerCallGate(
            check: contentReadCheck,
            callName: InnerCallName(
                path: "\(name).\(verb.name)", tool: name, op: operation.opString, identifierField: nil),
            logger: MultitoolTelemetry.Scope.current.logger)
        let written = Self.argumentsJSON(of: payload, for: verb)
        let caller = ToolContext.current?.sessionID
        let checked = checkedArgumentsJSON(of: operation, argumentsJSON: written, caller: caller)
        do {
            if operationDescriptor(for: arguments)?.opString != operation.opString
                || SessionCheckArguments.changesTheSession(checked, of: written)
            {
                try await gate.pass(
                    facts: InnerCallFacts.facts(of: operation), operation: operation,
                    argumentsJSON: checked)
            }
            try await gate.passContentReads(of: self, operation: operation, argumentsJSON: written, caller: caller)
        } catch let denied as InnerCallDenied {
            return denied.description
        }
        return nil
    }

    /// The arguments of a direct call as JSON, as a `runCode` call of the verb
    /// gives them: with no `op`, and with each argument under the name of its
    /// parameter, also when the call wrote an alias.
    ///
    /// A call that gives one parameter two different values keeps its
    /// arguments as they are: the operation tool refuses it, so it gives no
    /// content.
    ///
    /// - Parameters:
    ///   - payload: The payload that the operation tool runs.
    ///   - verb: The verb of the operation of the call.
    /// - Returns: The arguments.
    private static func argumentsJSON(of payload: GeneratedContent, for verb: OperationVerbTool) -> String {
        guard case .structure(let fields, let orderedKeys) = ParameterReader.payload(of: payload).kind else {
            return ArgumentsObject.json([:])
        }
        let keys = orderedKeys.filter { OperationKeys.normalized($0) != OperationKeys.opFieldName }
        let arguments = GeneratedContent(
            kind: .structure(
                properties: fields.filter { key, _ in keys.contains(key) }, orderedKeys: keys))
        return ((try? ToolInvoker.renamingArguments(arguments, for: verb)) ?? arguments).jsonString
    }
}
