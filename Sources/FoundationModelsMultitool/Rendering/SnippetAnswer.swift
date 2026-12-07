import FoundationModelsExtras

/// The answer of one `runCode` run, before a reader gets it.
///
/// The two readers of a run get different forms. The model reads a text that
/// fits in the budget of the host (``text(in:keepingFullTextsIn:)``). A snippet
/// that called `tools.runCode` reads the value itself (``bareValue``): a value
/// in a snippet uses no tokens of the model, thus no limit applies to it.
struct SnippetAnswer {
    /// What the run gave.
    enum Content {
        /// The snippet ended with a result. `notice` is the sentence about
        /// the run that closes the text of the model, or `nil`.
        case result(InterpreterResult, notice: String?)

        /// The snippet failed. `toolErrors` is the text of the errors that the
        /// `tools.*` calls returned, or `nil`. `closing` tells the model what
        /// to do next.
        case failure(InterpreterError, toolErrors: String?, closing: String)

        /// The run has only a text: the answer to a snippet that only waits.
        case text(String)
    }

    /// One text of the answer that the budget can cut, and the fixed text
    /// before it.
    private struct Section: Sendable {
        /// The fixed text before ``text``, which is never cut.
        let lead: String

        /// The text in the full answer.
        let text: String
    }

    /// What the run gave.
    private let content: Content

    /// The notes about the snippet text, for example that a repair made it
    /// parse. The text of the model ends with them, in order.
    private let notes: [String]

    /// The text between two parts of the text of the model.
    private static let partSeparator = "\n\n"

    /// The fixed text before a returned string that has no quotes in the text of
    /// the model. Without it, the string `5` and the number `5` look the same.
    static let stringLead = "[The return value is a string. It follows with no quotes.]\n"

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

    /// Whether the snippet failed.
    var isFailure: Bool {
        if case .failure = content { true } else { false }
    }

    // MARK: - The text of the model

    /// The full text of the answer, with no cut.
    var wholeText: String {
        let sections = sections
        return Self.answer(sections, texts: sections.map(\.text), closing: closing)
    }

    /// The complete text of an answer. Each size of an answer comes from this
    /// text, in this order.
    ///
    /// - Parameters:
    ///   - sections: The sections, which give the fixed text before each text.
    ///   - texts: The text of each section, full or cut.
    ///   - closing: The end of the answer.
    /// - Returns: The text.
    private static func answer(_ sections: [Section], texts: [String], closing: String) -> String {
        zip(sections, texts).map { $0.lead + $1 }.joined() + closing
    }

    /// The text that a model reads.
    ///
    /// The return value has priority over the console output, and the message
    /// of a failure has priority over the errors of the tool calls. No notice,
    /// repair directive or note is cut. The mark of a cut tells the model how
    /// to read the rest with `fullText(id)`.
    ///
    /// Two calls that end at the same time can each use the full room, because
    /// each one reads the budget of the host for itself.
    ///
    /// - Parameters:
    ///   - budget: The budget of the call, or `nil` for no limit.
    ///   - store: The store that keeps the full form of each cut text.
    /// - Returns: The text.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func text(in budget: ModelTextBudget?, keepingFullTextsIn store: FullTextStore) async throws -> String {
        let whole = wholeText
        return try await ModelTextRoom.fit(whole, in: budget) { room in
            guard !sections.isEmpty, try await !room.holds(whole) else { return whole }
            var forms = [try await form(of: sections, in: room, using: store)]
            if case .result(let result, _) = content, case .string(let string) = result.returnValue {
                // A cut string goes to the model as itself, and not as JSON. The
                // model reads a long text in parts, and each part is the return
                // value of a snippet. With JSON, each part would add one more
                // level of escapes. The lead tells the model that it reads a
                // string.
                let plain = [Section(lead: Self.stringLead, text: string)] + sections.dropFirst()
                let isCut = forms[0].texts[0].isCut
                forms.insert(try await form(of: plain, in: room, using: store), at: isCut ? 0 : 1)
            }
            guard let form = try await choice(of: forms, whole: whole, in: room) else { return whole }
            for (source, text) in zip(form.sources, form.texts) where text.isCut { store.keep(source) }
            return form.answer
        }
    }

    /// One form of the answer for the room of the model.
    private struct Form {
        /// The source of the text of each section.
        let sources: [FullTextStore.Source]

        /// The text of each section for the model.
        let texts: [ModelTextRoom.Fitted]

        /// The complete text that the model reads, with each fixed text.
        let answer: String
    }

    /// Chooses the form that the model reads.
    ///
    /// The comparison uses only complete texts, with each fixed text. The line
    /// about a string and the mark of a cut also use tokens, thus a form with a
    /// small part of the value can be larger than a form with all of it.
    ///
    /// - Parameters:
    ///   - forms: The forms, the best one first.
    ///   - whole: The full text of the answer, which does not fit.
    ///   - room: The room.
    /// - Returns: The first form that fits. When none fits, the smallest form,
    ///   or `nil` when the full text is not larger than that form.
    /// - Throws: The error of the token counter of the host.
    private func choice(of forms: [Form], whole: String, in room: ModelTextRoom) async throws -> Form? {
        var smallest: Form?
        var smallestSize = try await room.countTokens(whole)
        for form in forms {
            if try await room.holds(form.answer) { return form }
            let size = try await room.countTokens(form.answer)
            if size < smallestSize { (smallest, smallestSize) = (form, size) }
        }
        return smallest
    }

    /// Makes the texts of the sections fit in a room, as parts of the complete
    /// answer.
    ///
    /// - Parameters:
    ///   - sections: The sections.
    ///   - room: The room.
    ///   - store: The store that gives the id of each text.
    /// - Returns: The form of the answer. The store does not keep its texts yet.
    /// - Throws: The error of the token counter of the host.
    private func form(
        of sections: [Section], in room: ModelTextRoom, using store: FullTextStore
    ) async throws -> Form {
        let sources = sections.map { store.source(of: $0.text) }
        let parts = sources.map { source in
            ModelTextRoom.Part(text: source.text, offset: source.offset) {
                "Read the rest in a runCode snippet: "
                    + "return \(MultiTool.fullTextGlobalName)(\"\(source.id)\").slice(\($0));"
            }
        }
        let closing = closing
        let complete = { @Sendable (texts: [ModelTextRoom.Fitted]) in
            Self.answer(sections, texts: texts.map(\.text), closing: closing)
        }
        let texts = try await room.fitting(parts, completing: complete)
        return Form(sources: sources, texts: texts, answer: complete(texts))
    }

    /// The texts that the budget can cut, the most important text first.
    private var sections: [Section] {
        switch content {
        case .result(let result, _):
            let value = Section(lead: "", text: ResultRenderer.serialize(result.returnValue))
            guard !result.consoleLines.isEmpty else { return [value] }
            return [
                value,
                Section(
                    lead: ResultRenderer.consoleSectionSeparator, text: result.consoleLines.joined(separator: "\n")),
            ]
        case .failure(let error, let toolErrors, _):
            let message = Section(lead: "\(error.kind.repairableErrorSummary): ", text: error.description)
            guard let toolErrors else { return [message] }
            return [message, Section(lead: "\(Self.partSeparator)\(ToolErrorRecord.sectionLead) ", text: toolErrors)]
        case .text:
            return []
        }
    }

    /// The end of the text, which is never cut.
    private var closing: String {
        let parts: [String]
        switch content {
        case .result(_, let notice):
            parts = [notice].compactMap { $0 } + notes
        case .failure(_, _, let closing):
            parts = [closing] + notes
        case .text(let text):
            return ([text] + notes).joined(separator: Self.partSeparator)
        }
        // What to do next comes last: the model reads it just before it acts.
        return parts.map { Self.partSeparator + $0 }.joined()
    }
}
