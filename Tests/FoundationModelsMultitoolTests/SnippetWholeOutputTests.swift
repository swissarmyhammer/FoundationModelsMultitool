// `SnippetWholeOutputTests` — inside a snippet, the result of
// `tools.shell.run` holds the whole output, not the 32-line tail
// ("Postel's rule": be liberal in what you accept).
//
// checked24 django__django-13710, session 01M77V76GMQNDW5HVXDF4RCQ5K, seq
// 4675…5168: the snippet filtered `r.output` for `^(FAIL|ERROR):`, but
// `r.output` held only the last 32 lines, each "N: text". The FAIL headers
// sat at lines 560–606 of 624, the filter found nothing, and the model ran
// the full suite again, about 9 times. `maxOutputChars: 200000` was ignored
// without a word.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("A snippet reads the whole output of a command", .ownsTemporaryDirectories)
struct SnippetWholeOutputTests {

    /// A command that prints 100 lines, with `FAIL: test_x` at line 10.
    private static let hundredLines =
        #"i=1; while [ $i -le 100 ]; do if [ $i = 10 ]; then echo "FAIL: test_x"; else echo "line $i"; fi; i=$((i+1)); done"#

    /// Runs a snippet with the shell capability in a new root folder.
    ///
    /// - Parameter code: Gives the snippet for the root folder.
    /// - Returns: The answer of `runCode`.
    private static func run(_ code: (URL) -> String) async throws -> String {
        let root = makeRoot()
        let registry = try MultiTool.Builder(mode: .open)
            .withShell(storeDirectory: root.appendingPathComponent(".shell"), defaultWorkingDirectory: root)
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code(root)))
    }

    /// Runs a snippet that does not use the root folder.
    ///
    /// - Parameter code: The snippet.
    /// - Returns: The answer of `runCode`.
    private static func run(_ code: String) async throws -> String {
        try await run { _ in code }
    }

    /// Makes a root folder that the suite removes.
    private static func makeRoot() -> URL {
        TestSupport.makeTemporaryDirectory(named: "SnippetWholeOutputTests")
    }

    /// Makes the verb with no capability around it, over a new store.
    ///
    /// - Returns: The verb, its store, and the root folder of the store.
    /// - Throws: When the store does not open.
    private static func makeVerb() throws -> (verb: Execute, state: ShellState, root: URL) {
        let root = makeRoot()
        let state = try ShellState(preferredDirectory: root.appendingPathComponent(".shell"))
        return (Execute(runner: ShellRunner(state: state)), state, root)
    }

    @Test("checked24 13710: filtering r.output for a header finds a line before the tail")
    func filteringOutputFindsAnEarlyLine() async throws {
        let output = try await Self.run(
            #"const r = await tools.shell.run({ command: \#(Self.jsString(Self.hundredLines)) }); "#
                + #"return r.output.filter(l => /^FAIL:/.test(l));"#)

        #expect(output.hasPrefix(#"["FAIL: test_x"]"#), "output was: \(output)")
    }

    @Test("r.lines holds every line, numbered")
    func linesHoldsEveryLineNumbered() async throws {
        let output = try await Self.run(
            #"const r = await tools.shell.run({ command: \#(Self.jsString(Self.hundredLines)) }); "#
                + #"return [r.lines.length, r.lines[9], r.output.length, r.text.split("\n").length];"#)

        #expect(output.hasPrefix(#"[100,"10: FAIL: test_x",100,100]"#), "output was: \(output)")
    }

    /// The old code kept only the last 20000 lines, with no mark.
    @Test("a snippet gets each line of a long output, from the first line")
    func aLongOutputKeepsItsFirstLine() async throws {
        let output = try await Self.run(
            #"const r = await tools.shell.run({ command: "seq 1 20001" }); "#
                + #"return [r.lineCount, r.output.length, r.output[0], r.lines[0]];"#)

        #expect(output.hasPrefix(#"[20001,20001,"1","1: 1"]"#), "output was: \(output)")
    }

    /// A command that prints one line of 5000 characters. Its report is longer
    /// than the text that a model reads.
    private static let longLine = "head -c 5000 /dev/zero | tr '\\0' x"

    /// The old code cut the report at 4000 characters and read its fields again
    /// from the store. A field that is not in the store, such as `note`, was
    /// lost with no mark.
    @Test("a snippet gets each field of a report that is too long for a model")
    func aLongReportKeepsItsNote() async throws {
        let output = try await Self.run { root in
            "const r = await tools.shell.run({ command: \(Self.jsString(Self.longLine)), "
                + "workingDirectory: \(Self.jsString(root.lastPathComponent)) }); "
                + "return [r.exitCode, r.output[0].length, typeof r.note];"
        }

        #expect(output.hasPrefix(#"[0,5000,"string"]"#), "output was: \(output)")
    }

    /// A host can mount the verb directly on a session. The model then reads
    /// the report, thus the report fits in the budget of the host.
    @Test("the report of a direct call fits in the budget of the host, and is whole with no budget")
    func aDirectCallFitsInTheBudget() async throws {
        let (verb, _, _) = try Self.makeVerb()

        // No folder: the shell has no default folder; the temporary folder holds only the store.
        let cut = try await withModelTextBudget(.units(1_000), workingDirectory: nil) {
            try await verb.call(arguments: ExecuteArguments(command: Self.longLine))
        }
        let whole = try await verb.call(arguments: ExecuteArguments(command: Self.longLine))

        // The one line does not fit in the room: the report leaves it out, names
        // the range of it, and fits in the room.
        let cutReport = try ShellExecuteVerb.report(of: cut)
        #expect((cutReport["output"] as? [String])?.isEmpty == true, "the report was: \(cut)")
        #expect((cutReport["outputNote"] as? String)?.contains("start 1 and end 1") == true, "the report was: \(cut)")
        #expect(cut.utf16.count <= 1_000)
        #expect(whole.contains(String(repeating: "x", count: 5000)))
    }

    /// A store that does not read must not look like a command that printed
    /// nothing.
    @Test("a report tells when the stored output cannot be read")
    func anUnreadableStoreIsTold() async throws {
        let (verb, state, _) = try Self.makeVerb()
        let report = try await verb.call(arguments: ExecuteArguments(command: "echo hi"))
        let records = await state.listCommands()
        let record = try #require(records.first)
        let commandID = record.id
        try FileManager.default.removeItem(at: record.output.folder)

        let fields = await Execute.reportFields(of: commandID, in: state)
        #expect(Self.note(of: fields)?.contains("could not be read") == true, "fields were: \(fields)")
        for field in ["output", "lines", "lineCount"] { #expect(fields[field] == .null, "\(field)") }

        guard case .object(let value) = await verb.snippetValue(ofOutput: report) else {
            Issue.record("the snippet got no object")
            return
        }
        #expect(Self.note(of: value)?.contains("could not be read") == true, "fields were: \(value)")
        #expect(value[Execute.wholeOutputField] == nil)
        // The tail of the report would look like the whole output.
        for field in ["output", "lines", "lineCount"] { #expect(value[field] == .null, "\(field)") }
    }

    /// The report has the note of a store that did not read. The snippet reads
    /// the store again, and then it has the whole output.
    @Test("a snippet that reads the store after the report could not gets the output with no note")
    func aSecondReadThatSucceedsRemovesTheNote() async throws {
        let (verb, state, root) = try Self.makeVerb()
        _ = try await verb.call(arguments: ExecuteArguments(command: "echo hi"))
        let records = await state.listCommands()
        let record = try #require(records.first)
        let commandID = record.id
        let aside = root.appendingPathComponent("aside")
        try FileManager.default.moveItem(at: record.output.folder, to: aside)
        let unread = await Execute.reportFields(of: commandID, in: state)
        try #require(Self.note(of: unread) != nil)
        try FileManager.default.moveItem(at: aside, to: record.output.folder)

        guard case .object(let fields) = await verb.snippetValue(ofOutput: ResultRenderer.serialize(.object(unread)))
        else {
            Issue.record("the snippet got no object")
            return
        }
        #expect(Self.note(of: fields) == nil)
        #expect(fields["lineCount"] == .number(1))
        #expect(fields["output"] == .array([.string("1: hi")]))
        #expect(fields[Execute.wholeOutputField] == .array([.string("hi")]))
    }

    /// The text of the `outputNote` field, or `nil`.
    private static func note(of fields: [String: InterpreterValue]) -> String? {
        guard case .string(let note)? = fields["outputNote"] else { return nil }
        return note
    }

    /// The report has no count of lines with no source: with no room limit, it
    /// holds every line and has no note about the rest.
    @Test("a snippet that returns r gets every line in the report, and no note about a rest")
    func returningTheReportKeepsEveryLine() async throws {
        let output = try await Self.run(
            #"const r = await tools.shell.run({ command: \#(Self.jsString(Self.hundredLines)) }); return r;"#)

        #expect(output.contains(#""lineCount":100"#), "output was: \(output)")
        #expect(output.contains(#""100: line 100""#), "output was: \(output)")
        #expect(output.contains(#""10: FAIL: test_x""#), "output was: \(output)")
        #expect(!output.contains("outputNote"), "output was: \(output)")
    }

    @Test("checked24 13710: maxOutputChars is not an argument, and the result says so")
    func aMaxOutputArgumentGetsANote() async throws {
        let output = try await Self.run(
            #"const r = await tools.shell.run({ command: "echo hi", maxOutputChars: 200000 }); return r;"#)

        #expect(output.contains("maxOutputChars"), "output was: \(output)")
        #expect(output.contains("whole output"), "output was: \(output)")
    }

    /// `text` as a JavaScript string literal.
    private static func jsString(_ text: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [text])
        return String(String(data: data, encoding: .utf8)!.dropFirst().dropLast())
    }
}
