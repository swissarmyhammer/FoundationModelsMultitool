// `CodeContextSynonymTests` — the other names a model uses for a snippet verb
// of the `code` tool of FoundationModelsCodeContext call that verb ("Postel's
// rule": be liberal in what you accept).
//
// SWE-bench run bench24-1023b, django__django-14411 (root transcript, seq
// 12018): `tools.code_context.search({query: "ReadOnlyPasswordHashWidget"})`
// failed with "tools.code_context.search is not a function". The group is
// now `code`, whose snippet verbs are `search`, `searchSymbols` and
// `detectProjects`; each other verb of the old group is a field of the
// GraphQL group `code`.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The arguments of each stand-in `code` verb.
@Generable
struct StandInCodeContextArguments {
    @Guide(description: "The query.")
    var query: String?
    @Guide(description: "The pattern.")
    var pattern: String?
}

/// A stand-in `code` verb that answers its own name and argument. It reads,
/// as each snippet verb of the real `code` tool does, so a made-up name can
/// call it.
struct StandInCodeContextTool: SingleOperationTool {
    let name: String
    let description = "A code verb."

    /// The one operation of the verb, which is read-only.
    var operation: OperationDescriptor {
        OperationDescriptor(
            verb: name, noun: "code", opString: "\(name) code", description: description, parameters: [],
            isReadOnly: true)
    }

    func call(arguments: StandInCodeContextArguments) async throws -> String {
        "\(name) \(arguments.query ?? arguments.pattern ?? "")"
    }
}

@Suite(.ownsTemporaryDirectories) struct CodeContextSynonymTests {

    /// The snippet verbs of the `code` tool of FoundationModelsCodeContext.
    private static let verbs = ["search", "searchSymbols", "detectProjects"]

    /// Runs `code` on a surface with the stand-in `code` group and, when
    /// `files` is set, the files capability.
    private static func run(_ code: String, files: Bool = false) async throws -> String {
        var builder = MultiTool.Builder(mode: .open).addGroup(named: "code", verbs.map { StandInCodeContextTool(name: $0) })
        if files {
            builder = try builder.withFiles(
                root: TestSupport.makeTemporaryDirectory(named: "CodeContextSynonymTests"),
                deniedPaths: .none, folderWatch: .testProcessWatcher)
        }
        return try await MultiTool(registry: try builder.buildRegistry()).call(arguments: RunCodeArguments(code: code))
    }

    @Test(
        "each other name of searchSymbols runs it",
        arguments: [
            "find", "lookup", "symbol", "findSymbol", "searchSymbol", "searchSymbolByName",
            // django__django-15061, clone seq 24202.
            "lookupSymbol",
        ])
    func eachOtherNameRuns(name: String) async throws {
        let output = try await Self.run(#"return await tools.code.\#(name)({ query: "x" });"#)

        #expect(try RunOutput.decoded(String.self, from: output) == "searchSymbols x", "output was: \(output)")
    }

    @Test("the snippet of django__django-15061: code.findSymbol runs searchSymbols")
    func findSymbolRunsSearchSymbol() async throws {
        let output = try await Self.run(#"return await tools.code.findSymbol({query: "MultiWidget"});"#)

        #expect(try RunOutput.decoded(String.self, from: output) == "searchSymbols MultiWidget", "output was: \(output)")
    }

    @Test("files.search stays the files verb beside the code group")
    func filesSearchStaysTheFilesVerb() async throws {
        let output = try await Self.run(
            #"const r = await tools.files.search({ pattern: "x" }); return r.matchCount;"#, files: true)

        #expect(try RunOutput.decoded(Int.self, from: output) == 0, "output was: \(output)")
    }

    @Test("a made-up name that holds no snippet verb of the code tool is not called")
    func aGraphQLFieldIsNotContained() async throws {
        let output = try await Self.run(#"return await tools.code.rebuildIndexNow({});"#)

        #expect(output.contains("is not a function"), "output was: \(output)")
    }
}
