// `EditContentReadRuleTests` — an edit gives the content of a file only when
// the caller may read that file (card ^fhcd3k2).
//
// An edit that did not apply answers with the lines of the file near its find
// text, and an edit that applied answers with the whole file. A rule on
// `read file` must stop that content at each door: the verbs in a snippet, the
// mutations of the `graphql` tool and the direct call of the `files` tool. The
// answer keeps the reason and the line numbers, and an edit that applies still
// applies.
//
// The model reads the content of a change also in the progress event of a
// session that records changes, so that event meets the same question. The
// display diff and the attached record go only to the host, and keep the
// content.
//
// Each case has a real folder with a file in a denied folder and an open file.
// Each of the two holds a mark that no find text and no path holds.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the content in the answer of an edit under a rule on
/// the read of a file.
@Suite("EditContentReadRuleTests", .ownsTemporaryDirectories)
struct EditContentReadRuleTests {

    /// The denied folder, relative to the work folder.
    static let secretsFolder = "secrets"

    /// The file in the denied folder.
    static let secretFile = "\(secretsFolder)/key.txt"

    /// The file that no folder rule denies.
    static let openFile = "docs/plain.txt"

    /// The text that no answer of a denied read holds.
    static let mark = "hidden-value"

    /// The content of each file: two lines that start with the same word.
    static let content = "alpha \(mark) one\nbeta\nalpha \(mark) two\n"

    /// A find text with two matches, so the edit is ambiguous.
    static let ambiguousFind = "alpha"

    /// A find text that is only similar to a line, so the edit is a near miss.
    static let similarFind = "alpha hidden-valve one"

    /// A find text with one match, so the edit applies.
    static let uniqueFind = "beta"

    /// The text that replaces a find text.
    static let replacement = "gamma"

    /// The operation that reads a file.
    static let readFile = "read file"

    /// The rules that deny the read of the file in the denied folder.
    enum Denial: String, CaseIterable {
        /// A rule on `read file`, of each file.
        case readFile
        /// A rule on `read file`, limited to the denied folder.
        case readFileInFolder
        /// A rule on each read in the denied folder.
        case readsInFolder
    }

    /// A work folder with the two files.
    struct Fixture {
        /// The work folder.
        let root = TestSupport.makeTemporaryDirectory(named: "EditContentReadRuleTests")

        /// Makes the folder and its files.
        ///
        /// - Throws: An error of a write.
        init() throws {
            for file in [EditContentReadRuleTests.secretFile, EditContentReadRuleTests.openFile] {
                let url = root.appendingPathComponent(file)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try EditContentReadRuleTests.content.write(to: url, atomically: true, encoding: .utf8)
            }
        }

        /// Reads a file of the work folder.
        ///
        /// - Parameter file: The file, relative to the work folder.
        /// - Returns: Its text.
        /// - Throws: An error of the read.
        func text(of file: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
        }

        /// Each spelling of a folder of the work folder.
        ///
        /// - Parameter folder: The folder, relative to the work folder.
        /// - Returns: The spellings.
        private func spellings(of folder: String) -> [String] {
            let url = root.appendingPathComponent(folder, isDirectory: true)
            let resolved = url.resolvingSymlinksInPath().path(percentEncoded: false)
            return [url.path(percentEncoded: false), resolved, "/private" + resolved]
        }

        /// Moves the denied folder to another name, and puts a symbolic link
        /// with its old name in its place.
        ///
        /// - Returns: The rule on `read file` in the folder under the name of
        ///   the link, which no spelling of the target matches.
        /// - Throws: An error of the file system.
        func linkingTheDeniedFolder() throws -> PersonRule {
            // Not a directory URL: its path has no slash at the end, also while a folder is there.
            let link = root.appendingPathComponent(EditContentReadRuleTests.secretsFolder, isDirectory: false)
            try FileManager.default.moveItem(at: link, to: root.appendingPathComponent("vault"))
            try FileManager.default.createSymbolicLink(
                atPath: link.path(percentEncoded: false), withDestinationPath: "vault")
            return PersonRule(
                commands: [EditContentReadRuleTests.readFile],
                folders: [link.path(percentEncoded: false) + "/"])
        }

        /// Runs one call in a snippet of a session that records the changes
        /// of the files, under a rule.
        ///
        /// - Parameters:
        ///   - call: The call.
        ///   - rule: The rule.
        ///   - allowSymlinks: Whether the verbs follow a symbolic link. The
        ///     default is `false`.
        /// - Returns: The detail of each progress event of the session, which
        ///   the model reads.
        /// - Throws: An error of the build or of the snippet.
        func progressDetails(of call: String, under rule: PersonRule, allowSymlinks: Bool = false) async throws
            -> [String]
        {
            let registry = try MultiTool.Builder(mode: .open)
                .withFiles(
                    root: root, allowSymlinks: allowSymlinks, recordsChanges: true, deniedPaths: .none,
                    folderWatch: .testProcessWatcher)
                .withInnerCallCheck(rule.check)
                .buildRegistry()
            let sink = RecordingEventSink()
            let context = ToolContext(
                sessionID: ULID(), runPlane: RunPlane(userPresence: .interactive), sink: sink, tool: "test",
                op: "test", completionToken: ToolContext.makeCompletionToken(), isCancelled: { false },
                inlineSettleGrace: FormerDefaults.inlineSettleGrace, correctiveRetryCap: nil,
                personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: root)
            _ = try await runSnippet("return await \(call);", over: registry, under: context)
            return await sink.events.filter { $0.kind == .progress }.map(\.detail)
        }

        /// The rule of a denial.
        ///
        /// - Parameter denial: The denial.
        /// - Returns: The rule.
        func rule(_ denial: Denial) -> PersonRule {
            let folders = spellings(of: EditContentReadRuleTests.secretsFolder)
            return switch denial {
            case .readFile: PersonRule(commands: [EditContentReadRuleTests.readFile])
            case .readFileInFolder: PersonRule(commands: [EditContentReadRuleTests.readFile], folders: folders)
            case .readsInFolder: PersonRule(actions: [.read], folders: folders)
            }
        }

        /// The builder of a registry with the files capability of the folder.
        var builder: MultiTool.Builder {
            get throws {
                try MultiTool.Builder(mode: .open)
                    .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            }
        }

        /// Runs one call in a snippet under a rule that is the inner-call
        /// check of the host.
        ///
        /// - Parameters:
        ///   - call: The call.
        ///   - rule: The rule.
        /// - Returns: The result as JSON, or the text of the error.
        /// - Throws: An error of the build or of the snippet.
        func snippet(_ call: String, under rule: PersonRule) async throws -> String {
            let tool = MultiTool(registry: try builder.withInnerCallCheck(rule.check).buildRegistry())
            return try await asRootModel {
                try await tool.call(
                    arguments: RunCodeArguments(
                        code: "try { return JSON.stringify(await \(call)); } catch (error) { return String(error); }"))
            }
        }

        /// Runs one document with the model tool `graphql` under a rule.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - registry: The registry, with the check of the rule.
        /// - Returns: The response as JSON text.
        /// - Throws: An error of the mount or of the call.
        func graphQL(_ document: String, of registry: MultiTool.Registry) async throws -> String {
            let tool = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            return try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: document)) }
        }

        /// Runs one `edit file` of the `files` tool with the check of a rule.
        ///
        /// - Parameters:
        ///   - fields: The fields of the operation.
        ///   - rule: The rule.
        /// - Returns: The answer.
        /// - Throws: An error of the tool.
        func direct(_ fields: [String: any ConvertibleToGeneratedContent], under rule: PersonRule) async throws
            -> String
        {
            let tool = try FilesTool(root: root, deniedPaths: .none).checkingContentReads(with: rule.check)
            var properties = fields
            properties["op"] = "edit file"
            let payload = GeneratedContent(
                properties: properties.keys.sorted().map { ($0, properties[$0]!) },
                uniquingKeysWith: { first, _ in first })
            return try await tool.call(arguments: payload)
        }
    }

    /// The patch of one update of a file.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - find: The find text.
    /// - Returns: The envelope.
    static func patch(of file: String, find: String) -> String {
        "*** Begin Patch\n*** Update File: \(file)\n*** Find:\n\(find)\n*** Replace:\n\(replacement)\n*** End Patch\n"
    }

    /// A text as a literal of JavaScript and of GraphQL.
    ///
    /// - Parameter text: The text.
    /// - Returns: The literal.
    static func literal(_ text: String) -> String {
        let data = try? JSONSerialization.data(
            withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    /// The edits of a snippet that do not apply to the file in the denied
    /// folder, and the status of each.
    static let failedSnippetCalls = [
        FailedCall(code: edit(secretFile, find: ambiguousFind), status: "ambiguous"),
        FailedCall(code: edit(secretFile, find: similarFind), status: "nearMiss"),
    ]

    /// A call of a snippet that does not apply.
    struct FailedCall: Sendable {
        /// The call.
        let code: String

        /// The status of its answer.
        let status: String
    }

    /// The call of an edit in a snippet.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - find: The find text.
    /// - Returns: The call.
    static func edit(_ file: String, find: String) -> String {
        "tools.files.edit({ path: \(literal(file)), find: [\(literal(find))], replace: [\(literal(replacement))] })"
    }

    /// The calls that change the file in the denied folder, each of which
    /// records its old text.
    static let recordedCalls = [
        edit(secretFile, find: uniqueFind),
        "tools.files.write({ path: \(literal(secretFile)), content: \(literal(replacement)) })",
        "tools.files.patch({ patch: \(literal(patch(of: secretFile, find: uniqueFind))) })",
        "tools.files.delete({ path: \(literal(secretFile)) })",
        "tools.files.removeDirectory({ path: \(literal(secretsFolder)), recursive: true })",
    ]

    /// The mutations that do not apply to the file in the denied folder.
    static let failedDocuments = [
        "mutation { files { update(input: { id: \(literal(secretFile)), find: [\(literal(ambiguousFind))], "
            + "replace: [\(literal(replacement))] }) { id } } }",
        "mutation { files { update(input: { id: \(literal(secretFile)), find: [\(literal(similarFind))], "
            + "replace: [\(literal(replacement))] }) { id } } }",
        "mutation { files { patchFiles(input: { patch: \(literal(patch(of: secretFile, find: similarFind))) }) "
            + "{ status } } }",
        "mutation { files { patchFiles(input: { patch: \(literal(patch(of: secretFile, find: ambiguousFind))) }) "
            + "{ status } } }",
    ]

    /// The rules that deny `read file` and let each change run.
    static let commandDenials: [Denial] = [.readFile, .readFileInFolder]

    @Test(
        "a failed edit in a snippet gives the reason and the lines, and no content",
        arguments: failedSnippetCalls, Denial.allCases)
    func aFailedSnippetEditHidesTheContent(_ call: FailedCall, _ denial: Denial) async throws {
        let fixture = try Fixture()

        let output = try await fixture.snippet(call.code, under: fixture.rule(denial))

        #expect(output.contains(call.status), "output: \(output)")
        #expect(output.contains(#"\"line"#) || output.contains(#"\"startLine"#), "output: \(output)")
        #expect(!output.contains(Self.mark), "output: \(output)")
        #expect(try fixture.text(of: Self.secretFile) == Self.content)
    }

    @Test(
        "a failed patch in a snippet gives the reason and the lines, and no content",
        arguments: commandDenials)
    func aFailedSnippetPatchHidesTheContent(_ denial: Denial) async throws {
        let fixture = try Fixture()
        let patch = Self.patch(of: Self.secretFile, find: Self.similarFind)

        let output = try await fixture.snippet(
            "tools.files.patch({ patch: \(Self.literal(patch)) })", under: fixture.rule(denial))

        #expect(output.contains("nearMiss"), "output: \(output)")
        #expect(output.contains("startLine"), "output: \(output)")
        #expect(!output.contains(Self.mark), "output: \(output)")
    }

    @Test(
        "the error of a mutation that did not apply has no content, with a field check",
        arguments: failedDocuments, Denial.allCases)
    func aFailedMutationHidesTheContent(_ document: String, _ denial: Denial) async throws {
        let fixture = try Fixture()
        let registry = try fixture.builder.withGraphQLFieldChecks([fixture.rule(denial).fieldCheck]).buildRegistry()

        let response = try await fixture.graphQL(document, of: registry)

        // A rule on each read refuses a patch before it reads the file.
        let refused = denial == .readsInFolder && document.contains("patchFiles")
        let code = refused ? PersonRule.deniedCode : "INVALID_FILE"
        #expect(response.contains(code), "response: \(response)")
        #expect(!response.contains(Self.mark), "response: \(response)")
        #expect(try fixture.text(of: Self.secretFile) == Self.content)
    }

    @Test(
        "the error of a mutation that did not apply has no content, with only the inner-call check",
        arguments: failedDocuments)
    func aFailedMutationHidesTheContentFromTheInnerCallCheck(_ document: String) async throws {
        let fixture = try Fixture()
        let registry = try fixture.builder.withInnerCallCheck(fixture.rule(.readFile).check).buildRegistry()

        let response = try await fixture.graphQL(document, of: registry)

        #expect(response.contains("INVALID_FILE"), "response: \(response)")
        #expect(!response.contains(Self.mark), "response: \(response)")
    }

    @Test("a failed edit of the files tool gives no content", arguments: commandDenials)
    func aFailedDirectEditHidesTheContent(_ denial: Denial) async throws {
        let fixture = try Fixture()
        let rule = fixture.rule(denial)

        let edit = try await fixture.direct(
            ["path": Self.secretFile, "find": [Self.similarFind], "replace": [Self.replacement]], under: rule)
        let patch = try await fixture.direct(
            ["patch": Self.patch(of: Self.secretFile, find: Self.ambiguousFind)], under: rule)

        #expect(edit.contains("nearMiss"), "answer: \(edit)")
        #expect(!edit.contains(Self.mark), "answer: \(edit)")
        #expect(patch.contains("ambiguous"), "answer: \(patch)")
        #expect(!patch.contains(Self.mark), "answer: \(patch)")
    }

    @Test("an edit that applies changes the file and gives no content", arguments: commandDenials)
    func anAppliedSnippetEditHidesTheContent(_ denial: Denial) async throws {
        let fixture = try Fixture()

        let output = try await fixture.snippet(
            "tools.files.edit({ path: \(Self.literal(Self.secretFile)), find: [\(Self.literal(Self.uniqueFind))], "
                + "replace: [\(Self.literal(Self.replacement))] })", under: fixture.rule(denial))

        #expect(output.contains("applied"), "output: \(output)")
        #expect(!output.contains(Self.mark), "output: \(output)")
        for field in ["hash", "taggedContent", "bytesWritten", "encoding", "lineEndings"] {
            #expect(!output.contains("\"\(field)\":"), "output: \(output)")
        }
        #expect(try fixture.text(of: Self.secretFile).contains(Self.replacement))
    }

    @Test(
        "an edit through a symbolic link meets a rule on the folder of the link",
        arguments: [uniqueFind, similarFind])
    func aRuleOnALinkedFolderHidesTheContent(_ find: String) async throws {
        let fixture = try Fixture()
        let rule = try fixture.linkingTheDeniedFolder()

        let output = try await fixture.snippet(Self.edit(Self.secretFile, find: find), under: rule)

        #expect(!output.contains(Self.mark), "output: \(output)")
    }

    @Test("a patch through a symbolic link meets a rule on the folder of the link")
    func aRuleOnALinkedFolderHidesTheContentOfAPatch() async throws {
        let fixture = try Fixture()
        let rule = try fixture.linkingTheDeniedFolder()
        let patch = Self.patch(of: Self.secretFile, find: Self.similarFind)

        let output = try await fixture.snippet("tools.files.patch({ patch: \(Self.literal(patch)) })", under: rule)

        #expect(output.contains("nearMiss"), "output: \(output)")
        #expect(!output.contains(Self.mark), "output: \(output)")
    }

    @Test(
        "the progress event of a change has no content of a file that the caller cannot read",
        arguments: recordedCalls)
    func theProgressEventHidesTheContent(_ call: String) async throws {
        let fixture = try Fixture()

        let details = try await fixture.progressDetails(of: call, under: fixture.rule(.readFile))

        #expect(details.contains { FileChangeSet(operationEventDetail: $0) != nil }, "details: \(details)")
        #expect(!details.contains { $0.contains(Self.mark) }, "details: \(details)")
    }

    @Test("the progress event of a delete of a link has no content of its denied target")
    func theDeleteOfALinkHidesTheTarget() async throws {
        let fixture = try Fixture()
        let link = "docs/alias"
        try FileManager.default.createSymbolicLink(
            atPath: fixture.root.appendingPathComponent(link).path(percentEncoded: false),
            withDestinationPath: "../\(Self.secretFile)")

        let details = try await fixture.progressDetails(
            of: "tools.files.delete({ path: \(Self.literal(link)) })", under: fixture.rule(.readFileInFolder),
            allowSymlinks: true)

        #expect(details.contains { FileChangeSet(operationEventDetail: $0) != nil }, "details: \(details)")
        #expect(!details.contains { $0.contains(Self.mark) }, "details: \(details)")
    }

    @Test("a removed folder meets a rule on a folder below a link, also with a slash at the end of its path")
    func aRemovedFolderBelowALinkHidesTheContent() async throws {
        let fixture = try Fixture()
        let inner = fixture.root.appendingPathComponent("\(Self.secretsFolder)/sub/inner")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try Self.content.write(to: inner.appendingPathComponent("key.txt"), atomically: true, encoding: .utf8)
        let linked = try fixture.linkingTheDeniedFolder()
        let rule = PersonRule(commands: [Self.readFile], folders: linked.folders.map { $0 + "sub/inner/" })
        let path = "\(Self.secretsFolder)/sub/"

        let details = try await fixture.progressDetails(
            of: "tools.files.removeDirectory({ path: \(Self.literal(path)), recursive: true })", under: rule)

        #expect(details.contains { FileChangeSet(operationEventDetail: $0) != nil }, "details: \(details)")
        #expect(!details.contains { $0.contains(Self.mark) }, "details: \(details)")
    }

    @Test("the progress event of a change of a readable file keeps its content")
    func theProgressEventKeepsTheContentOfAReadableFile() async throws {
        let fixture = try Fixture()

        let details = try await fixture.progressDetails(
            of: Self.edit(Self.openFile, find: Self.uniqueFind), under: fixture.rule(.readFileInFolder))

        #expect(details.contains { $0.contains(Self.mark) }, "details: \(details)")
    }

    @Test("a rule on each read of a folder hides the content of an edit that applies")
    func aFolderRuleOnReadsHidesTheContentOfAnAppliedEdit() async throws {
        let fixture = try Fixture()

        let output = try await fixture.snippet(
            "tools.files.edit({ path: \(Self.literal(Self.secretFile)), find: [\(Self.literal(Self.uniqueFind))], "
                + "replace: [\(Self.literal(Self.replacement))] })", under: fixture.rule(.readsInFolder))

        #expect(output.contains("applied"), "output: \(output)")
        #expect(!output.contains(Self.mark), "output: \(output)")
        #expect(try fixture.text(of: Self.secretFile).contains(Self.replacement))
    }

    @Test("a patch that applies gives no fingerprint of a file that the caller cannot read")
    func anAppliedPatchHidesTheFingerprint() async throws {
        let fixture = try Fixture()
        let patch = Self.patch(of: Self.secretFile, find: Self.uniqueFind)

        let output = try await fixture.snippet(
            "tools.files.patch({ patch: \(Self.literal(patch)) })", under: fixture.rule(.readFile))

        #expect(output.contains("applied"), "output: \(output)")
        #expect(!output.contains("hash"), "output: \(output)")
        #expect(!output.contains("bytesWritten"), "output: \(output)")
        #expect(try fixture.text(of: Self.secretFile).contains(Self.replacement))
    }

    @Test("an edit of the files tool that applies changes the file and gives no content")
    func anAppliedDirectEditHidesTheContent() async throws {
        let fixture = try Fixture()

        let answer = try await fixture.direct(
            ["path": Self.secretFile, "find": [Self.uniqueFind], "replace": [Self.replacement]],
            under: fixture.rule(.readFile))

        #expect(answer.contains("applied"), "answer: \(answer)")
        #expect(!answer.contains(Self.mark), "answer: \(answer)")
        #expect(try fixture.text(of: Self.secretFile).contains(Self.replacement))
    }

    @Test(
        "a folder rule lets an edit outside the folder give its content",
        arguments: [Denial.readFileInFolder, .readsInFolder])
    func anEditOutsideTheDeniedFolderGivesTheContent(_ denial: Denial) async throws {
        let fixture = try Fixture()
        let rule = fixture.rule(denial)

        let failed = try await fixture.snippet(
            "tools.files.edit({ path: \(Self.literal(Self.openFile)), find: [\(Self.literal(Self.similarFind))], "
                + "replace: [\(Self.literal(Self.replacement))] })", under: rule)
        let applied = try await fixture.snippet(
            "tools.files.edit({ path: \(Self.literal(Self.openFile)), find: [\(Self.literal(Self.uniqueFind))], "
                + "replace: [\(Self.literal(Self.replacement))] })", under: rule)

        #expect(failed.contains(Self.mark), "output: \(failed)")
        #expect(applied.contains(Self.mark), "output: \(applied)")
    }
}
