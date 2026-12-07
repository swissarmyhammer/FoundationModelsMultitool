import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The size of an answer is the count of its complete text, also when the count of
/// a text is not the sum of the counts of its parts (task `^f06gyk4`).
///
/// Each case tries each room from 0 tokens up, so that each border of each form is
/// in it.
@Suite("SnippetAnswer with a counter that is not additive")
struct SnippetAnswerCountTests {
    /// The number of rooms of each case: 0 tokens to this number. It is larger than
    /// the smallest form of each case with ``GroupingCounter/units``.
    private static let lastRoom = 520

    /// The sentence about the run in a case with a notice.
    private static let notice = "[2 calls still run.]"

    /// What one run gave.
    struct Run: Sendable, CustomTestStringConvertible {
        /// The string that the snippet returned.
        let text: String

        /// The console output, or an empty text for none.
        var console = ""

        /// The sentence about the run, or `nil`.
        var notice: String?

        var testDescription: String {
            "string of \(text.count), console \(console.count), "
                + "\(notice == nil ? "no notice" : "notice")"
        }
    }

    /// A text as a log: short lines with quotes, which have escapes in JSON.
    private static let log = (1...12).map { "line \($0): read \"file\($0).swift\" ok" }.joined(separator: "\n")

    /// A log and a text that is about as long as a mark, each with and without
    /// console output and the notice.
    static let runs: [Run] = [log, String(repeating: "x", count: 136)].flatMap { text in
        ["", "one line", String(repeating: "c d ", count: 60)].flatMap { console in
            [nil, notice].map { Run(text: text, console: console, notice: $0) }
        }
    }

    /// The mark alone of a text.
    private static func mark(of text: String) -> String {
        SnippetAnswerBorderTests.mark(of: text.utf16.count)
    }

    /// Each smallest form of a text: the full text and the mark.
    private static func smallForms(of text: String) -> [String] {
        [text, mark(of: text)]
    }

    @Test(
        "the string form wins when it fits, and no answer is too large when a form fits", arguments: runs,
        GroupingCounter.all)
    func theCompleteTextIsCounted(_ run: Run, _ counter: GroupingCounter) async throws {
        let json = ResultRenderer.serialize(.string(run.text))
        let answer = SnippetAnswer(
            .result(
                InterpreterResult(
                    returnValue: .string(run.text), consoleLines: run.console.isEmpty ? [] : [run.console]),
                notice: run.notice))
        let closing = run.notice.map { "\n\n" + $0 } ?? ""
        let consoles =
            run.console.isEmpty
            ? [""] : Self.smallForms(of: run.console).map { ResultRenderer.consoleSectionSeparator + $0 }
        func smallest(_ values: [String]) -> Int {
            values.flatMap { value in consoles.map { counter.count(value + $0 + closing) } }.min() ?? 0
        }
        let smallestString = smallest(Self.smallForms(of: run.text).map { SnippetAnswer.stringLead + $0 })
        let smallestForm = min(smallestString, smallest(Self.smallForms(of: json)))

        for room in 0...Self.lastRoom {
            let text = try await answer.text(in: counter.budget(room), keepingFullTextsIn: FullTextStore())

            #expect(counter.count(text) <= max(room, smallestForm), "room \(room): \(text)")
            // The value has the priority: it is whole when a form with the whole
            // value fits.
            if room >= smallest([json]) {
                #expect(text.hasPrefix(json), "room \(room): \(text)")
            }
            if room >= smallestString {
                #expect(
                    text.hasPrefix(SnippetAnswer.stringLead) || text.hasPrefix(json), "room \(room): \(text)")
            }
        }
    }

    /// The mark of the console output alone makes these answers fit, and a count of
    /// each text alone replaced or cut the value.
    @Test(
        "the value is whole when the mark of the console makes the answer fit",
        arguments: [
            (GroupingCounter.smallSize, InterpreterValue.string(String(repeating: "x", count: 136)), 135, "[2 calls still run.]"),
            (GroupingCounter.usualSize, .object(["a": .string(String(repeating: "x", count: 128))]), 136, nil),
        ] as [(Int, InterpreterValue, Int, String?)])
    func theValueHasThePriority(_ size: Int, _ value: InterpreterValue, _ console: Int, _ notice: String?) async throws {
        let counter = GroupingCounter.groups(size)
        let output = String(repeating: "c", count: console)
        let answer = SnippetAnswer(
            .result(InterpreterResult(returnValue: value, consoleLines: [output]), notice: notice))
        let json = ResultRenderer.serialize(value)
        let closing = notice.map { "\n\n" + $0 } ?? ""
        let room = counter.count(json + ResultRenderer.consoleSectionSeparator + Self.mark(of: output) + closing)

        let text = try await answer.text(in: counter.budget(room), keepingFullTextsIn: FullTextStore())

        #expect(text.hasPrefix(json), "\(text)")
        #expect(counter.count(text) <= room)
    }

    /// The message of an error is one part, with a fixed text before it and after
    /// it. With groups of 4, a message of 136 characters gave 41 tokens in a room
    /// of 40, and the form with the mark has 40.
    @Test("an error is never too large when a form fits", arguments: [100, 130, 136, 150, 400], GroupingCounter.all)
    func anErrorIsCountedComplete(_ length: Int, _ counter: GroupingCounter) async throws {
        let error = InterpreterError(kind: .exception, message: String(repeating: "m", count: length))
        let answer = SnippetAnswer(.failure(error, toolErrors: nil, closing: "Correct it."))
        let parts = answer.wholeText.components(separatedBy: error.description)
        try #require(parts.count == 2)
        let smallest = try #require(
            Self.smallForms(of: error.description).map { counter.count(parts[0] + $0 + parts[1]) }.min())

        for room in 0...Self.lastRoom {
            let text = try await answer.text(in: counter.budget(room), keepingFullTextsIn: FullTextStore())

            #expect(counter.count(text) <= max(room, smallest), "room \(room): \(text)")
        }
    }
}
