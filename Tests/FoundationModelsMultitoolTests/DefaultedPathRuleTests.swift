// `DefaultedPathRuleTests` — the paths of `git diff` and of the git verbs, and
// a path that a document gives only through a default of a variable, meet the
// rule of their folder, or nothing is read (card ^6e81a86).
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

/// Behavioral tests for the paths of git and for defaulted paths.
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

        /// Gates one call of an endpoint as a host does that gates it itself, and runs it when the gate allows
        /// it, with the same variables.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - endpoint: The endpoint.
        /// - Returns: The code and the message of the denial, or the response.
        /// - Throws: A fault of the run.
        func hostCall(_ document: String, of endpoint: any GraphQLEndpoint) async throws -> String {
            if let denial = await GraphQLGate.check(
                query: document, variables: [:], operationName: nil, endpoint: endpoint, viewer: nil,
                checks: endpoint.declaringTouchedPaths([rule.fieldCheck]))
            {
                return "\(denial.code): \(denial.message)"
            }
            return try await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: nil)
        }

        /// The endpoint `git` or `files` of the work folder.
        func endpoint(isGit: Bool) -> any GraphQLEndpoint {
            isGit ? GitGraph(root: root) : FilesCapability(root: root, folderWatcher: nil).graph
        }

        /// The builder with the files and the git capability.
        var builder: MultiTool.Builder {
            MultiTool.Builder(mode: .open).withFiles(root: root).withGit(root: root)
        }
    }

    /// One query of an endpoint.
    struct HostQuery: Sendable, CustomTestStringConvertible {
        /// `true` for the git endpoint, `false` for the files endpoint.
        let isGit: Bool

        /// The document, with ``linkMark``.
        let document: String

        /// The name of the case.
        var testDescription: String { document }
    }

    /// The selection of the content of the changes of a diff.
    static let diffContent = "{ changes { items { beforeContent afterContent } } }"

    /// Diffs whose sides name a file.
    static let hostDiffs = [
        HostQuery(
            isGit: true,
            document: "{ diff(left: \"<link>/key.txt@HEAD\", right: \"<link>/key.txt\") \(diffContent) }")
    ]

    @Test("a diff that a host gates itself meets the rule on a side that a link names", arguments: hostDiffs)
    func theHostGateSeesTheSidesOfADiff(_ query: HostQuery) async throws {
        let fixture = try Fixture()
        let endpoint = fixture.endpoint(isGit: query.isGit)

        let denied = try await fixture.hostCall(fixture.placed(query.document, through: Self.deniedLink), of: endpoint)
        let open = try await fixture.hostCall(fixture.placed(query.document, through: Self.openLink), of: endpoint)

        #expect(denied.hasPrefix(PersonRule.deniedCode), "answer: \(denied)")
        #expect(open.contains(Self.mark), "answer: \(open)")
    }

    /// Queries whose paths come only from a default of a variable. The gate gives a check the arguments that the
    /// resolver gets, with each default, so the rule sees the path.
    static let defaultedQueries = [
        HostQuery(isGit: false, document: "query($p: ID! = \"<link>/key.txt\") { file(id: $p) { text } }"),
        HostQuery(
            isGit: false,
            document: "query($p: String = \"<link>\") { grep(pattern: \".\", path: $p) { matches { text } } }"),
        HostQuery(
            isGit: false,
            document: "query($p: ID! = \"<link>/key.txt\") { file(id: $p) { text } search(query: \"a\nb\") { total } }"),
        HostQuery(
            isGit: true,
            document: "query($p: String! = \"<link>/key.txt\") { blame(path: $p) { lines { line text } } }"),
        HostQuery(
            isGit: true,
            document: "query($l: String = \"<link>/key.txt@HEAD\", $r: String = \"<link>/key.txt\") "
                + "{ diff(left: $l, right: $r) \(diffContent) }"),
    ]

    @Test("a query that a host gates itself with a path from a default meets the rule", arguments: defaultedQueries)
    func aDefaultedHostQueryMeetsTheRule(_ query: HostQuery) async throws {
        let fixture = try Fixture()

        let answer = try await fixture.hostCall(
            fixture.placed(query.document, through: Self.deniedLink), of: fixture.endpoint(isGit: query.isGit))

        #expect(!answer.contains(Self.mark), "answer: \(answer)")
        #expect(answer.hasPrefix(PersonRule.deniedCode), "answer: \(answer)")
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
                ? fixture.builder.withGraphQLFieldChecks([rule.fieldCheck])
                : fixture.builder.withInnerCallCheck { call in
                    seen.withLock { $0.append(call.argumentsJSON) }
                    return await rule.check(call)
                }
            let tool = try #require(
                try builder.buildRegistry().makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }
                    .first)

            let answer = try await ToolContext.$current.withValue(LeasedSession().context) {
                try await tool.call(arguments: GraphQLArguments(query: fixture.placed(document, through: link)))
            }

            #expect(answer.contains(PersonRule.deniedCode) == (link == Self.deniedLink), "answer: \(answer)")
            #expect(!answer.contains(UnreadablePaths.code), "answer: \(answer)")
        }
    }

    /// The git verbs that name a file.
    static let gitCalls = [
        "tools.git.blame({ path: \"<link>/key.txt\" })",
        "tools.git.log({ path: \"<link>/key.txt\" })",
        "tools.git.show({ path: \"<link>/key.txt\" })",
        "tools.git.diff({ left: \"<link>/key.txt\", right: \"<link>/key.txt\" })",
    ]

    @Test("the first question about a git verb has the real place of its file", arguments: gitCalls)
    func theFirstQuestionOfAGitVerbHasItsPath(_ call: String) async throws {
        let fixture = try Fixture()
        let seen = Mutex<[String]>([])
        let registry = try fixture.builder
            .withInnerCallCheck { inner in
                seen.withLock { $0.append(inner.argumentsJSON) }
                return .deny(code: PersonRule.deniedCode, message: "no")
            }
            .buildRegistry()

        _ = try await ToolContext.$current.withValue(LeasedSession().context) {
            try await MultiTool(registry: registry).call(
                arguments: RunCodeArguments(
                    code: "try { await \(fixture.placed(call, through: Self.deniedLink)); } catch (error) {} "
                        + "return 1;"))
        }

        let real = fixture.root.appendingPathComponent("secrets/key.txt").path(percentEncoded: false)
        #expect(seen.withLock { $0.first }?.contains("\"\(real)\"") == true, "seen: \(seen.withLock { $0 })")
    }
}
