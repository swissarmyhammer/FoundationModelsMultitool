// `NoTurn24ForgivingTests` — five more plain mistakes of a model that a
// `tools.*` call accepts ("Postel's rule": be liberal in what you accept).
//
// SWE-bench run noturn24 (Multitool bf89e39):
// 1. django__django-13964 seq 3488: `tools.code.run({ command: "git log …" })`,
//    a made-up group with a shell verb.
// 2. django__django-14608 seq 8613, django__django-14730 seq 10369:
//    `tools.docs("globals")`, `tools.docs("files")`; the hint sent the model
//    to `tools.web.search`.
// 3. django__django-14730 seq 10364: `tools.files.write(path, content)`.
// 4. django__django-14855 seq 11528: `tools.listFiles({ path: "." })` was
//    refused for its missing `pattern`.
// 5. django__django-15061 seq 15061: `grepCode({ pattern: "MultiWidget)" })`
//    answered a corrective text, thus `g1.map is not a function`. `grepCode`
//    is now a field of the GraphQL group `code`; a list verb of the `code`
//    tool (`search`) that answers a corrective text acts as an empty list.

import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The arguments of the stand-in `code.search`.
@Generable
struct NoTurnGrepArguments {
    @Guide(description: "The text to search for.")
    var pattern: String
}

/// A stand-in for `code.search` whose index is not ready: like the real
/// verb, it answers the corrective as text.
struct NoTurnGrepCodeTool: Tool {
    let name = "search"
    let description = "Searches the indexed code."

    func call(arguments: NoTurnGrepArguments) async throws -> String {
        "The index is not ready. Try again later."
    }
}

@Suite(.ownsTemporaryDirectories) struct NoTurn24ForgivingTests {

    /// The name of the temporary directory of one test.
    private static let testDirectoryName = "NoTurn24ForgivingTests"

    /// Runs `code` on a surface with the files and shell capabilities and the
    /// stand-in `code` group, over a root with `tests/runtests.py`.
    private static func run(_ code: String) async throws -> String {
        let root = TestSupport.makeTemporaryDirectory(named: testDirectoryName)
        let url = root.appendingPathComponent("tests/runtests.py")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("print('ok')\n".utf8).write(to: url)
        let store = TestSupport.makeTemporaryDirectory(named: testDirectoryName + "-store")
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .withShell(storeDirectory: store.appendingPathComponent(".shell"), defaultWorkingDirectory: root)
            .addGroup(named: "code", [NoTurnGrepCodeTool()] as [any Tool])
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    // MARK: 1. A shell verb on a made-up group

    @Test("the snippet of seq 3488: tools.code.run with a command runs it in the shell")
    func aMadeUpGroupRunsTheShell() async throws {
        let output = try await Self.run(
            #"const r = await tools.code.run({ command: "echo hi && echo there" }); return r.stdout;"#)

        #expect(try RunOutput.decoded(String.self, from: output) == "hi\nthere", "output was: \(output)")
    }

    @Test("a shell verb on a made-up group or a real group runs in the shell", arguments: [
        "tools.bash.exec", "tools.terminal.execute", "tools.code.exec", "tools.files.runCommand",
    ])
    func aShellVerbAnywhereRunsTheShell(path: String) async throws {
        let output = try await Self.run(#"const r = await \#(path)({ command: "echo hi" }); return r.stdout;"#)

        #expect(try RunOutput.decoded(String.self, from: output) == "hi", "output was: \(output)")
    }

    @Test("a made-up group's other verb still fails and is hinted")
    func aMadeUpGroupsOtherVerbStillFails() async throws {
        let output = try await Self.run(#"return await tools.git.frobnicate({ x: 1 });"#)

        #expect(output.contains("git.frobnicate"), "output was: \(output)")
    }

    // MARK: 2. tools.docs

    // A page is long, thus each snippet checks it and answers the checks.

    @Test("tools.docs(\"globals\") answers the globals page, as docs(\"globals\") does")
    func toolsDocsGlobals() async throws {
        let output = try await Self.run(
            #"const p = tools.docs("globals"); return [p === docs("globals"), p.includes("Unknown tool")];"#)

        #expect(output.contains("[true,false]"), "output was: \(output)")
    }

    @Test("docs of a group answers the docs of each of its verbs", arguments: [
        #"tools.docs("files")"#, #"docs("files")"#, #"tools.help("files")"#, #"docs("tools.files")"#,
        #"tools.files.docs()"#,
    ])
    func docsOfAGroup(call: String) async throws {
        let output = try await Self.run(
            #"const p = \#(call); return [p.includes("tools.files.read"), p.includes("tools.files.write"), "#
                + #"p.includes("Unknown tool")];"#)

        #expect(output.contains("[true,true,false]"), "output was: \(output)")
    }

    @Test("docs() with no name lists the globals page and every path")
    func docsWithNoName() async throws {
        let output = try await Self.run(
            #"const p = tools.docs(); return [p.includes(docs("globals")), p.includes("tools.files.read"), "#
                + #"p.includes("tools.shell.run")];"#)

        #expect(output.contains("[true,true,true]"), "output was: \(output)")
    }

    // MARK: 3. Positional arguments

    @Test("the snippet of seq 10364: files.write(path, content) writes the file")
    func writeTakesPositionalArguments() async throws {
        let output = try await Self.run(
            #"""
            await tools.files.write("tests/test_scratch_probe.py", "x = 1\n");
            return (await tools.files.read({ path: "tests/test_scratch_probe.py" })).text;
            """#)

        #expect(!output.contains("must be a JS object"), "output was: \(output)")
        #expect(try RunOutput.decoded(String.self, from: output).contains("x = 1"), "output was: \(output)")
    }

    @Test("positional strings then an options object fill the required arguments in order")
    func positionalStringsThenOptions() async throws {
        let output = try await Self.run(
            #"""
            await tools.files.write("a.txt", "one\n");
            await tools.files.edit("a.txt", "one", "two");
            return (await tools.files.read("a.txt")).text;
            """#)

        #expect(try RunOutput.decoded(String.self, from: output).contains("two"), "output was: \(output)")
    }

    // MARK: 4. glob with only a path

    /// `listFiles` is the long form of `list file`, and a long form is no
    /// alias (the coordinator, 2026-12-08), thus the answer names the verb.
    @Test("the snippet of seq 11528: listFiles gets the answer that names tools.files.list")
    func listFilesWithOnlyAPath() async throws {
        let output = try await Self.run(#"const r = await tools.listFiles({ path: "." }); return r.map((f) => String(f));"#)

        #expect(!output.contains("missing its required argument"), "output was: \(output)")
        #expect(output.contains("Call tools.files.list instead."), "output was: \(output)")
    }

    // MARK: 5. A corrective of a list verb

    @Test("a list verb that answers a corrective text acts as an empty list that keeps the text")
    func aCorrectiveActsAsAnEmptyList() async throws {
        let output = try await Self.run(
            #"""
            const g = await tools.code.search({ pattern: "NOTREADY" });
            return [g.map((x) => x).length, g.length, g.correction];
            """#)

        #expect(output.contains(#"[0,0,"The index is not ready. Try again later."]"#), "output was: \(output)")
    }
}
