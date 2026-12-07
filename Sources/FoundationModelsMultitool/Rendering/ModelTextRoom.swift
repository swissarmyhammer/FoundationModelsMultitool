import FoundationModelsExtras

// MARK: - The room of one result in the context of the model
//
// No tool of this package has a size limit of its own for the text that a model
// reads. The session of the call owns that limit, because it knows the context
// of the model (`ToolContext.modelTextBudget`). The cut itself is
// `ModelText.fitted` of FoundationModelsExtras, and the share that one result
// gets is `ModelTextBudget.tokensForOneResult()`. This file adds only the step
// for a result with more than one text.
//
// A host that gives no budget gets the full text. An inner `tools.*` call of a
// snippet also gets no budget, because a value in a snippet uses no tokens of
// the model (task `^f06gyk4`).

/// The free tokens that the host gave for one result, at one time.
///
/// The budget of a host is live: its value can change between two reads. A
/// result with more than one text needs one value for all its texts, thus this
/// type reads the value one time.
struct ModelTextRoom: Sendable {
    /// One text of a result.
    struct Part {
        /// The full text.
        let text: String

        /// Where the part that the model reads starts, in UTF-16 units.
        var offset = 0

        /// Gives the sentence that tells the model how to read the rest, from
        /// the offset of the rest in UTF-16 units.
        let readingRest: (Int) -> String
    }

    /// The budget with a fixed value of the free tokens.
    private let budget: ModelTextBudget

    /// The budget that has no room for a text. The mark of a cut is then the
    /// result.
    private static let noRoom = ModelTextBudget(tokensLeft: { 0 }, countTokens: { $0.isEmpty ? 0 : 1 })

    /// Each step of the binary search divides the range by this number.
    private static let searchDivisor = 2

    /// Gives the form of a result that a model reads: the full result when it
    /// has no limit, else what `cutting` makes of it.
    ///
    /// When the token counter of the host fails, the room is not known. The
    /// answer is then the full result, as for each room that is not known, and
    /// the log gets a record. An error here would lose the result of a call
    /// that ended, and the call can have changed something.
    ///
    /// - Parameters:
    ///   - whole: The full result.
    ///   - budget: The budget of the call, or `nil` for no limit.
    ///   - cutting: Makes the result that fits in the room.
    /// - Returns: The result for the model.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    static func fit<Result>(
        _ whole: Result, in budget: ModelTextBudget?, cutting: (ModelTextRoom) async throws -> Result
    ) async throws -> Result {
        guard let budget, let left = await budget.tokensLeft() else { return whole }
        do {
            return try await cutting(
                ModelTextRoom(budget: ModelTextBudget(tokensLeft: { left }, countTokens: budget.countTokens)))
        } catch let error as CancellationError {
            throw error
        } catch {
            MultitoolTelemetry.logger.log(
                .modelTokenCountFailed, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
            return whole
        }
    }

    /// Gives the text that a model reads of a result with one text.
    ///
    /// - Parameters:
    ///   - text: The full text.
    ///   - budget: The budget of the call, or `nil` for no limit.
    ///   - readingRest: See ``Part/readingRest``.
    /// - Returns: The text, with the mark of the cut when it is cut.
    /// - Throws: See ``fit(_:in:cutting:)``.
    static func fit(
        _ text: String, in budget: ModelTextBudget?, readingRest: @escaping (Int) -> String
    ) async throws -> String {
        try await fit(text, in: budget) { room in
            try await room.fitting([Part(text: text, readingRest: readingRest)], beside: "")[0].text
        }
    }

    /// The same room for the texts of a structured result.
    ///
    /// The model reads a structured result as JSON, and JSON adds a character
    /// before each quote and each end of a line. Thus this room counts the
    /// tokens of the JSON form of a text.
    var countingJSON: ModelTextRoom {
        let budget = budget
        return ModelTextRoom(
            budget: ModelTextBudget(
                tokensLeft: budget.tokensLeft,
                countTokens: { try await budget.countTokens(ResultRenderer.serialize(.string($0))) }))
    }

    /// Tells if a text fits with no cut.
    ///
    /// - Parameter text: The full text of the result.
    /// - Returns: `true` when the text fits.
    /// - Throws: The error of the token counter of the host.
    func holds(_ text: String) async throws -> Bool {
        guard let room = await budget.tokensForOneResult() else { return true }
        return try await countTokens(text) <= room
    }

    /// Counts the tokens of a text.
    ///
    /// - Parameter text: The text.
    /// - Returns: The tokens.
    /// - Throws: The error of the token counter of the host.
    func countTokens(_ text: String) async throws -> Int {
        try await budget.countTokens(text)
    }

    /// Makes the texts of one result fit in the room together.
    ///
    /// The order of `parts` is the priority. A part is cut only when each part
    /// after it has its smallest form already, and no cut is silent: the
    /// smallest form is the mark of the cut alone, or the full text when that
    /// is smaller. After the first cut the room is used, thus each part after
    /// it keeps its smallest form.
    ///
    /// - Parameters:
    ///   - parts: The texts, the most important text first.
    ///   - fixed: The other text of the result, which is never cut.
    /// - Returns: One text for each part, in the same order.
    /// - Throws: The error of the token counter of the host.
    func fitting(_ parts: [Part], beside fixed: String) async throws -> [ModelText.Fitted] {
        var whole: [ModelText.Fitted] = []
        var smallest: [ModelText.Fitted] = []
        for part in parts {
            let full = try await fitted(part, in: nil)
            let mark = try await fitted(part, in: Self.noRoom)
            whole.append(full)
            smallest.append(
                try await budget.countTokens(full.text) <= budget.countTokens(mark.text) ? full : mark)
        }
        // A binary search for the number of parts that are whole, because a
        // result can have many parts and each count reads all the text.
        var wholeCount = 0
        var high = parts.count
        while wholeCount < high {
            let middle = (wholeCount + high + 1) / Self.searchDivisor
            let candidate = whole[..<middle] + smallest[middle...]
            if try await holds(fixed + candidate.map(\.text).joined()) {
                wholeCount = middle
            } else {
                high = middle - 1
            }
        }
        guard wholeCount < parts.count else { return whole }
        // Also the smallest forms do not fit, and the first text is smaller than
        // its mark. A mark would use more tokens and lose the text.
        guard smallest[wholeCount].isCut else { return smallest }
        let others = whole[..<wholeCount] + smallest[(wholeCount + 1)...]
        let cut = try await fitted(
            parts[wholeCount], beside: fixed + others.map(\.text).joined(), in: budget)
        return whole[..<wholeCount] + [cut] + smallest[(wholeCount + 1)...]
    }

    /// Makes one part fit in a budget.
    ///
    /// - Parameters:
    ///   - part: The part.
    ///   - fixed: The other text of the result. The default is no text.
    ///   - budget: The budget, or `nil` for no limit.
    /// - Returns: The text for the model.
    /// - Throws: The error of the token counter of the host.
    private func fitted(
        _ part: Part, beside fixed: String = "", in budget: ModelTextBudget?
    ) async throws -> ModelText.Fitted {
        try await ModelText.fitted(
            part.text, from: part.offset, beside: fixed, in: budget, readingRest: part.readingRest)
    }
}
