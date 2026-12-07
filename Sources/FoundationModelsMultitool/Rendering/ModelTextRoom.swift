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
// the two sides of a border. Thus a result is found to fit only with a count of
// the complete result, in the order and the form that the model reads.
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

    /// The texts of one row of a result that has many rows.
    struct Row: Sendable {
        /// The texts, the most important text first. See
        /// ``ModelTextRoom/fitting(_:completing:)`` for the number of texts.
        let parts: [Part]

        /// Makes the text of the row in the result from one text for each part.
        let completing: @Sendable ([Fitted]) -> String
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

    /// Each length that a Swift string has. A host with no tokenizer estimates
    /// the tokens from one of them.
    private static let lengths: [@Sendable (String) -> Int] = [
        { $0.count }, { $0.unicodeScalars.count }, { $0.utf16.count }, { $0.utf8.count },
    ]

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
                ModelTextRoom(
                    budget: ModelTextBudget(tokensLeft: { left }) { text in
                        // Each search counts in each of its steps, thus a cancel
                        // stops each search here.
                        try Task.checkCancellation()
                        return try await budget.countTokens(text)
                    }))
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

    /// Makes the texts of one result fit in the room together, with an exact
    /// choice.
    ///
    /// The order of `parts` is the priority. A part is cut only when no
    /// combination of the parts after it, each whole or as its mark alone, lets
    /// it be whole. The part that is cut then has the combination that shows the
    /// most of it. No cut is silent.
    ///
    /// The function counts the complete result with each combination. The number
    /// of combinations doubles with each part, thus `parts` has at most two
    /// texts: a result with more texts uses ``fitting(rows:completing:)``.
    ///
    /// - Parameters:
    ///   - parts: The one or two texts, the most important text first.
    ///   - complete: Makes the complete result that the model reads from one
    ///     text for each part. The caller makes its result with the same
    ///     function.
    /// - Returns: One text for each part, in the same order. When no
    ///   combination fits, the texts of the smallest result.
    /// - Throws: The error of the token counter of the host, or
    ///   `CancellationError`.
    func fitting(
        _ parts: [Part], completing complete: @escaping @Sendable ([Fitted]) -> String
    ) async throws -> [Fitted] {
        let combinations = try await combinations(of: parts, completing: complete)
        var fitting: [Combination] = []
        for combination in combinations {
            if await holds(tokens: combination.size.tokens) { fitting.append(combination) }
        }
        guard let mostWhole = fitting.map(\.wholeCount).max() else {
            return combinations.min { $0.size < $1.size }?.texts ?? []
        }
        var best: [Fitted] = []
        for combination in fitting where combination.wholeCount == mostWhole {
            var texts = combination.texts
            guard mostWhole < texts.count else { return texts }
            texts[mostWhole] = try await cut(parts[mostWhole], at: mostWhole, of: texts, completing: complete)
            if best.isEmpty || texts[mostWhole].end > best[mostWhole].end { best = texts }
        }
        return best
    }

    /// Makes the texts of a result with many rows fit in the room together.
    ///
    /// The first row has the highest priority. The rows before one row are
    /// whole, that row gets the rest of the room with
    /// ``fitting(_:completing:)``, and each row after it has its smallest form.
    ///
    /// The number of counts of the complete result does not grow with each row,
    /// because each one reads all the text. It is the sum of these counts:
    ///
    /// - Five for the results of ``smallestRows(of:)``: one with the fewest
    ///   tokens of each row, and one for each of ``lengths``.
    /// - One for each step of the binary search for the row that is cut. The
    ///   number of steps is the number of bits of the number of rows: 10 for
    ///   1000 rows.
    /// - Four for the combinations of that row.
    /// - For the cut, at most two searches of `ModelText.fitted`. Each one has
    ///   one count for the full text and one for each bit of its length.
    ///
    /// Each row alone has one more count for each of its combinations, thus four.
    /// These counts read only the text of the row, and their total grows with
    /// the number of rows.
    ///
    /// The result is not always the best one: a row has its smallest form from
    /// the counts of the row alone. Another form of that row can leave more room
    /// for a row with a higher priority. In 5 of 884 checks of a diff with the
    /// tokenizer of gemma-3-270m, a choice from such counts cut a text that
    /// another choice shows whole.
    ///
    /// The result can also be too large although another combination fits. A
    /// fixed number of counts cannot find each combination that fits for each
    /// possible counter. The tests compare with all combinations for a counter
    /// that divides the number of characters, UTF-16 units or UTF-8 bytes by a
    /// number, and for one that makes groups of characters of one kind. An
    /// estimate of 1/4 token for an ASCII character and 2/3 token for each other
    /// one gave 338 tokens in a room of 337, and another combination had 337. In
    /// 9651 checks with the tokenizers of gemma-3-270m and Qwen3.5 there was no
    /// such result.
    ///
    /// - Parameters:
    ///   - rows: The rows, the most important row first.
    ///   - complete: Makes the complete result that the model reads from the
    ///     texts of each row. The caller makes its result with the same
    ///     function.
    /// - Returns: The texts of each row, in the same order. When no result of
    ///   ``smallestRows(of:)`` fits, the texts of the smallest one of them,
    ///   which is larger than the room.
    /// - Throws: The error of the token counter of the host, or
    ///   `CancellationError`.
    func fitting(
        rows: [Row], completing complete: @escaping @Sendable ([[Fitted]]) -> String
    ) async throws -> [[Fitted]] {
        if rows.count == 1 {
            return [try await fitting(rows[0].parts) { complete([$0]) }]
        }
        let (whole, candidates) = try await smallestRows(of: rows)
        var smallest: (rows: [[Fitted]], size: Size)?
        for candidate in candidates {
            let size = try await size(of: complete(candidate))
            if smallest.map({ size < $0.size }) ?? true { smallest = (candidate, size) }
        }
        guard let smallest, await holds(tokens: smallest.size.tokens) else { return smallest?.rows ?? [] }
        // The result with `wholeCount` whole rows fits at each step.
        var wholeCount = 0
        var high = rows.count
        while wholeCount < high {
            let middle = (wholeCount + high + 1) / Self.searchDivisor
            if try await holds(complete(Array(whole[..<middle] + smallest.rows[middle...]))) {
                wholeCount = middle
            } else {
                high = middle - 1
            }
        }
        guard wholeCount < rows.count else { return whole }
        let texts = Array(whole[..<wholeCount] + smallest.rows[wholeCount...])
        let cutRow = try await fitting(rows[wholeCount].parts) { [wholeCount] row in
            complete(texts[..<wholeCount] + [row] + texts[(wholeCount + 1)...])
        }
        return texts[..<wholeCount] + [cutRow] + texts[(wholeCount + 1)...]
    }

    /// The size of a text. With an equal count of tokens, the shorter text is
    /// the smaller one.
    private struct Size: Comparable {
        /// The tokens.
        let tokens: Int

        /// The UTF-16 units.
        let units: Int

        static func < (left: Size, right: Size) -> Bool {
            (left.tokens, left.units) < (right.tokens, right.units)
        }
    }

    /// One text for each part, each one whole or the mark alone.
    private struct Combination {
        /// The texts.
        let texts: [Fitted]

        /// The size of the text that `completing` makes of them.
        let size: Size

        /// Each of ``ModelTextRoom/lengths`` of that text.
        let lengths: [Int]

        /// The number of whole texts before the first mark.
        var wholeCount: Int {
            texts.firstIndex(where: \.isCut) ?? texts.count
        }
    }

    /// Makes and counts each combination of some parts.
    ///
    /// - Parameters:
    ///   - parts: The parts.
    ///   - complete: Makes the text that is counted.
    /// - Returns: The combinations, the one with each text whole first.
    /// - Throws: The error of the token counter of the host.
    private func combinations(
        of parts: [Part], completing complete: ([Fitted]) -> String
    ) async throws -> [Combination] {
        var all: [[Fitted]] = [[]]
        for part in parts {
            let forms = [
                Fitted(try await Self.fitted(part, in: nil)), Fitted(try await Self.fitted(part, in: Self.noRoom)),
            ]
            all = all.flatMap { texts in forms.map { texts + [$0] } }
        }
        var combinations: [Combination] = []
        for texts in all {
            let text = complete(texts)
            combinations.append(
                Combination(texts: texts, size: try await size(of: text), lengths: Self.lengths.map { $0(text) }))
        }
        return combinations
    }

    /// Finds the forms of each row for the search of
    /// ``fitting(rows:completing:)``, with the counts of each row alone.
    ///
    /// A tokenizer that starts a new token at the border of a row gives the
    /// smallest result from the tokens of each row. A counter that only divides
    /// a length by a number gives it from that length of each row, because it
    /// also makes groups over the border. Thus there is one result for the
    /// tokens, and one for each length.
    ///
    /// - Parameter rows: The rows.
    /// - Returns: Each row whole, and the results that can be the smallest.
    /// - Throws: The error of the token counter of the host.
    private func smallestRows(of rows: [Row]) async throws -> (whole: [[Fitted]], smallest: [[[Fitted]]]) {
        var whole: [[Fitted]] = []
        var fewestTokens: [[Fitted]] = []
        var shortest: [[[Fitted]]] = Self.lengths.map { _ in [] }
        for row in rows {
            let combinations = try await combinations(of: row.parts, completing: row.completing)
            whole.append(combinations[0].texts)
            fewestTokens.append(combinations.min { $0.size < $1.size }?.texts ?? [])
            for index in shortest.indices {
                shortest[index].append(combinations.min { $0.lengths[index] < $1.lengths[index] }?.texts ?? [])
            }
        }
        return (whole, [fewestTokens] + shortest)
    }

    /// Counts the size of a text.
    ///
    /// - Parameter text: The text.
    /// - Returns: The size.
    /// - Throws: The error of the token counter of the host.
    private func size(of text: String) async throws -> Size {
        Size(tokens: try await countTokens(text), units: text.utf16.count)
    }

    /// Tells if a number of tokens fits.
    ///
    /// - Parameter tokens: The tokens of the complete result.
    /// - Returns: `true` when they fit.
    private func holds(tokens: Int) async -> Bool {
        await budget.tokensForOneResult().map { tokens <= $0 } ?? true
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
