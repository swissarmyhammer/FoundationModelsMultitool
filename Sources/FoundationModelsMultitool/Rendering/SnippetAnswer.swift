/// The answer of one `runCode` run, before a reader gets it.
///
/// The two readers of a run get different forms. The model reads a text with
/// limits (``text(limitedTo:)``). A snippet that called `tools.runCode` reads
/// the value itself (``bareValue``): a value in a snippet uses no tokens of
/// the model, thus no limit applies to it.
struct SnippetAnswer {
    /// What the run gave.
    enum Content {
        /// The snippet ended with a result. `notice` is the sentence about
        /// the run that closes the text of the model, or `nil`.
        case result(InterpreterResult, notice: String?)

        /// The run has only a text: a repairable error, or the answer to a
        /// snippet that only waits.
        case text(String)
    }

    /// What the run gave.
    private let content: Content

    /// The notes about the snippet text, for example that a repair made it
    /// parse. The text of the model ends with them, in order.
    private let notes: [String]

    /// The text between two parts of the text of the model.
    private static let partSeparator = "\n\n"

    /// Makes an answer.
    ///
    /// - Parameters:
    ///   - content: What the run gave.
    ///   - notes: The notes about the snippet text. The default is no note.
    init(_ content: Content, notes: [String] = []) {
        self.content = content
        self.notes = notes
    }

    /// This answer with one more note at its end.
    ///
    /// - Parameter note: The note about the snippet text.
    /// - Returns: The answer with the note.
    func adding(note: String) -> SnippetAnswer {
        SnippetAnswer(content, notes: notes + [note])
    }

    /// The full value that the snippet returned, or `nil` when the answer is
    /// not a value alone: the run failed, or the snippet wrote console output.
    var bareValue: InterpreterValue? {
        guard case .result(let result, _) = content, result.consoleLines.isEmpty else { return nil }
        return result.returnValue
    }

    /// The text that a model reads.
    ///
    /// - Parameter limits: The limits of the return value and of the console
    ///   output. No limit applies to an error text, a notice or a note.
    /// - Returns: The rendered text, then each note.
    func text(limitedTo limits: ResultRendererLimits) -> String {
        let rendered =
            switch content {
            case .result(let result, let notice): ResultRenderer.render(result, limits: limits, notice: notice)
            case .text(let text): text
            }
        return ([rendered] + notes).joined(separator: Self.partSeparator)
    }
}
