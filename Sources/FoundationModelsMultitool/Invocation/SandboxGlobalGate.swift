// `SandboxGlobalGate` — the check of the host before each call of a sandbox
// global that reads or changes something (card ^cw9cwjp): `status()`,
// `cancel()`, `notify()`, `progress()` and `fullText()`. A deny rule of a
// person sees them as it sees each `tools.*` call. `help()`, `docs()` and
// `console` read only the catalog of the tools and write only the console of
// the run, so no check sees them.
//
// The check is `async`. `status()` and `cancel()` give a promise, so each one
// asks the check before its work. `notify()` and `progress()` give nothing and
// do not wait, so the check runs before the delivery of the notice
// (`SandboxNoticeOutbox`): a denied notice reaches no person, and the result
// of the run says so. `fullText()` gives a promise too, so it asks the check at
// its call, with its id. The hand-off is plain: each call goes to the check one
// time, and nothing is proved.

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
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let argumentsJSON = String(decoding: try encoder.encode(arguments), as: UTF8.self)
        let name = global.rawValue
        try await InnerCallGate(
            check: check, callName: InnerCallName(path: name, tool: name, op: name, identifierField: nil),
            logger: logger
        )
        .pass(facts: global.facts, operation: nil, argumentsJSON: argumentsJSON)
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
}
