// `SandboxGlobalGate` — the check of the host before each call of a sandbox
// global that reads or changes something (card ^cw9cwjp): `status()`,
// `cancel()`, `notify()`, `progress()`, `fullText()`, and `elicit()` with its
// helpers. A deny rule of a person sees them as it sees each `tools.*` call.
// `help()`, `docs()` and `console` read only the catalog of the tools and
// write only the console of the run, so no check sees them.
//
// The check is `async`. `status()` and `cancel()` give a promise, so each one
// asks the check before its work. `notify()` and `progress()` give nothing and
// do not wait, so the check runs before the delivery of the notice
// (`SandboxNoticeOutbox`): a denied notice reaches no person, and the result
// of the run says so. `fullText()` gives its text at once, so the check runs
// before the snippet, for each id that the code of the snippet states. An id
// that the code does not state gives no text.

import Foundation
import FoundationModelsExtras
import Logging

/// A sandbox global whose calls pass the check of the host.
enum SandboxGlobal: String, Sendable {
    /// `status()`: shows the runs of the session.
    case status

    /// `cancel()`: shows one run, and stops it.
    case cancel

    /// `notify()`: tells the person something.
    case notify

    /// `progress()`: tells the person how far the snippet is.
    case progress

    /// `fullText()`: shows the full text of an earlier result.
    case fullText

    /// What a call of the global does, for the deny rules.
    ///
    /// A run that `cancel()` stops can be a program, a call of an MCP server
    /// over the network, or the work of another agent. Thus `cancel` can use
    /// the network and can tell another agent.
    var facts: [OperationFact] {
        switch self {
        case .status, .fullText: [.read]
        case .cancel: [.read, .change, .network, .delegate]
        case .notify, .progress: [.send]
        }
    }
}

/// The check of the host for the calls of the sandbox globals of one
/// `runCode` invocation.
struct SandboxGlobalGate: Sendable {
    /// The check of the host.
    let check: InnerCallCheck

    /// The logger of the run.
    let logger: Logging.Logger

    /// What a question to the person does (`elicit()` and its helpers).
    ///
    /// A question sends to the person, and its answer shows what the person
    /// gives. A question with a url also uses the network: the device of the
    /// person sends a request to that address, with what the model put in it.
    ///
    /// - Parameter request: The request of the question.
    /// - Returns: The facts, in the order of `OperationFact`.
    static func questionFacts(of request: ElicitationRequest) -> [OperationFact] {
        request.url == nil ? [.read, .send] : [.read, .network, .send]
    }

    /// Asks the check about one call of a global. The call runs only when the
    /// check allows it and the run is not cancelled.
    ///
    /// - Parameters:
    ///   - global: The global of the call.
    ///   - arguments: The arguments of the call, by name.
    /// - Throws: ``InnerCallDenied`` for a denied call, `CancellationError`
    ///   when the run was cancelled during the check, and an error of the
    ///   JSON encoder.
    func pass(_ global: SandboxGlobal, arguments: [String: InterpreterValue]) async throws {
        try await pass(named: global.rawValue, facts: global.facts, arguments: arguments)
    }

    /// Asks the check about one call of a global, by its name and its facts.
    ///
    /// - Parameters:
    ///   - name: The name that a snippet calls the global by.
    ///   - facts: What the call does.
    ///   - arguments: The arguments of the call, by name.
    /// - Throws: What ``pass(_:arguments:)`` throws.
    func pass(named name: String, facts: [OperationFact], arguments: [String: InterpreterValue]) async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let argumentsJSON = String(decoding: try encoder.encode(arguments), as: UTF8.self)
        try await InnerCallGate(
            check: check, callName: InnerCallName(path: name, tool: name, op: name, identifierField: nil),
            logger: logger
        )
        .pass(facts: facts, operation: nil, argumentsJSON: argumentsJSON)
    }

    /// Asks the check about one call of a global with no argument, and gives
    /// its answer as a value.
    ///
    /// - Parameter global: The global of the call.
    /// - Returns: `false` when the check denies the call.
    /// - Throws: What ``pass(_:arguments:)`` throws but ``InnerCallDenied``.
    func allows(_ global: SandboxGlobal) async throws -> Bool {
        do {
            try await pass(global, arguments: [:])
            return true
        } catch is InnerCallDenied {
            return false
        }
    }

    /// Asks the check about the read of each full text of `ids`, before the
    /// snippet runs.
    ///
    /// - Parameter ids: The ids that the code of the snippet states.
    /// - Returns: The answer of the check for each id.
    /// - Throws: What ``pass(_:arguments:)`` throws but ``InnerCallDenied``,
    ///   which is the answer of its id.
    func fullTextVerdicts(of ids: [String]) async throws -> [String: Result<Void, InnerCallDenied>] {
        var verdicts: [String: Result<Void, InnerCallDenied>] = [:]
        for id in ids {
            do {
                try await pass(.fullText, arguments: ["id": .string(id)])
                verdicts[id] = .success(())
            } catch let denied as InnerCallDenied {
                verdicts[id] = .failure(denied)
            }
        }
        return verdicts
    }
}
