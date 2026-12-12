import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The lines of the output that a report of `execute` shows.
///
/// A report has no count of lines with no source (card `^442p8ys`). A call
/// with no budget, and a snippet, get every stored line. A call that a host
/// mounts directly gets the last lines that fit in the room of the model, and
/// a note with the range of the rest, which `read shell` gives.
@Suite("ShellExecuteTailTests", .ownsTemporaryDirectories)
struct ShellExecuteTailTests {

    /// Owns the temporary directories this test makes.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test.
    private static let testDirectoryNamePrefix = "shellexecutetail-tests"

    /// How many lines the long output has. Far more than the 32 lines that
    /// the report held before this card, and more than a room of the tests
    /// holds.
    private static let longLineCount = 1_000

    /// The free tokens of the room test.
    private static let roomUnits = 2_000

    /// The length of the one long line of the line test, longer than
    /// ``roomUnits``.
    private static let overlongLineLength = 3_000

    /// The text of the line of the one-line test, which has the length
    /// ``overlongLineLength``.
    private static let overlongLineCharacter = "x"

    /// What one line adds to a report besides its text: the line is in
    /// `output` and in `lines`, each time with its two quotes and a comma.
    private static let lineFrameCost = 3

    /// How many characters the note can gain or lose when one more line is
    /// shown: the numbers of the note have one digit more or less.
    private static let noteDigitSlack = 4

    /// Makes a store in a temporary directory this test owns.
    ///
    /// - Returns: A store that no other test shares.
    /// - Throws: When the directory or the store does not prepare.
    private func makeState() throws -> ShellState {
        try ShellState(
            preferredDirectory: scratch.makeShellStoreDirectory(prefix: Self.testDirectoryNamePrefix))
    }

    /// Runs one command through the verb as a host with `budget` mounts it.
    ///
    /// - Parameters:
    ///   - command: The command.
    ///   - budget: The budget of the host, or `nil` for none.
    /// - Returns: The rendered answer and the fields of the report.
    /// - Throws: What the call throws, or when the answer is not a report.
    private func answer(of command: String, budget: ModelTextBudget?) async throws -> (
        text: String, report: [String: Any]
    ) {
        let verb = ShellExecuteVerb.makeVerb(over: try makeState())
        let text = try await withModelTextBudget(budget, workingDirectory: nil) {
            try await verb.call(arguments: ExecuteArguments(command: command))
        }
        return (text, try ShellExecuteVerb.report(of: text))
    }

    @Test("a call with no budget shows every line of a long output")
    func aCallWithNoBudgetShowsEveryLine() async throws {
        let (_, report) = try await answer(of: "seq \(Self.longLineCount)", budget: nil)

        let output = try #require(report["output"] as? [String])
        #expect(output.count == Self.longLineCount)
        #expect(report["outputNote"] == nil)
    }

    @Test("a call whose room is not known shows every line of a long output")
    func aCallWithAnUnknownRoomShowsEveryLine() async throws {
        let (_, report) = try await answer(of: "seq \(Self.longLineCount)", budget: .units(nil))

        #expect((report["output"] as? [String])?.count == Self.longLineCount)
    }

    @Test("a call with a room shows the last lines that fit, and the report fits")
    func aCallWithARoomShowsTheLastLinesThatFit() async throws {
        let (text, report) = try await answer(
            of: "seq \(Self.longLineCount)", budget: .units(Self.roomUnits))

        let output = try #require(report["output"] as? [String])
        #expect(text.utf16.count <= Self.roomUnits)
        #expect(output.last == "\(Self.longLineCount): \(Self.longLineCount)")
        #expect(output.count < Self.longLineCount)
        #expect(report["lineCount"] as? Int == Self.longLineCount)
    }

    @Test("the lines that are shown are as many as fit: one more line would not fit")
    func theShownLinesAreTheMostThatFit() async throws {
        let (text, report) = try await answer(
            of: "seq \(Self.longLineCount)", budget: .units(Self.roomUnits))

        let output = try #require(report["output"] as? [String])
        let nextLine = "\(Self.longLineCount - output.count): \(Self.longLineCount - output.count)"
        let cost = 2 * (nextLine.utf16.count + Self.lineFrameCost)
        #expect(text.utf16.count + cost + Self.noteDigitSlack > Self.roomUnits, "text was \(text.utf16.count)")
    }

    @Test("the note of the shown lines names the range that read shell gives for the rest")
    func theNoteNamesTheRangeOfTheRest() async throws {
        let (_, report) = try await answer(
            of: "seq \(Self.longLineCount)", budget: .units(Self.roomUnits))

        let output = try #require(report["output"] as? [String])
        let note = try #require(report["outputNote"] as? String)
        let restEnd = Self.longLineCount - output.count
        #expect(note.contains("start 1 and end \(restEnd)"), "note was: \(note)")
    }

    @Test("a last line that alone does not fit in the room is not shown, and the note names it")
    func aLineThatDoesNotFitIsLeftToReadShell() async throws {
        let command = "printf '%\(Self.overlongLineLength)s\\n' '' | tr ' ' \(Self.overlongLineCharacter)"
        let (text, report) = try await answer(of: command, budget: .units(Self.roomUnits))

        #expect(text.utf16.count <= Self.roomUnits)
        #expect((report["output"] as? [String])?.isEmpty == true)
        #expect(report["lineCount"] as? Int == 1)
        let note = try #require(report["outputNote"] as? String)
        #expect(note.contains("start 1 and end 1"), "note was: \(note)")
    }

    @Test("an output that fits in the room is shown whole, with no note")
    func anOutputThatFitsHasNoNote() async throws {
        let (_, report) = try await answer(of: "seq 3", budget: .units(Self.roomUnits))

        #expect((report["output"] as? [String])?.count == 3)
        #expect(report["outputNote"] == nil)
    }
}
