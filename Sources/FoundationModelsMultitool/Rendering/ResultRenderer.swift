import Foundation

/// The action a repairable `runCode` error closes by naming — the last thing
/// the model reads before it decides what to do next.
///
/// The closing line is a directive, and the two failures it separates call for
/// opposite moves. A snippet that mis-called a real function, or guessed a name
/// the catalog can resolve to a near match, is worth fixing where it stands:
/// the model already holds real paths, and the error hands it the signature it
/// got wrong. A snippet that named nothing the catalog defines is not. The
/// model has no real path to repair toward, so an instruction to fix and re-run
/// invites another guess — the recorded `invented-path` → `thrash` loop (task
/// `tkrdwb8`). That case gets discovery named as the next action instead.
public enum RepairDirective: Sendable, Equatable {
    /// The snippet is worth fixing where it stands.
    case repairSnippet

    /// The snippet named nothing real, so the next move is discovery rather
    /// than another guess.
    case discoverFunctions

    /// The closing line this directive renders as.
    ///
    /// This is the only place the text is written. Both test targets read it
    /// here through `@testable import` instead of restating it, so a reword
    /// reaches every assertion and every synthetic transcript that expects it.
    /// `internal` is therefore the right access level: the text reaches the
    /// model through ``ResultRenderer/render(_:hint:directive:)``, so no other
    /// module needs to read it.
    var closingLine: String {
        switch self {
        case .repairSnippet:
            "Fix the snippet and call runCode again."
        case .discoverFunctions:
            "Call searchTools to get the real function names and signatures for this task, "
                + "then write the snippet against those paths."
        }
    }
}

extension InterpreterError.Kind {
    /// The summary a repairable error opens with — which kind of failure the
    /// underlying message describes.
    ///
    /// The only place the text is written, and `internal` for the reason
    /// ``RepairDirective/closingLine`` gives. `FoundationModelsMultitoolTests`
    /// reads it here through `@testable import` rather than restating it, so a
    /// reword reaches every assertion that expects it.
    /// `FoundationModelsMultitoolIntegrationTests` needs no reference of its
    /// own, because its synthetic transcripts render through
    /// ``ResultRenderer/render(_:hint:directive:)`` and pick up the reword with
    /// them.
    var repairableErrorSummary: String {
        switch self {
        case .exception: "The snippet failed"
        }
    }
}

/// Turns the outcome of a `runCode` snippet — a successful `InterpreterResult`
/// or a thrown `InterpreterError` — into the text handed back to the model, per
/// plan.md's "Output: intermediates stay in the sandbox":
///
/// - the `return` value is JSON-serialized;
/// - captured `console.log` output is appended;
/// - a failure renders as a **repairable error** — what kind of failure it was,
///   the exact underlying message, and the ``RepairDirective`` that names what
///   to do next. For a `ToolInvoker` validation failure that `JSCInterpreter
///   .install(hostFunction:into:)` wraps as a JS exception, that message is the
///   error's own field and constraint text, preserved through the round trip.
///
/// A clean run with no console output renders as the return value alone, with
/// no error scaffolding, so the common case stays the smallest possible payload
/// back to the model.
///
/// This type has no size limit, and it always gives the full text. The host owns
/// the limit of the text that a model reads, and `SnippetAnswer` makes the text
/// fit in it.
public enum ResultRenderer {
    /// The text between the return value and the console output of a rendered
    /// result.
    ///
    /// The only place it is written: `SnippetAnswer` puts it in, and
    /// `FoundationModelsMultitoolTests` reads it here. `internal` is the right
    /// access level: the text reaches the model inside rendered text, so no
    /// other module needs to read it.
    static let consoleSectionSeparator = "\n\nConsole output:\n"

    /// Renders a successful `InterpreterResult` as the full text of the model.
    ///
    /// `result` carries the snippet's return value and its captured console
    /// lines. `notice` is an in-band notice about the run itself — see
    /// ``ToolReturnLedger/uncarriedReturnNotice``.
    ///
    /// - Returns: the serialized return value; then a `Console output:` section
    ///   when `result.consoleLines` is not empty; then `notice` when there is
    ///   one. It holds no error scaffolding.
    public static func render(_ result: InterpreterResult, notice: String? = nil) -> String {
        SnippetAnswer(.result(result, notice: notice)).wholeText
    }

    /// Renders a thrown `InterpreterError` as a repairable error: what kind of
    /// failure it was, the exact underlying message, an optional repair hint,
    /// and the action to take next.
    ///
    /// `error` is the failure `Interpreter.run` threw. `hint` — for example
    /// `UnknownToolHint`'s did-you-mean suggestions — is spliced between the
    /// failure and the closing directive, where the model reads it as part of
    /// the error it is about to fix. `directive` defaults to
    /// ``RepairDirective/repairSnippet``, which is right for every failure a
    /// snippet can be edited out of.
    ///
    /// - Returns: the repairable-error text handed back to the model.
    public static func render(
        _ error: InterpreterError,
        hint: String? = nil,
        directive: RepairDirective = .repairSnippet
    ) -> String {
        SnippetAnswer(.failure(error, toolErrors: nil, closing: closing(hint: hint, directive: directive))).wholeText
    }

    /// The end of a repairable error: the hint, and then the action to take
    /// next.
    ///
    /// - Parameters:
    ///   - hint: The repair hint, or `nil`.
    ///   - directive: The action to take next.
    /// - Returns: The text.
    static func closing(hint: String?, directive: RepairDirective) -> String {
        [hint, directive.closingLine].compactMap { $0 }.joined(separator: "\n\n")
    }

    // MARK: - Serialization

    /// Serializes `value` to its canonical JSON text — the same shape the
    /// snippet's own `JSON.stringify` would produce, with object keys sorted
    /// for deterministic output.
    ///
    /// - Returns: the serialized JSON text, or the literal `"null"` if encoding
    ///   fails. That case is unreachable in practice, because every
    ///   `InterpreterValue` an `Interpreter` conformer produces is already
    ///   JSON-safe: `InterpreterValue.encode` degrades a non-finite `.number`
    ///   to `null` rather than throwing. The fallback is defensive, never a
    ///   trap.
    ///
    /// `internal` rather than `private`, since task `wnfzwxg`:
    /// `ToolReturnLedger` reads a scalar's text through this same function, so
    /// the text it compares against and the text the model reads cannot be
    /// spelled two ways. No other module needs it, so `public` would add a
    /// second cross-module name for one serialization.
    static func serialize(_ value: InterpreterValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard
            let data = try? encoder.encode(value),
            let text = String(data: data, encoding: .utf8)
        else {
            return "null"
        }
        return text
    }
}
