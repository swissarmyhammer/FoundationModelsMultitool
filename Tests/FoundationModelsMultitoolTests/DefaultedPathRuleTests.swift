// `DefaultedPathRuleTests` — a path that a document gives only through a
// default of a variable, and the sides of `git diff`, meet the rule of their
// folder (card ^6e81a86).
//
// The fixture is a git repository with the folder `secrets`, which a rule on
// each read names, the folder `public` with the same file, and the links
// `alias` to `secrets` and `window` to `public`. Each case runs through the
// two links: through `alias` the rule must refuse it, through `window` it must
// run.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for defaulted paths and the sides of `git diff`.
@Suite("DefaultedPathRuleTests", .ownsTemporaryDirectories)
struct DefaultedPathRuleTests {

    /// The place in a document where the absolute path of the link goes.
    static let linkMark = "<link>"

    /// The link that goes to the folder of the rule.
    static let deniedLink = "alias"

    /// The link that goes to a folder that no rule names.
    static let openLink = "window"

    /// The text of each file.
    static let mark = "hidden-value"

    /// A git work folder with the two folders and the two links.
    struct Fixture {
        /// The repository.
        let repository: TemporaryGitRepository

        /// The work folder, as a resolved path.
        let root: URL

        /// Makes the repository, its files and its links.
        ///
        /// - Throws: An error of the repository or of the file system.
        init() throws {
            repository = try TemporaryGitRepository()
            root = URL(
                fileURLWithPath: resolvedPath(repository.workDirectory.path(percentEncoded: false)),
                isDirectory: true)
            for folder in ["secrets", "public"] {
                try repository.write("\(DefaultedPathRuleTests.mark)\n", to: "\(folder)/key.txt")
            }
            for (link, destination) in [
                (DefaultedPathRuleTests.deniedLink, "secrets"), (DefaultedPathRuleTests.openLink, "public"),
            ] {
                try FileManager.default.createSymbolicLink(
                    atPath: root.appendingPathComponent(link, isDirectory: false).path(percentEncoded: false),
                    withDestinationPath: destination)
            }
            try repository.commit(message: "one")
            for folder in ["secrets", "public"] {
                try repository.write("\(DefaultedPathRuleTests.mark) changed\n", to: "\(folder)/key.txt")
            }
        }

        /// The rule on each read of the folder `secrets`.
        var rule: PersonRule {
            // With no slash at the end, so that the rule also names a call on the folder itself.
            let folder = root.appendingPathComponent("secrets", isDirectory: false).path(percentEncoded: false)
            return PersonRule(actions: [.read], folders: [folder])
        }

        /// A text with the absolute path of a link in place of ``DefaultedPathRuleTests/linkMark``.
        func placed(_ text: String, through link: String) -> String {
            let folder = root.appendingPathComponent(link, isDirectory: false).path(percentEncoded: false)
            return text.replacingOccurrences(of: DefaultedPathRuleTests.linkMark, with: folder)
        }

        /// Gates one call of an endpoint of the package as a host does that gates it itself, and runs nothing.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - endpoint: The endpoint.
        /// - Returns: The code of the denial, or `allowed`.
        func hostGate(_ document: String, of endpoint: any GraphQLEndpoint) async -> String {
            let schema = endpoint is GitGraph ? GitGraph.gateSchema : FilesGraph.gateSchema
            let denial = await GraphQLGate.check(
                query: document, variables: [:], operationName: nil, endpoint: endpoint, schema: schema, viewer: nil,
                checks: endpoint.declaringTouchedPaths([rule.fieldCheck]), isChildRun: false,
                refusesUnknownCaller: false, nameHints: endpoint.nameHints)
            return denial?.code ?? "allowed"
        }

        /// Gates one call of an endpoint as ``hostGate(_:of:)`` does, and runs it when the gate allows it.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - endpoint: The endpoint.
        /// - Returns: The code of the denial, or the response.
        /// - Throws: A fault of the run.
        func hostCall(_ document: String, of endpoint: any GraphQLEndpoint) async throws -> String {
            let code = await hostGate(document, of: endpoint)
            guard code == "allowed" else {
                return code
            }
            return try await asRootModel {
                try await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: nil)
            }
        }

        /// The builder with the files and the git capability.
        var builder: MultiTool.Builder {
            get throws {
                try MultiTool.Builder(mode: .open)
                    .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
                    .withGit(root: root, deniedPaths: .none)
            }
        }
    }

    /// One query of an endpoint whose path comes only from a default.
    struct HostQuery: Sendable, CustomTestStringConvertible {
        /// `true` for the git endpoint, `false` for the files endpoint.
        let isGit: Bool

        /// The document, with ``linkMark``.
        let document: String

        /// The name of the case.
        var testDescription: String { document }
    }

    /// Queries whose paths come only from a default of a variable.
    static let hostQueries = [
        HostQuery(isGit: false, document: "query($p: ID! = \"<link>/key.txt\") { file(id: $p) { text } }"),
        HostQuery(
            isGit: false,
            document: "query($p: String = \"<link>\") { grep(pattern: \".\", path: $p) { files } }"),
        HostQuery(isGit: true, document: "query($p: String! = \"<link>/key.txt\") { blame(path: $p) { lines { line text } } }"),
        HostQuery(
            isGit: true,
            document: "query($l: String = \"<link>/key.txt\", $r: String = \"<link>/key.txt\") "
                + "{ diff(left: $l, right: $r) { changes { items { beforeContent } } } }"),
        HostQuery(isGit: true, document: "{ diff(left: \"<link>/key.txt\", right: \"<link>/key.txt\") { changes { items { beforeContent } } } }"),
    ]

    @Test("a query that a host gates itself meets the rule on a path that a default gives", arguments: hostQueries)
    func theHostGateSeesADefaultedPath(_ query: HostQuery) async throws {
        let fixture = try Fixture()
        let endpoint: any GraphQLEndpoint =
            query.isGit
            ? GitGraph(root: fixture.root, deniedPaths: .none)
            : try FilesCapability(root: fixture.root, deniedPaths: .none, folderWatch: .testProcessWatcher).graph

        let denied = await fixture.hostGate(fixture.placed(query.document, through: Self.deniedLink), of: endpoint)
        let open = await fixture.hostGate(fixture.placed(query.document, through: Self.openLink), of: endpoint)

        #expect(denied == PersonRule.deniedCode, "denied: \(denied)")
        #expect(open == "allowed", "open: \(open)")
    }

    @Test("a diff that a host gates itself meets the rule on a side that a link names")
    func theHostGateSeesTheSidesOfADiff() async throws {
        let fixture = try Fixture()
        let endpoint = GitGraph(root: fixture.root, deniedPaths: .none)
        let query =
            "{ diff(left: \"<link>/key.txt@HEAD\", right: \"<link>/key.txt\") "
            + "{ changes { items { beforeContent afterContent } } } }"

        let denied = try await fixture.hostCall(fixture.placed(query, through: Self.deniedLink), of: endpoint)
        let open = try await fixture.hostCall(fixture.placed(query, through: Self.openLink), of: endpoint)

        #expect(denied == PersonRule.deniedCode, "answer: \(denied)")
        #expect(open.contains(Self.mark), "answer: \(open)")
    }

    /// Documents whose default path stands beside a raw line break in a string.
    static let rawBreakDocuments = [
        "mutation($p: ID! = \"<link>/key.txt\") { files { a: add(input: { id: \"docs-note.txt\", "
            + "content: \"one\ntwo\" }) { id } trash(input: { id: $p }) { id } } }",
        "query($p: String = \"<link>\") { files { grep(pattern: \".\", path: $p) { files } "
            + "search(query: \"one\ntwo\") { total } } }",
    ]

    @Test(
        "a raw line break in a string does not hide the path of a default", arguments: rawBreakDocuments,
        [false, true])
    func aRawBreakDoesNotHideADefault(_ document: String, _ usesFieldChecks: Bool) async throws {
        for link in [Self.deniedLink, Self.openLink] {
            let fixture = try Fixture()
            let seen = Mutex<[String]>([])
            let rule = fixture.rule
            let builder =
                usesFieldChecks
                ? try fixture.builder.withGraphQLFieldChecks([rule.fieldCheck])
                : try fixture.builder.withInnerCallCheck { call in
                    seen.withLock { $0.append(call.argumentsJSON) }
                    return await rule.check(call)
                }
            let tool = try #require(
                try builder.buildRegistry().makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }
                    .first)

            let answer = try await asRootModel {
                try await tool.call(arguments: GraphQLArguments(query: fixture.placed(document, through: link)))
            }

            // This line's engine does not repair a raw line break: the document does not parse, and nothing runs.
            #expect(answer.contains("\"errors\""), "answer: \(answer)")
            #expect(!answer.contains(Self.mark), "answer: \(answer)")
        }
    }
}
