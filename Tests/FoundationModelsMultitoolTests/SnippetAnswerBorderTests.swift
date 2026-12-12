import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The complete text of an answer with a string fits when one of its forms fits,
/// and it is never larger than its smallest form (task `^f06gyk4`).
///
/// A string has four smallest forms: its full JSON text, the mark of the cut JSON
/// text, the line about a string with the full string, and that line with the mark
/// of the cut string. Each case has a string with a size around one border between
/// two of these forms. Each case then tries the rooms around the size of each form.
@Suite("SnippetAnswer at each border of its forms")
struct SnippetAnswerBorderTests {
    /// The mark of a cut that shows no character, with an id as the store makes it.
    ///
    /// - Parameter count: The UTF-16 units of the full text.
    /// - Returns: The mark.
    static func mark(of count: Int) -> String {
        "[cut: characters 0 to 0 of \(count) are shown. Read the rest in a runCode snippet: "
            + "return (await fullText(\"\(String(repeating: "0", count: 26))\")).slice(0);]"
    }

    /// The size of the line about a string.
    private static let lead = SnippetAnswer.stringLead.utf16.count

    /// The size of the mark of a text with three digits in its size.
    private static let markSize = mark(of: 100).utf16.count

    /// The sizes around one border.
    ///
    /// - Parameter size: The size at the border.
    /// - Returns: The sizes from the border minus 3 to the border plus 3, with none
    ///   below zero. A quote on each side of a JSON text moves a border by 2.
    private static func around(_ size: Int) -> [Int] {
        (size - 3...size + 3).filter { $0 >= 0 }
    }

    /// One string, and the console output beside it.
    struct Case: Sendable, CustomTestStringConvertible {
        /// The string.
        let string: String

        /// The console output, or an empty text for none.
        let console: String

        var testDescription: String {
            "\(string.utf16.count) of \(string.first.map(String.init) ?? "nothing"), console \(console.utf16.count)"
        }
    }

    /// Each size around 0, the line, the mark, and the line with the mark, and one
    /// large size. A quote needs two units in JSON, and an `x` needs one.
    static let cases = [0, lead, markSize, markSize + lead, 1000].flatMap(around).flatMap { count in
        ["x", "\""].flatMap { character in
            [0, markSize, 400].map { console in
                Case(
                    string: String(repeating: character, count: count),
                    console: String(repeating: "c", count: console))
            }
        }
    }

    @Test("the answer fits when a form fits, and else it is the smallest form", arguments: cases)
    func theSmallestFormWins(_ testCase: Case) async throws {
        let string = testCase.string
        let json = ResultRenderer.serialize(.string(string))
        let answer = SnippetAnswer(
            .result(
                InterpreterResult(
                    returnValue: .string(string), consoleLines: testCase.console.isEmpty ? [] : [testCase.console]),
                notice: nil))
        let whole = answer.wholeText
        let smallestConsole =
            testCase.console.isEmpty
            ? 0
            : ResultRenderer.consoleSectionSeparator.utf16.count
                + min(testCase.console.utf16.count, Self.mark(of: testCase.console.utf16.count).utf16.count)
        let forms = [
            json.utf16.count, Self.mark(of: json.utf16.count).utf16.count, Self.lead + string.utf16.count,
            Self.lead + Self.mark(of: string.utf16.count).utf16.count,
        ].map { $0 + smallestConsole }
        let smallest = try #require(forms.min())
        let rooms = Set(([0, whole.utf16.count] + forms).flatMap(Self.around))

        for room in rooms.sorted() {
            let store = FullTextStore()
            let text = try await answer.text(in: .units(room), keepingFullTextsIn: store)
            let size = text.utf16.count

            #expect(size <= max(room, smallest), "room \(room): \(text)")
            #expect(whole.utf16.count > room || text == whole, "room \(room): \(text)")
            #expect(size <= whole.utf16.count || size <= room, "room \(room): \(text)")
            // The model reads the value, or it reads how to get it.
            let hasValue = text.hasPrefix(json) || text.hasPrefix(SnippetAnswer.stringLead + string)
            let kept = text.matches(of: /fullText\("([0-9A-Z]+)"\)/).compactMap { store.text(withID: String($0.1)) }
            #expect(hasValue || kept.contains(json) || kept.contains(string), "room \(room): \(text)")
        }
    }
}
