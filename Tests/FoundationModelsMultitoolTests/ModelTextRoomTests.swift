import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// The texts of one result that share the budget of its call.
@Suite("ModelTextRoom")
struct ModelTextRoomTests {
    /// The error of a token counter that fails.
    private struct CounterFailed: Error {}

    /// Makes a part with the sentence of the tests.
    private static func part(_ text: String) -> ModelTextRoom.Part {
        ModelTextRoom.Part(text: text) { "Read on at \($0)." }
    }

    /// Fits two texts in a number of tokens.
    private static func fitted(_ first: String, _ second: String, beside fixed: String = "", in tokens: Int) async throws
        -> [ModelTextRoom.Fitted]
    {
        try await ModelTextRoom.fit([], in: .units(tokens)) { room in
            try await room.fitting([part(first), part(second)]) { $0.map(\.text).joined() + fixed }
        }
    }

    @Test("with no budget, and with a room that is not known, the result is whole")
    func noLimit() async throws {
        for budget in [nil, ModelTextBudget.units(nil)] {
            let text = try await ModelTextRoom.fit("whole", in: budget) { _ in "cut" }
            #expect(text == "whole")
        }
    }

    @Test("when the token counter fails, the result is whole")
    func counterFails() async throws {
        let budget = ModelTextBudget(tokensLeft: { 1 }, countTokens: { _ in throw CounterFailed() })

        #expect(try await ModelTextRoom.fit("whole", in: budget) { "\($0)" } == "whole")
    }

    @Test("a cancelled token counter cancels the call")
    func counterIsCancelled() async throws {
        let budget = ModelTextBudget(tokensLeft: { 1 }, countTokens: { _ in throw CancellationError() })

        await #expect(throws: CancellationError.self) {
            _ = try await ModelTextRoom.fit("whole", in: budget) { "\($0)" }
        }
    }

    /// The search looks at the cancel before each count, also when the counter of
    /// the host does not.
    @Test("a cancel of the task stops the search")
    func aCancelStopsTheSearch() async throws {
        let counts = Mutex(0)
        let budget = ModelTextBudget(tokensLeft: { 0 }) { text in
            counts.withLock { $0 += 1 }
            withUnsafeCurrentTask { $0?.cancel() }
            return text.utf16.count
        }
        let rows = (0..<3).map { _ in ModelTextRoom.Row(parts: [Self.part("text")]) { $0[0].text } }
        let call = Task {
            try await ModelTextRoom.fit([], in: budget) { room in
                try await room.fitting(rows: rows) { $0.joined().map(\.text).joined() }
            }
        }

        await #expect(throws: CancellationError.self) { _ = try await call.value }
        #expect(counts.withLock { $0 } == 1)
    }

    @Test("two texts at the limit are whole, and one token less cuts only the second text")
    func secondTextIsCutFirst() async throws {
        let first = String(repeating: "a", count: 300)
        let second = String(repeating: "b", count: 300)

        let whole = try await Self.fitted(first, second, beside: "note", in: 604)
        #expect(whole.map(\.text) == [first, second])

        let cut = try await Self.fitted(first, second, beside: "note", in: 603)
        #expect(cut[0].text == first)
        #expect(cut[1].isCut)
        #expect(cut[1].end > 0)
        #expect(cut.reduce(4) { $0 + $1.text.utf16.count } <= 603)
    }

    @Test("when the first text is cut, the second text is the mark alone, and the total is in the limit")
    func firstTextTakesTheRoom() async throws {
        let cut = try await Self.fitted(
            String(repeating: "a", count: 900), String(repeating: "b", count: 900), in: 400)

        #expect(cut[0].end > 200)
        #expect(cut[1].end == 0)
        #expect(cut[1].isCut)
        #expect(cut.reduce(0) { $0 + $1.text.utf16.count } <= 400)
    }

    /// A mark is longer than the text, and it would lose the text.
    @Test("with no free tokens, a text that is smaller than a mark is whole", arguments: ["5", ""])
    func aSmallTextInNoRoomIsWhole(_ text: String) async throws {
        let result = try await Self.fitted(text, String(repeating: "b", count: 900), in: 0)
        let single = try await ModelTextRoom.fit(text, in: .units(0)) { "Read on at \($0)." }

        #expect(result[0].text == text)
        #expect(!result[0].isCut)
        #expect(result[1].isCut)
        #expect(single == text)
    }

    @Test("a second text that is smaller than a mark is never cut")
    func smallSecondText() async throws {
        let cut = try await Self.fitted(String(repeating: "a", count: 900), "ok", in: 400)

        #expect(cut[0].isCut)
        #expect(cut[1].text == "ok")
    }
}
