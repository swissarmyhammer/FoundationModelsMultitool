import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The text of a `runCode` result that a model reads fits in the budget of the
/// host, and `fullText(id)` gives the rest (task `^f06gyk4`).
@Suite("runCode and the budget of the model", .ownsTemporaryDirectories)
struct RunCodeBudgetTests {
    /// A tool that answers with fixed JSON text.
    private struct AnsweringTool: Tool {
        let name = "answer"
        let description = "Answers with fixed JSON text."
        let json: String

        func call(arguments: NoArguments) async throws -> String { json }
    }

    /// Makes a `runCode` with one tool.
    private static func makeRunCode(json: String = "{}", configuration: MultiToolConfiguration = .default) throws
        -> MultiTool
    {
        MultiTool(
            registry: try MultiTool.Builder(mode: .open).addTool(AnsweringTool(json: json)).buildRegistry(),
            configuration: configuration)
    }

    /// Runs one snippet under a budget.
    private static func run(_ code: String, on runCode: MultiTool, in tokens: Int?) async throws -> String {
        try await withModelTextBudget(tokens.map { .units($0) }) {
            try await runCode.call(arguments: RunCodeArguments(code: code))
        }
    }

    /// Reads the string of a result that says that its value is a string.
    ///
    /// - Parameter text: The text that the model reads, or its shown part.
    /// - Returns: The string after ``SnippetAnswer/stringLead``.
    private static func string(in text: String) throws -> String {
        try #require(text.hasPrefix(SnippetAnswer.stringLead), "the text was: \(text)")
        return String(text.dropFirst(SnippetAnswer.stringLead.count))
    }

    /// The id and the offset that the mark of a cut names.
    private static func rest(in text: some StringProtocol) throws -> (id: String, offset: Int) {
        let match = try #require(
            String(text).firstMatch(of: /fullText\("([0-9A-Z]+)"\)\.slice\(([0-9]+)\)/), "the text was: \(text)")
        return (String(match.1), try #require(Int(match.2)))
    }

    @Test("a text at the limit is whole, and one token more gives the mark in the limit")
    func theLimit() async throws {
        let runCode = try Self.makeRunCode()
        let code = #"return ["x".repeat(496)];"#

        let whole = try await Self.run(code, on: runCode, in: 500)
        let cut = try await Self.run(code, on: runCode, in: 499)

        #expect(whole == "[\"" + String(repeating: "x", count: 496) + "\"]")
        #expect(shownPart(of: cut)?.isEmpty == false, "the text was: \(cut)")
        #expect(cut.utf16.count <= 499)
    }

    @Test("with a full context, a short value is whole", arguments: ["5", #""abc""#, "null"])
    func aShortValueInAFullContext(_ value: String) async throws {
        #expect(try await Self.run("return \(value);", on: try Self.makeRunCode(), in: 0) == value)
    }

    /// A string that does not fit as JSON has no quotes. The model must not read
    /// it as the object or the number that its text can be.
    @Test("a string that has no quotes in the result comes after a text that says that it is a string")
    func theModelSeesAString() async throws {
        let runCode = try Self.makeRunCode()
        // Each quote has an escape in the JSON text, thus only the string fits.
        let string = #"{"a":"# + String(repeating: "\"", count: 400) + "}"
        let code = "return \(ToolAPIRenderer.jsStringLiteral(string));"
        let tokens = SnippetAnswer.stringLead.count + string.count

        let whole = try await Self.run(code, on: runCode, in: tokens)
        let cut = try await Self.run(code, on: runCode, in: tokens - 1)

        #expect(whole == SnippetAnswer.stringLead + string)
        #expect(string.hasPrefix(try Self.string(in: #require(shownPart(of: cut)))))
        #expect(cut.utf16.count <= tokens - 1)
    }

    @Test("with no budget, and with a room that is not known, the text is whole")
    func noBudget() async throws {
        let runCode = try Self.makeRunCode()
        let code = #"console.log("c".repeat(9000)); return "x".repeat(9000);"#
        let expected =
            "\"" + String(repeating: "x", count: 9000) + "\"" + ResultRenderer.consoleSectionSeparator
            + String(repeating: "c", count: 9000)

        #expect(try await Self.run(code, on: runCode, in: nil) == expected)
        let notKnown = try await withModelTextBudget(.units(nil)) {
            try await runCode.call(arguments: RunCodeArguments(code: code))
        }
        #expect(notKnown == expected)
    }

    @Test("the return value has priority over the console output")
    func theReturnValueComesFirst() async throws {
        let value = "\"" + String(repeating: "x", count: 400) + "\""

        let text = try await Self.run(
            #"console.log("c".repeat(2000)); return "x".repeat(400);"#, on: try Self.makeRunCode(), in: 900)

        let sections = text.components(separatedBy: ResultRenderer.consoleSectionSeparator)
        try #require(sections.count == 2)
        #expect(sections[0] == value)
        #expect(shownPart(of: sections[1])?.isEmpty == false)
        #expect(text.utf16.count <= 900)
    }

    @Test("when the return value is cut, the console output is the mark alone, and each one has its own id")
    func bothAreCut() async throws {
        let runCode = try Self.makeRunCode()

        let text = try await Self.run(
            #"console.log("c".repeat(2000)); return "x".repeat(2000);"#, on: runCode, in: 600)

        let sections = text.components(separatedBy: ResultRenderer.consoleSectionSeparator)
        try #require(sections.count == 2)
        #expect(try Self.string(in: #require(shownPart(of: sections[0]))).isEmpty == false)
        #expect(shownPart(of: sections[1]) == "")
        #expect(text.utf16.count <= 600)
        let console = try Self.rest(in: sections[1])
        #expect(try Self.rest(in: sections[0]).id != console.id)
        #expect(
            try await Self.run(#"return fullText("\#(console.id)") === "c".repeat(2000);"#, on: runCode, in: nil)
                == "true")
    }

    @Test("the shown part and the rest of fullText are the original text, also with emoji")
    func theRestIsComplete() async throws {
        let runCode = try Self.makeRunCode()
        let original = #"(Array.from({ length: 300 }, (_, i) => "\u{1F468}\u{200D}\u{1F469} \"" + i + "\"\n").join(""))"#

        let text = try await Self.run("return \(original);", on: runCode, in: 900)

        let shown = try Self.string(in: #require(shownPart(of: text), "the text was: \(text)"))
        let rest = try Self.rest(in: text)
        #expect(shown.utf16.count == rest.offset)
        let isEqual = try await Self.run(
            """
            return \(ToolAPIRenderer.jsStringLiteral(shown)) + fullText("\(rest.id)").slice(\(rest.offset)) === \(original);
            """, on: runCode, in: nil)
        #expect(isEqual == "true")
    }

    /// The model copies the snippet of each mark. The text must not get one
    /// more level of escapes at each step, and the id must stay the same.
    @Test("a model that follows each mark reads the JSON text of a long value part by part")
    func theMarksLeadToTheEnd() async throws {
        let runCode = try Self.makeRunCode()
        let value = #"{ lines: Array.from({ length: 60 }, (_, i) => "line \"" + i + "\"") }"#
        let original = try await Self.run("return \(value);", on: runCode, in: nil)

        var text = try await Self.run("return \(value);", on: runCode, in: 500)
        var read = ""
        var ids: Set<String> = []
        while let shown = shownPart(of: text) {
            try #require(!shown.isEmpty)
            let rest = try Self.rest(in: text)
            // The first result is the object. Each later one is a string.
            read += read.isEmpty ? shown : try Self.string(in: shown)
            ids.insert(rest.id)
            text = try await Self.run(
                "return fullText(\"\(rest.id)\").slice(\(rest.offset));", on: runCode, in: 500)
        }
        // The last part fits, as the JSON text of a string or as the string
        // itself.
        read += try (try? JSONDecoder().decode(String.self, from: Data(text.utf8))) ?? Self.string(in: text)

        #expect(read == original)
        #expect(ids.count == 1)
    }

    @Test("a nested run and a copy of the tool read the same full texts, and another session does not")
    func theStoreBelongsToTheSession() async throws {
        let runCode = try Self.makeRunCode()
        let copy = runCode
        let rest = try Self.rest(in: await Self.run(#"return "x".repeat(900);"#, on: runCode, in: 300))
        let code = #"return fullText("\#(rest.id)").length;"#

        #expect(try await Self.run(code, on: copy, in: nil) == "900")
        let nested = try await Self.run(
            "return await tools.runCode(\(ToolAPIRenderer.jsStringLiteral(code)));", on: runCode, in: nil)
        #expect(nested.hasPrefix("900"), "the text was: \(nested)")
        let other = try await Self.run(code, on: try Self.makeRunCode(), in: nil)
        #expect(
            other.contains(
                "no full text has the id \"\(rest.id)\" in this session now. "
                    + "Run the snippet that made the result again."),
            "the text was: \(other)")
    }

    @Test("a fork reads the full texts from before the fork, and no session reads the later texts of the other")
    func aForkHasItsOwnStore() async throws {
        let source = try Self.makeRunCode()
        let fullText = { (id: String) in #"return fullText("\#(id)").length;"# }
        let before = try Self.rest(in: await Self.run(#"return "a".repeat(901);"#, on: source, in: 300)).id
        let fork = try #require(source.forked() as? MultiTool)
        let ofSource = try Self.rest(in: await Self.run(#"return "b".repeat(902);"#, on: source, in: 300)).id
        let ofFork = try Self.rest(in: await Self.run(#"return "c".repeat(903);"#, on: fork, in: 300)).id

        #expect(try await Self.run(fullText(before), on: source, in: nil) == "901")
        #expect(try await Self.run(fullText(before), on: fork, in: nil) == "901")
        #expect(try await Self.run(fullText(ofSource), on: source, in: nil) == "902")
        #expect(try await Self.run(fullText(ofSource), on: fork, in: nil).contains("no full text has the id"))
        #expect(try await Self.run(fullText(ofFork), on: fork, in: nil) == "903")
        #expect(try await Self.run(fullText(ofFork), on: source, in: nil).contains("no full text has the id"))
    }

    @Test("the store goes away with the tools of the session")
    func theStoreIsFreed() throws {
        weak var store: FullTextStore?
        do {
            let runCode = try Self.makeRunCode()
            store = runCode.fullTexts
            #expect(store != nil)
        }
        #expect(store == nil)
    }

    @Test("fullText with no id throws an error that the snippet can catch")
    func malformedID() async throws {
        let text = try await Self.run(
            "try { fullText(3); } catch (error) { return String(error); }", on: try Self.makeRunCode(), in: nil)

        #expect(text.contains("needs the id string"), "the text was: \(text)")
    }

    // MARK: - A failure

    @Test("a long error message is cut, and the repair directive stays")
    func aLongFailure() async throws {
        let text = try await Self.run(
            #"throw new Error("x".repeat(5000));"#, on: try Self.makeRunCode(), in: 600)

        #expect(shownPart(of: text)?.contains("xxx") == true, "the text was: \(text)")
        #expect(text.hasSuffix("\n\n" + RepairDirective.repairSnippet.closingLine))
        #expect(text.utf16.count <= 600)
    }

    /// The record had a limit of 300 characters for each error and of 5 errors.
    @Test("the errors of the tool calls are whole when they fit")
    func theToolErrorsAreWhole() async throws {
        let messages = (0..<8).map { "\($0)" + String(repeating: "e", count: 400) }
        let json = try #require(String(data: try JSONEncoder().encode(["errors": messages]), encoding: .utf8))

        let text = try await Self.run(
            #"await tools.answer({}); throw new Error("boom");"#, on: try Self.makeRunCode(json: json), in: 9_000)

        #expect(messages.allSatisfy { text.contains("tools.answer: \($0)") })
        #expect(text.hasSuffix(".\n\n" + RepairDirective.repairSnippet.closingLine))
    }

    @Test("the errors of the tool calls are cut before the message of the failure")
    func theToolErrorsAreCut() async throws {
        let json = #"{"errors":["\#(String(repeating: "e", count: 3000))"]}"#
        let runCode = try Self.makeRunCode(json: json)

        let text = try await Self.run(#"await tools.answer({}); throw new Error("boom");"#, on: runCode, in: 700)

        #expect(text.hasPrefix("\(InterpreterError.Kind.exception.repairableErrorSummary): "))
        #expect(text.contains("boom"))
        #expect(shownPart(of: text)?.hasSuffix("eee") == true, "the text was: \(text)")
        #expect(text.hasSuffix(RepairDirective.repairSnippet.closingLine))
        #expect(text.utf16.count <= 700)
        let rest = try Self.rest(in: text)
        let length = try await Self.run(#"return fullText("\#(rest.id)").length;"#, on: runCode, in: nil)
        #expect(length == "\("tools.answer: ".count + 3000 + 1)")
    }

    /// A nested snippet with a long value and a long console. It has console
    /// output, thus `tools.runCode` throws its text.
    private static let longNestedCall =
        "await tools.runCode("
        + ToolAPIRenderer.jsStringLiteral(#"console.log("c".repeat(9000)); return "x".repeat(9000);"#) + ");"

    @Test("a snippet that catches the error of a nested run reads the full text, also with a small budget")
    func theCaughtNestedErrorIsWhole() async throws {
        let code = """
            try { \(Self.longNestedCall) } catch (error) {
              const text = String(error);
              return text.includes("x".repeat(9000)) && text.includes("c".repeat(9000)) && !text.includes("fullText");
            }
            """

        #expect(try await Self.run(code, on: try Self.makeRunCode(), in: 600) == "true")
    }

    @Test("the error of a nested run that no snippet catches fits in the budget, and fullText gives the rest")
    func theUncaughtNestedErrorFits() async throws {
        let runCode = try Self.makeRunCode()

        let text = try await Self.run(Self.longNestedCall, on: runCode, in: 600)

        #expect(shownPart(of: text)?.contains("xxx") == true, "the text was: \(text)")
        #expect(text.utf16.count <= 600)
        let rest = try Self.rest(in: text)
        let isWhole = try await Self.run(
            #"return fullText("\#(rest.id)").includes("c".repeat(9000));"#, on: runCode, in: nil)
        #expect(isWhole == "true")
    }

    // MARK: - The mail

    @Test("the mail of a background run fits in the budget, also when the run fails")
    func theMailFits() async throws {
        let runCode = try Self.makeRunCode(configuration: MultiToolConfiguration(inlineSettleGrace: 0))

        for (code, isFailure) in [(#"return "x".repeat(5000);"#, false), (#"throw new Error("x".repeat(5000));"#, true)] {
            let mail = try await settledMail(
                of: runCode, calledWith: RunCodeArguments(code: code), budget: .units(700))

            #expect(shownPart(of: mail.detail)?.contains("xxx") == true, "the mail was: \(mail.detail)")
            #expect(mail.detail.utf16.count <= 700)
            #expect(mail.value == (isFailure ? .string(mail.detail) : nil))
        }
    }

    /// The host that gives the budget of the real context.
    @Test("the result fits in the budget that a session of Router gives")
    func theBudgetOfRouter() async throws {
        try await withOuterRunContext { context in
            let budget = try #require(context.modelTextBudget)
            let left = try #require(await budget.tokensLeft())

            let text = try await runSnippet(
                "return Array(\(left + 100)).fill(\"word\").join(\" \");", through: try Self.makeRunCode(), under: context)

            #expect(shownPart(of: text)?.isEmpty == false)
            #expect(try await budget.countTokens(text) <= left)
        }
    }
}
