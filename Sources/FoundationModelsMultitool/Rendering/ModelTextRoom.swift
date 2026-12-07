import FoundationModelsExtras
import Synchronization

// MARK: - The room of one result in the context of the model
//
// No tool of this package has a size limit of its own for the text that a model
// reads. The session of the call owns that limit, because it knows the context
// of the model (`ToolContext.modelTextBudget`). The cut itself is
// `ModelText.fitted` of FoundationModelsExtras, and the share that one result
// gets is `ModelTextBudget.tokensForOneResult()`. This file adds only the step
// for a result that has more than the one text.
//
// A token count is not additive: a tokenizer makes one token from characters on
// the two sides of a border. Thus each decision counts the complete result, in
// the order and the form that the model reads, and never a part of it.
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
    struct Part: Sendable {
        /// The full text.
        let text: String

        /// Where the part that the model reads starts, in UTF-16 units.
        var offset = 0

        /// Gives the sentence that tells the model how to read the rest, from
        /// the offset of the rest in UTF-16 units.
        let readingRest: @Sendable (Int) -> String
    }

    /// The text of one part for the model.
    struct Fitted: Sendable, Equatable {
        /// The text. A cut text ends with the mark of the cut.
        let text: String

        /// The end of the part that the model reads, in UTF-16 units from the
        /// start of the full text.
        let end: Int

        /// `true` when the text has a mark.
        let isCut: Bool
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
        _ text: String, in budget: ModelTextBudget?, readingRest: @escaping @Sendable (Int) -> String
    ) async throws -> String {
        try await fit(text, in: budget) { room in
            try await room.fitting([Part(text: text, readingRest: readingRest)]) { $0[0].text }[0].text
        }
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
    ///   - complete: Makes the complete result that the model reads from one
    ///     text for each part. The caller makes its result with the same
    ///     function.
    /// - Returns: One text for each part, in the same order. When no form fits,
    ///   the texts of the smallest result.
    /// - Throws: The error of the token counter of the host.
    func fitting(
        _ parts: [Part], completing complete: @escaping @Sendable ([Fitted]) -> String
    ) async throws -> [Fitted] {
        var whole: [Fitted] = []
        var marks: [Fitted] = []
        var smallest: [Fitted] = []
        for part in parts {
            let full = Fitted(try await Self.fitted(part, in: nil))
            let mark = Fitted(try await Self.fitted(part, in: Self.noRoom))
            whole.append(full)
            marks.append(mark)
            // This is only the start of the search, because it counts a part
            // alone. ``smallestResult(from:of:marks:completing:)`` corrects it.
            smallest.append(try await countTokens(full.text) <= countTokens(mark.text) ? full : mark)
        }
        // A binary search for the number of parts that are whole, because a
        // result can have many parts and each count reads all the text.
        var wholeCount = 0
        var high = parts.count
        while wholeCount < high {
            let middle = (wholeCount + high + 1) / Self.searchDivisor
            if try await holds(complete(Array(whole[..<middle] + smallest[middle...]))) {
                wholeCount = middle
            } else {
                high = middle - 1
            }
        }
        guard wholeCount < parts.count else { return whole }
        var texts = Array(whole[..<wholeCount] + smallest[wholeCount...])
        var cutIndex = wholeCount
        if try await !holds(complete(texts)) {
            let result = try await smallestResult(from: texts, of: whole, marks: marks, completing: complete)
            guard let index = result.cutIndex else { return result.texts }
            (texts, cutIndex) = (result.texts, index)
        }
        texts[cutIndex] = try await cut(parts[cutIndex], at: cutIndex, of: texts, completing: complete)
        return texts
    }

    /// Finds the smallest result, when the result with the smallest form of each
    /// part alone does not fit.
    ///
    /// Each step changes one part between its full text and its mark, and keeps
    /// the change when the complete result is smaller. With an equal count, the
    /// shorter result is the smaller one: two such steps together can save a
    /// token. The search stops at the first result that fits.
    ///
    /// - Parameters:
    ///   - start: The texts at the start, one for each part.
    ///   - whole: The full text of each part.
    ///   - marks: The mark alone of each part.
    ///   - complete: See ``fitting(_:completing:)``.
    /// - Returns: The texts, and the part whose mark made the result fit, or
    ///   `nil` when no mark did.
    /// - Throws: The error of the token counter of the host.
    private func smallestResult(
        from start: [Fitted], of whole: [Fitted], marks: [Fitted],
        completing complete: @Sendable ([Fitted]) -> String
    ) async throws -> (texts: [Fitted], cutIndex: Int?) {
        var texts = start
        var result = complete(texts)
        var size = (tokens: try await countTokens(result), units: result.utf16.count)
        var isSmaller = true
        while isSmaller {
            isSmaller = false
            for index in texts.indices {
                var candidate = texts
                candidate[index] = texts[index].isCut ? whole[index] : marks[index]
                result = complete(candidate)
                let candidateSize = (tokens: try await countTokens(result), units: result.utf16.count)
                guard candidateSize < size else { continue }
                (texts, size, isSmaller) = (candidate, candidateSize, true)
                if try await holds(result) { return (texts, texts[index].isCut ? index : nil) }
            }
        }
        return (texts, nil)
    }

    /// Cuts one part, so that the complete result fits.
    ///
    /// `ModelText.fitted` searches the cut. Its counter gets the text of the
    /// part, and counts the complete result with that text. The function asks
    /// for the sentence of a cut immediately before it counts that cut, thus the
    /// end of the sentence is the end of the counted text.
    ///
    /// - Parameters:
    ///   - part: The part.
    ///   - index: The place of the part in `texts`.
    ///   - texts: The text of each part. The result with the mark of `part`
    ///     fits.
    ///   - complete: See ``fitting(_:completing:)``.
    /// - Returns: The text of the part.
    /// - Throws: The error of the token counter of the host.
    private func cut(
        _ part: Part, at index: Int, of texts: [Fitted], completing complete: @escaping @Sendable ([Fitted]) -> String
    ) async throws -> Fitted {
        let budget = budget
        let full = Fitted(try await Self.fitted(part, in: nil))
        let lastEnd = Mutex(0)
        let counting = ModelTextBudget(tokensLeft: budget.tokensLeft) { text in
            var texts = texts
            texts[index] =
                text == full.text ? full : Fitted(text: text, end: lastEnd.withLock { $0 }, isCut: true)
            return try await budget.countTokens(complete(texts))
        }
        let recording = Part(text: part.text, offset: part.offset) { end in
            lastEnd.withLock { $0 = end }
            return part.readingRest(end)
        }
        return Fitted(try await Self.fitted(recording, in: counting))
    }

    /// Makes one part fit in a budget.
    ///
    /// - Parameters:
    ///   - part: The part.
    ///   - budget: The budget, or `nil` for no limit.
    /// - Returns: The text for the model.
    /// - Throws: The error of the token counter of the host.
    private static func fitted(_ part: Part, in budget: ModelTextBudget?) async throws -> ModelText.Fitted {
        try await ModelText.fitted(part.text, from: part.offset, in: budget, readingRest: part.readingRest)
    }
}

extension ModelTextRoom.Fitted {
    /// Takes the text that `ModelText.fitted` made.
    ///
    /// - Parameter fitted: The text.
    init(_ fitted: ModelText.Fitted) {
        self.init(text: fitted.text, end: fitted.end, isCut: fitted.isCut)
    }
}
