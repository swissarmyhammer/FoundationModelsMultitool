// `SnippetUnclosedTests` — a snippet that ends inside a construct that it
// opened names that construct and where it opened, and a template string
// closed with a quote at the end of its line is repaired (default24b
// django__django-14017 and django__django-14534: "Unexpected EOF (line 1)").

import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool

@Suite("SnippetUnclosedTests")
struct SnippetUnclosedTests {
    /// The shape of the run: a template string that a double quote closes, before ` });`.
    private static let quoteClosedTemplate = """
        const r = await tools.echo.say({ text: `cd /repo && python3 - <<'EOF'
        print("hi")
        EOF
        git diff --stat" });
        return r;
        """

    /// Runs a snippet on a surface with one `echo.say` verb.
    private func run(_ code: String) async throws -> String {
        let registry = try MultiTool.Builder(mode: .open)
            .addGroup(named: "echo", [UnclosedEchoTool()])
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    // MARK: - The hint

    @Test("an unclosed template string names where it opens and how its text ends")
    func templateHint() {
        let hint = SnippetUnclosed.hint(for: "const a = 1;\nconst r = f({ c: `abc\ndef\" });\nreturn r;")

        #expect(hint?.contains("template string") == true, "hint: \(hint ?? "nil")")
        #expect(hint?.contains("line 2, column 18") == true, "hint: \(hint ?? "nil")")
        #expect(hint?.contains("return r;") == true, "hint: \(hint ?? "nil")")
        #expect(hint?.contains("backtick") == true, "hint: \(hint ?? "nil")")
    }

    @Test("an unclosed string, bracket and block comment each get their own words")
    func otherHints() {
        #expect(SnippetUnclosed.hint(for: "const s = \"abc")?.contains("string that opens with \"") == true)
        #expect(SnippetUnclosed.hint(for: "f({ a: [1, 2")?.contains("`[` at line 1, column 8") == true)
        #expect(SnippetUnclosed.hint(for: "f(1); /* note")?.contains("comment") == true)
    }

    @Test("a backtick in a string, a comment or a regular expression does not count")
    func ignoredBackticks() {
        #expect(SnippetUnclosed.hint(for: "const a = \"`\"; // `\nconst b = /`/; return [a, b];") == nil)
    }

    @Test("a template string with a nested template string in ${} closes")
    func nestedTemplate() {
        #expect(SnippetUnclosed.hint(for: "const a = `x ${f(`y`)} z`; return a;") == nil)
    }

    // MARK: - The run

    @Test("django-14534: a template string closed with a quote before }); is repaired and runs, with a note")
    func quoteClosedTemplateRuns() async throws {
        let output = try await run(Self.quoteClosedTemplate)

        #expect(output.contains("git diff --stat"), "output was: \(output)")
        #expect(!output.contains("Unexpected EOF"), "output was: \(output)")
        #expect(output.contains(SnippetRepair.notePrefix), "output was: \(output)")
        #expect(output.contains("line 4"), "output was: \(output)")
    }

    @Test("a snippet that ends in an unclosed template string with no closer to repair names it in the error")
    func unrepairableTemplateNamesIt() async throws {
        let output = try await run("const r = await tools.echo.say({ text: `abc\ndef\nghi });\nreturn r;")

        #expect(output.contains("template string"), "output was: \(output)")
        #expect(output.contains("line 1, column 40"), "output was: \(output)")
    }

    // MARK: - Shell comments (default24b django__django-14997: "Invalid character: '#' (line 1)")

    /// The shape of the run: shell comments on their own lines, one indented.
    private static let hashCommented = """
        # Revert the fix temporarily
        const r = await tools.echo.say({ text: "a # b" });
          # Run new test (expect fail)
        const s = `x
        # not a comment
        y`;
        return [r, s];
        """

    @Test("django-14997: a # comment at the start of a line runs as a // comment, with a note")
    func hashCommentsRun() async throws {
        let output = try await run(Self.hashCommented)

        #expect(!output.contains("Invalid character"), "output was: \(output)")
        #expect(output.contains("a # b"), "output was: \(output)")
        #expect(output.contains("# not a comment"), "output was: \(output)")
        #expect(output.contains(SnippetRepair.notePrefix), "output was: \(output)")
        #expect(output.contains("lines 1 and 3"), "output was: \(output)")
    }

    // MARK: - Python in a snippet (default24b django__django-14999)

    @Test("a Python conversion in a template placeholder runs as JSON.stringify or String, with a note")
    func fStringConversionRuns() async throws {
        let output = try await run(
            #"""
            const repo = "/repo";
            const n = 3;
            const script = `import sys
            REPO = ${repo!r}
            N = ${n!s:>4}
            `;
            return script;
            """#)

        let unescaped = output.replacingOccurrences(of: #"\/"#, with: "/")
        #expect(unescaped.contains(#"REPO = \"/repo\"\nN = 3"#), "output was: \(output)")
        #expect(output.contains(SnippetRepair.notePrefix), "output was: \(output)")
        #expect(output.contains("JSON.stringify(repo)"), "output was: \(output)")
    }

    @Test("repr and str give Python literals, and a repr of the snippet's own wins")
    func reprAndStrGivePythonLiterals() async throws {
        let output = try await run(
            #"""
            return [repr("a\"b"), repr([1, true, null, "x"]), repr({ k: 1.5, f: false }), str("s"), str(null), str(2)];
            """#)
        let own = try await run(#"const repr = () => "mine"; return repr(1);"#)

        let values = try JSONDecoder().decode([String].self, from: Data(output.utf8))
        #expect(values == [#""a\"b""#, #"[1, True, None, "x"]"#, #"{"k": 1.5, "f": False}"#, "s", "None", "2"])
        #expect(own == #""mine""#, "output was: \(own)")
    }

    @Test("a private class field and a # in a string or a template are no comments")
    func hashCandidatesLeaveCodeAlone() {
        let code = "class A {\n  #x = 1;\n  get() { return this.#x; }\n}\n# note\nconst s = \"\\n# no\";"
        let candidates = SnippetUnclosed.hashCommentCandidates(code)

        #expect(candidates.map(\.code) == [code.replacingOccurrences(of: "\n# note", with: "\n// note")])
    }
}

/// The arguments of ``UnclosedEchoTool``.
@Generable
struct UnclosedEchoArguments {
    /// The text to give back.
    let text: String
}

/// A verb that gives back its text.
struct UnclosedEchoTool: Tool {
    let name = "say"
    let description = "Gives back the text."
    func call(arguments: UnclosedEchoArguments) async throws -> String {
        arguments.text
    }
}
