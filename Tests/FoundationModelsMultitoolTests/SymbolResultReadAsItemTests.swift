import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

// SWE-bench run noqueue24. Two snippets read a list result the way the model
// meant it rather than the way it is shaped:
//
// - django__django-13447, seq 212: `trim(s1)` reads `s.file`, `s.startLine`
//   and `s.text` off the whole `getSymbol` result, as if a `maxResults: 1`
//   query gave one symbol. The result is `{ query, symbols: [...] }`, so
//   `s.text` was `undefined`.
// - django__django-13710, seq 1351: `grep.matches[0]` on a `grepCode` that
//   matched nothing, then `m.startLine`. The list is empty; the shape is right.
//
// `getSymbol` and `grepCode` are now fields of the GraphQL group `code`. The
// snippet verbs of the `code` tool, `searchSymbols` and `search`, answer a
// page whose list is `items`, thus the snippets here call them.

/// The arguments of the stand-in `searchSymbols` and `search`.
@Generable
struct SymbolReadArguments {
    @Guide(description: "The symbol or the pattern.")
    var query: String?
    @Guide(description: "The pattern.")
    var pattern: String?
    @Guide(description: "The file glob.")
    var filePattern: String?
    @Guide(description: "The most results.")
    var maxResults: Int?
}

/// One symbol, with the fields of FoundationModelsCodeContext `SymbolMatch`.
@Generable
struct SymbolReadMatch {
    @Guide(description: "The name.")
    var name: String
    @Guide(description: "The qualified path.")
    var qualifiedPath: String
    @Guide(description: "The file.")
    var filePath: String
    @Guide(description: "The first line.")
    var startLine: Int
    @Guide(description: "The last line.")
    var endLine: Int
    @Guide(description: "The source.")
    var text: String
}

/// The result of the stand-in `searchSymbols`: a page of symbols.
@Generable
struct SymbolReadResult {
    @Guide(description: "The query.")
    var query: String
    @Guide(description: "The symbols.")
    var items: [SymbolReadMatch]
}

/// One grep match, with the fields of FoundationModelsCodeContext
/// `GrepCodeMatch`.
@Generable
struct SymbolReadGrepMatch {
    @Guide(description: "The file.")
    var filePath: String
    @Guide(description: "The first line.")
    var startLine: Int
    @Guide(description: "The text.")
    var text: String
}

/// The result of the stand-in `search`: a page of matches.
@Generable
struct SymbolReadGrepResult {
    @Guide(description: "The pattern.")
    var pattern: String
    @Guide(description: "The matches.")
    var items: [SymbolReadGrepMatch]
}

/// A stand-in for `code.searchSymbols`: one symbol for each query, whose
/// name is the last part of the query, except `Nothing.there`, which matches
/// nothing.
struct SymbolReadGetSymbolTool: Tool {
    let name = "searchSymbols"
    let description = "Gets a symbol and its source."
    func call(arguments: SymbolReadArguments) async throws -> SymbolReadResult {
        let query = arguments.query ?? ""
        guard query != "Nothing.there" else { return SymbolReadResult(query: query, items: []) }
        let name = String(query.split(separator: ".").last ?? "")
        let symbol = SymbolReadMatch(
            name: name, qualifiedPath: query, filePath: "django/contrib/admin/sites.py",
            startLine: 10, endLine: 20, text: "def \(name)(self, request):\n    pass")
        return SymbolReadResult(query: query, items: [symbol])
    }
}

/// A stand-in for `code.search` that matches nothing.
struct SymbolReadEmptyGrepTool: Tool {
    let name = "search"
    let description = "Greps the indexed code."
    func call(arguments: SymbolReadArguments) async throws -> SymbolReadGrepResult {
        SymbolReadGrepResult(pattern: arguments.pattern ?? "", items: [])
    }
}

@Suite("SymbolResultReadAsItemTests")
struct SymbolResultReadAsItemTests {
    /// The snippet of django__django-13447 seq 212, with the verb of today.
    private static let trimSnippet = """
        const s1 = await tools.code.searchSymbols({ query: "AdminSite.index", maxResults: 1 });
        const s2 = await tools.code.searchSymbols({ query: "AdminSite.app_index", maxResults: 1 });
        const s3 = await tools.code.searchSymbols({ query: "AdminSite.get_app_list", maxResults: 1 });
        const s4 = await tools.code.searchSymbols({ query: "AdminSite.each_context", maxResults: 1 });
        function trim(s){ if(!s) return null; return { file: s.file, startLine: s.startLine, endLine: s.endLine, text: s.text.slice(0, 3500) }; }
        return { s1: trim(s1), s2: trim(s2), s3: trim(s3), s4: trim(s4) };
        """

    /// The snippet of django__django-13710 seq 1351, with the verb of today.
    private static let emptyGrepSnippet = """
        const grep = await tools.code.search({ pattern: "class ForeignObjectRel", filePattern: "django/db/models/fields/related.py", maxResults: 3 });
        const m = grep.matches[0];
        const file = await tools.files.read({ path: "django/db/models/fields/related.py", offset: m.startLine, limit: 40 });
        return file.lines.join("\\n");
        """

    private struct Trimmed: Decodable, Equatable {
        let file: String
        let startLine: Int
        let endLine: Int
        let text: String
    }

    private struct TrimAnswer: Decodable {
        let s1: Trimmed
        let s2: Trimmed
        let s3: Trimmed
        let s4: Trimmed
    }

    /// Runs `code` with the files group beside the stand-in `code` verbs.
    private static func run(_ code: String) async throws -> String {
        let root = TestRunFolder.temporary.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: root, folderWatch: .none)
            .addGroup(named: "code", [SymbolReadGetSymbolTool(), SymbolReadEmptyGrepTool()] as [any Tool])
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    @Test("the snippet of the run: a searchSymbols result read as one symbol answers from its first symbol")
    func aGetSymbolResultReadAsOneSymbolAnswersFromItsFirst() async throws {
        let output = try await Self.run(Self.trimSnippet)
        let answer = try RunOutput.decoded(TrimAnswer.self, from: output)

        let expected = Trimmed(
            file: "django/contrib/admin/sites.py", startLine: 10, endLine: 20,
            text: "def index(self, request):\n    pass")
        #expect(answer.s1 == expected, "output was: \(output)")
        #expect(answer.s4.text.hasPrefix("def each_context("), "output was: \(output)")
    }

    @Test("a symbol answers its source as text, source, code, body and snippet", arguments: ["text", "source", "code", "body", "snippet"])
    func aSymbolAnswersItsSourceUnderEachName(field: String) async throws {
        let output = try await Self.run(
            #"const r = await tools.code.searchSymbols({ query: "AdminSite.index" }); return [r.items[0].\#(field), r.\#(field)];"#)

        let source = "def index(self, request):\n    pass"
        #expect(try RunOutput.decoded([String].self, from: output) == [source, source], "output was: \(output)")
    }

    /// The snippet of the live django__django-14997, five times: `i.file.path.includes(...)` on an item whose `file`
    /// is the path itself.
    @Test("the file of an item answers path and filePath as the path itself, and stays a plain string")
    func theFileOfAnItemAnswersItsPath() async throws {
        let output = try await Self.run(
            #"""
            const r = await tools.code.searchSymbols({ query: "AdminSite.index" });
            const item = r.items.find(i => i.file && i.file.path.includes("admin"));
            return [item.file.path, item.file.filePath, item.filePath.path, item.file === "django/contrib/admin/sites.py",
              typeof item.file, item.file.includes("sites"), "django/other.py".path === undefined, JSON.stringify(item.file)];
            """#)

        let path = "django/contrib/admin/sites.py"
        let unescaped = output.replacingOccurrences(of: #"\/"#, with: "/")
        #expect(
            unescaped.contains(#"["\#(path)","\#(path)","\#(path)",true,"string",true,true,"\"\#(path)\""]"#),
            "output was: \(output)")
    }

    @Test("a searchSymbols result keeps its own fields and its list")
    func aGetSymbolResultKeepsItsOwnFields() async throws {
        let output = try await Self.run(
            #"const r = await tools.code.searchSymbols({ query: "AdminSite.index" }); return [r.query, r.length, r[0].name, r.items.length];"#)

        #expect(output.contains(#"["AdminSite.index",1,"index",1]"#), "output was: \(output)")
    }

    @Test("an empty searchSymbols result read as one symbol is still undefined, so `if (!s)` still sees no symbol")
    func anEmptyResultAnswersNoField() async throws {
        let output = try await Self.run(
            #"const r = await tools.code.searchSymbols({ query: "Nothing.there" }); return [r.text === undefined, r.startLine === undefined];"#)

        #expect(output.contains("[true,true]"), "output was: \(output)")
    }

    @Test("the snippet of the run: `[0]` of an empty list names the empty list in the error")
    func anItemOfAnEmptyListNamesTheEmptyList() async throws {
        let output = try await Self.run(Self.emptyGrepSnippet)

        #expect(output.contains("evaluating 'm.startLine'"), "output was: \(output)")
        #expect(output.contains("`m` is undefined"), "output was: \(output)")
        #expect(output.contains("`grep.matches[0]`"), "output was: \(output)")
        #expect(output.contains(EmptyListHint.emptyPhrase), "output was: \(output)")
    }
}

@Suite("EmptyListHint")
struct EmptyListHintTests {
    @Test("a field read on a name that holds `[0]` of a list names that list", arguments: [
        ("const m = grep.matches[0];\nreturn m.startLine;", "m", "grep.matches[0]"),
        ("let first = refs[0]\nfirst.file", "first", "refs[0]"),
        ("var hit = (await tools.files.grep({ pattern: \"x\" })).matches[0]; hit.line", "hit",
         "(await tools.files.grep({ pattern: \"x\" })).matches[0]"),
    ])
    func aFieldOnAFirstItemNamesItsList(snippet: String, name: String, source: String) throws {
        let hint = try #require(
            EmptyListHint.hint(
                message: "undefined is not an object (evaluating '\(name).startLine')", snippet: snippet))

        #expect(hint.contains("`\(name)` is undefined"))
        #expect(hint.contains("`\(source)`"))
        #expect(hint.contains(EmptyListHint.emptyPhrase))
    }

    @Test("a direct `[0].field` read names the list", arguments: ["grep.matches[0]", "refs[0]"])
    func aDirectFirstItemReadNamesItsList(expression: String) throws {
        let hint = try #require(
            EmptyListHint.hint(
                message: "undefined is not an object (evaluating '\(expression).startLine')",
                snippet: "return \(expression).startLine;"))

        #expect(hint.contains("`\(expression)`"))
        #expect(hint.contains(EmptyListHint.emptyPhrase))
    }

    @Test("an undefined value that came from no `[0]` gets no hint")
    func anUndefinedFromElsewhereGetsNoHint() {
        #expect(
            EmptyListHint.hint(
                message: "undefined is not an object (evaluating 's.text.slice')",
                snippet: "function trim(s){ return s.text.slice(0, 10); }") == nil)
        #expect(EmptyListHint.hint(message: "Can't find variable: Buffer", snippet: "const m = a[0];") == nil)
    }
}
