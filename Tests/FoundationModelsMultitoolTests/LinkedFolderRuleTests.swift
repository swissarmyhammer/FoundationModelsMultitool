// `LinkedFolderRuleTests` — one table over the file operations: a path through a
// link to a folder meets the rule of the folder that it reaches (card
// ^6e81a86).
//
// Each fixture has a folder `secrets`, which a rule names, and a folder
// `public` with the same files. The link `alias` goes to `secrets`, and the
// link `window` goes to `public`. Each operation runs two times: through
// `alias`, where the rule must stop it before it changes the disk, and through
// `window`, where it must run, so the rule is not one that stops each call.
// The paths of the calls are absolute and name the link, so only the real
// place of a call is in the folder of the rule. The work folder itself is a
// resolved path, so no link but these is in a path.
//
// The doors of an operation: `tools.*` in a snippet, a GraphQL document with
// `tools.graphql`, with the model tool `graphql` under each of the two checks
// of a host, a call of the endpoint `files` that the host gates itself (as for
// a client of the host), and a direct call of the `files` tool with its check.
//
// `Line` holds each part that differs between the package lines.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsHooks
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The one table over the file operations, under a rule on a folder that a
/// link goes to.
@Suite("LinkedFolderRuleTests", .ownsTemporaryDirectories)
struct LinkedFolderRuleTests {

    /// The calls and the setup that differ between the package lines.
    enum Line {
        /// Runs work as a call of a model in a session: a mutation needs one.
        static func asModel<Result>(_ work: () async throws -> Result) async throws -> Result {
            try await ToolContext.$current.withValue(LeasedSession().context, operation: work)
        }

        /// Mounts the files capability of a folder.
        static func files(_ builder: MultiTool.Builder, root: URL) -> MultiTool.Builder {
            builder.withFiles(root: root)
        }

        /// The `files` tool of a folder.
        static func filesTool(root: URL) throws -> FilesTool {
            try FilesTool(root: root)
        }

        /// Mounts the snapshots capability of a store.
        static func snapshots(_ builder: MultiTool.Builder, store: SnapshotStore, key: String) throws
            -> MultiTool.Builder
        {
            try builder.withCapability(SnapshotsCapability(store: store, sessionKey: { _ in key }))
        }

        /// The endpoint `files` of a folder, which a host gates itself for its
        /// clients.
        static func endpoint(root: URL) -> any GraphQLEndpoint {
            FilesCapability(root: root, folderWatcher: nil).graph
        }

        /// Gates one call of the endpoint as the host does, and runs it.
        static func hostCall(_ document: String, of endpoint: any GraphQLEndpoint, check: any GraphQLFieldCheck)
            async throws -> String
        {
            if let denial = await GraphQLGate.check(
                query: document, variables: [:], operationName: nil, endpoint: endpoint, viewer: nil,
                checks: endpoint.declaringTouchedPaths([check]))
            {
                return "\(denial.code): \(denial.message)"
            }
            return try await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: nil)
        }

        /// Whether the snippet verb that removes one file has the fact `read` on this line. `tools.files.delete`
        /// declares `change` and `delete` only, so a rule about reads does not select it, with a link or with none. Its
        /// answer holds no content.
        static func isAReadToo(_ call: Call) -> Bool {
            !(call.door == .snippet && call.operation.name == "trash a file")
        }

        /// The snippet call that removes a file or a folder.
        static func trash(_ path: String, recursive: Bool) -> String {
            recursive
                ? "tools.files.removeDirectory({ path: \(literal(path)), recursive: true })"
                : "tools.files.delete({ path: \(literal(path)) })"
        }

        /// The snippet call that searches the text of a folder.
        static func grep(_ path: String) -> String {
            "tools.files.grep({ pattern: \".\", path: \(literal(path)) })"
        }

        /// The snippet call that finds the files of a folder by name.
        static func glob(_ path: String) -> String {
            "tools.files.glob({ pattern: \"*\", path: \(literal(path)) })"
        }

        /// The snippet call that applies a patch.
        static func patch(_ envelope: String) -> String {
            "tools.files.patch({ patch: \(literal(envelope)) })"
        }
    }

    /// The place in a call where the folder behind a link goes: the absolute
    /// path of the link.
    static let linkMark = "<link>"

    /// The place in a call where the absolute path of the work folder goes.
    static let rootMark = "<root>"

    /// The link that goes to the folder of the rule.
    static let deniedLink = "alias"

    /// The link that goes to a folder that no rule names.
    static let openLink = "window"

    /// The folder of the rule, relative to the work folder.
    static let secretsFolder = "secrets"

    /// The folder that no rule names, with the same files as ``secretsFolder``.
    static let publicFolder = "public"

    /// The text that no answer of a denied read holds.
    static let mark = "hidden-value"

    /// The content of each file.
    static let content = "alpha \(mark) one\nbeta\n"

    /// The files of each of the two folders, relative to the folder.
    static let files = ["key.txt", "folder/inner.txt"]

    /// A file outside the two folders, relative to the work folder.
    static let plainFile = "docs/plain.txt"

    /// The codes of a refusal by a rule: of the call, and of an edit by
    /// content of a file that the caller cannot read.
    static let refusalCodes = [PersonRule.deniedCode, "FILE_EDIT_NEEDS_READ"]

    /// The rule on the folder.
    enum Guarded: String, CaseIterable, Sendable {
        /// A rule on each read in the folder.
        case readsDenied
        /// A rule on each change in the folder.
        case changesDenied

        /// The rule about the folder of a work folder.
        ///
        /// - Parameter root: The work folder, as a resolved path.
        /// - Returns: The rule.
        func rule(in root: URL) -> PersonRule {
            let folder = root.appendingPathComponent(LinkedFolderRuleTests.secretsFolder).path(percentEncoded: false)
            let actions: Set<OperationFact> = self == .readsDenied ? [.read] : [.change, .delete]
            return PersonRule(actions: actions, folders: [folder])
        }
    }

    /// How a call reaches the package, and which check the host gives.
    enum Door: String, CaseIterable, Sendable {
        /// A `tools.*` call of a snippet, with the inner-call check.
        case snippet
        /// A GraphQL document with `tools.graphql`, with the inner-call check.
        case snippetGraphQL
        /// A document of the model tool `graphql`, with the inner-call check.
        case graphQLWithInnerCallCheck
        /// A document of the model tool `graphql`, with the field check.
        case graphQLWithFieldChecks
        /// A direct call of the `files` tool, with its check.
        case filesTool
        /// A call of the endpoint `files` that the host gates itself.
        case hostGate
    }

    /// The names of the fields of the group `files` that are other names in
    /// the endpoint.
    static let endpointNames = [
        "{ show(": "{ file(", "{ list(path": "{ files(path", "{ trash(": "{ trashFile(", "{ add(": "{ addFile(",
        "{ update(": "{ updateFile(",
    ]

    /// The document of the endpoint for a document of the group `files`: the
    /// field of the group with no wrapper, in the names of the endpoint.
    ///
    /// - Parameter document: The document of the group.
    /// - Returns: The document of the endpoint.
    static func endpointDocument(_ document: String) -> String {
        let named = endpointNames.reduce(document) { text, names in
            text.replacingOccurrences(of: "files " + names.key, with: "files " + names.value)
        }
        guard let wrapper = named.range(of: "files { ") else {
            return named
        }
        return String(named.replacingCharacters(in: wrapper, with: "").dropLast(" }".count))
    }

    /// One value of a field of a direct call of the `files` tool.
    enum Value: Sendable {
        /// A text.
        case text(String)
        /// A list of texts.
        case texts([String])
        /// A flag.
        case flag(Bool)
    }

    /// One file operation, with its call at each door that has it. Each path of
    /// a call starts with ``linkMark`` or ``rootMark``.
    struct FileOperationCase: Sendable, CustomTestStringConvertible {
        /// The name of the operation.
        let name: String

        /// `true` when the operation changes the disk.
        let changes: Bool

        /// The `tools.*` call of a snippet, or `nil` for no verb.
        var verb: (@Sendable (_ link: String) -> String)?

        /// The GraphQL documents of the operation.
        var documents: [String] = []

        /// The fields of the direct call of the `files` tool, or empty for no
        /// operation of the tool.
        var fields: [String: Value] = [:]

        /// The name of the case.
        var testDescription: String { name }
    }

    /// A text as a literal of JavaScript, of GraphQL and of JSON.
    ///
    /// - Parameter text: The text.
    /// - Returns: The literal.
    static func literal(_ text: String) -> String {
        let data = try? JSONSerialization.data(
            withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    /// The envelope of one section of a patch.
    ///
    /// - Parameter section: The section.
    /// - Returns: The envelope.
    static func envelope(_ section: String) -> String {
        "*** Begin Patch\n\(section)\n*** End Patch\n"
    }

    /// The operation of one patch.
    ///
    /// - Parameters:
    ///   - name: The name of the case.
    ///   - section: The section of the patch.
    /// - Returns: The case.
    static func patchCase(_ name: String, _ section: String) -> FileOperationCase {
        let patch = envelope(section)
        return FileOperationCase(
            name: name, changes: true, verb: { link in Line.patch(patch.replacingOccurrences(of: linkMark, with: link)) },
            documents: ["mutation { files { patchFiles(input: { patch: \(literal(patch)) }) { status } } }"],
            fields: ["op": .text("edit file"), "patch": .text(patch)])
    }

    /// The table: each file operation of the package that takes a path.
    static let operations: [FileOperationCase] = [
        FileOperationCase(
            name: "read", changes: false, verb: { "tools.files.read({ path: \(literal($0 + "/key.txt")) })" },
            documents: [
                "{ files { show(id: \"<link>/key.txt\") { text } } }",
                "{ files { show(id: \"<link>/key.txt\") { size } } }",
                "{ files { show(id: \"<link>/key.txt\") { kind } } }",
            ],
            fields: ["op": .text("read file"), "path": .text("<link>/key.txt")]),
        FileOperationCase(
            name: "search text", changes: false, verb: { Line.grep($0 + "/folder") },
            documents: [
                "{ files { grep(pattern: \".\", path: \"<link>/folder\") { matches { text } } } }",
                "{ files { search(query: \".\", path: \"<link>/folder\") { items { text } } } }",
            ],
            fields: ["op": .text("search files"), "pattern": .text("."), "path": .text("<link>/folder")]),
        FileOperationCase(
            name: "search names", changes: false, verb: { Line.glob($0 + "/folder") },
            documents: ["{ files { glob(pattern: \"*\", path: \"<link>/folder\") { files } } }"],
            fields: ["op": .text("search files"), "glob": .text("*"), "path": .text("<link>/folder")]),
        FileOperationCase(
            name: "list", changes: false, verb: { "tools.files.list({ path: \(literal($0 + "/folder")) })" },
            documents: ["{ files { list(path: \"<link>/folder\") { items { path } } } }"],
            fields: ["op": .text("list files"), "path": .text("<link>/folder")]),
        FileOperationCase(
            name: "write a file", changes: true,
            verb: { "tools.files.write({ path: \(literal($0 + "/key.txt")), content: \"new\" })" },
            documents: ["mutation { files { update(input: { id: \"<link>/key.txt\", content: \"new\" }) { id } } }"],
            fields: ["op": .text("write file"), "path": .text("<link>/key.txt"), "content": .text("new")]),
        FileOperationCase(
            name: "write a new file", changes: true,
            verb: { "tools.files.write({ path: \(literal($0 + "/new.txt")), content: \"new\" })" },
            documents: ["mutation { files { add(input: { id: \"<link>/new.txt\", content: \"new\" }) { id } } }"],
            fields: ["op": .text("write file"), "path": .text("<link>/new.txt"), "content": .text("new")]),
        FileOperationCase(
            name: "edit by content", changes: true,
            verb: { "tools.files.edit({ path: \(literal($0 + "/key.txt")), find: [\"beta\"], replace: [\"new\"] })" },
            documents: [
                "mutation { files { update(input: { id: \"<link>/key.txt\", find: [\"beta\"], replace: [\"new\"] }) "
                    + "{ id } } }"
            ],
            fields: [
                "op": .text("edit file"), "path": .text("<link>/key.txt"), "find": .texts(["beta"]),
                "replace": .texts(["new"]),
            ]),
        FileOperationCase(
            name: "edit the whole content", changes: true,
            verb: { "tools.files.edit({ path: \(literal($0 + "/key.txt")), content: \"new\" })" },
            fields: ["op": .text("edit file"), "path": .text("<link>/key.txt"), "content": .text("new")]),
        patchCase("patch: add", "*** Add File: <link>/new.txt\n+new"),
        patchCase("patch: update", "*** Update File: <link>/key.txt\n*** Find:\nbeta\n*** Replace:\nnew"),
        patchCase("patch: delete", "*** Delete File: <link>/key.txt"),
        patchCase(
            "patch: move into",
            "*** Update File: <root>/docs/plain.txt\n*** Move to: <link>/moved.txt\n*** Find:\nbeta\n*** Replace:\nnew"),
        patchCase(
            "patch: move out",
            "*** Update File: <link>/key.txt\n*** Move to: <root>/docs/moved.txt\n*** Find:\nbeta\n*** Replace:\nnew"),
        FileOperationCase(
            name: "trash a file", changes: true, verb: { Line.trash($0 + "/key.txt", recursive: false) },
            documents: ["mutation { files { trash(input: { id: \"<link>/key.txt\" }) { path text size } } }"],
            fields: ["op": .text("trash file"), "path": .text("<link>/key.txt")]),
        FileOperationCase(
            name: "trash a folder", changes: true, verb: { Line.trash($0 + "/folder", recursive: true) },
            documents: ["mutation { files { trash(input: { id: \"<link>/folder\", recursive: true }) { path } } }"],
            fields: ["op": .text("trash file"), "path": .text("<link>/folder"), "recursive": .flag(true)]),
        FileOperationCase(
            name: "remove a file", changes: true,
            documents: ["mutation { files { removeFile(input: { path: \"<link>/key.txt\" }) { path } } }"]),
        FileOperationCase(
            name: "remove a folder", changes: true,
            documents: [
                "mutation { files { removeFolder(input: { path: \"<link>/folder\", recursive: true }) { path } } }"
            ]),
        FileOperationCase(
            name: "add a folder", changes: true,
            documents: ["mutation { files { addFolder(input: { path: \"<link>/made\" }) { path } } }"]),
    ]

    /// One call of the table: one operation at one door.
    struct Call: Sendable, CustomTestStringConvertible {
        /// The operation.
        let operation: FileOperationCase

        /// The door.
        let door: Door

        /// The document, for a door of GraphQL.
        var document: String = ""

        /// The name of the case.
        var testDescription: String {
            "\(operation.name), \(door.rawValue) \(document)"
        }
    }

    /// Each operation of the table at each door that has it.
    static let calls: [Call] = operations.flatMap { operation in
        var calls: [Call] = []
        if operation.verb != nil {
            calls.append(Call(operation: operation, door: .snippet))
        }
        if !operation.fields.isEmpty {
            calls.append(Call(operation: operation, door: .filesTool))
        }
        for door in [Door.snippetGraphQL, .graphQLWithInnerCallCheck, .graphQLWithFieldChecks, .hostGate] {
            calls += operation.documents.map { Call(operation: operation, door: door, document: $0) }
        }
        return calls
    }

    /// A work folder with the two folders and the two links.
    struct Fixture {
        /// The work folder, as a resolved path.
        let root: URL

        /// Makes the folder, its files and its links.
        ///
        /// - Throws: An error of the file system.
        init() throws {
            let made = TestSupport.makeTemporaryDirectory(named: "LinkedFolderRuleTests")
            root = URL(fileURLWithPath: resolvedPath(made.path(percentEncoded: false)), isDirectory: true)
            let folders = [LinkedFolderRuleTests.secretsFolder, LinkedFolderRuleTests.publicFolder]
            let files = folders.flatMap { folder in LinkedFolderRuleTests.files.map { "\(folder)/\($0)" } }
            for file in files + [LinkedFolderRuleTests.plainFile] {
                let url = root.appendingPathComponent(file)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try LinkedFolderRuleTests.content.write(to: url, atomically: true, encoding: .utf8)
            }
            let links = [
                LinkedFolderRuleTests.deniedLink: LinkedFolderRuleTests.secretsFolder,
                LinkedFolderRuleTests.openLink: LinkedFolderRuleTests.publicFolder,
            ]
            for (link, destination) in links {
                try FileManager.default.createSymbolicLink(
                    atPath: root.appendingPathComponent(link).path(percentEncoded: false),
                    withDestinationPath: destination)
            }
        }

        /// Each file and folder in the folder of the rule, with the bytes of
        /// each file.
        ///
        /// - Returns: The content by relative path.
        /// - Throws: An error of the file system.
        func secrets() throws -> [String: Data] {
            let folder = root.appendingPathComponent(LinkedFolderRuleTests.secretsFolder)
            let paths = try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
            return Dictionary(
                uniqueKeysWithValues: paths.map { path in
                    (path, (try? Data(contentsOf: folder.appendingPathComponent(path))) ?? Data())
                })
        }

        /// A text of a call with the paths of a link.
        ///
        /// - Parameters:
        ///   - text: The text, with ``LinkedFolderRuleTests/linkMark`` and
        ///     ``LinkedFolderRuleTests/rootMark``.
        ///   - link: The link.
        /// - Returns: The text.
        func placed(_ text: String, through link: String) -> String {
            let folder = root.appendingPathComponent(link, isDirectory: false).path(percentEncoded: false)
            var base = root.path(percentEncoded: false)
            while base.hasSuffix("/") { base.removeLast() }
            return text.replacingOccurrences(of: LinkedFolderRuleTests.linkMark, with: folder)
                .replacingOccurrences(of: LinkedFolderRuleTests.rootMark, with: base)
        }

        /// Runs one call of the table through a link, under a rule.
        ///
        /// - Parameters:
        ///   - call: The call.
        ///   - link: The link.
        ///   - guarded: The rule.
        /// - Returns: The whole answer, or the text of the error.
        /// - Throws: An error of the build.
        func run(_ call: Call, through link: String, under guarded: Guarded) async throws -> String {
            let rule = guarded.rule(in: root)
            do {
                switch call.door {
                case .snippet:
                    let linkPath = root.appendingPathComponent(link, isDirectory: false).path(percentEncoded: false)
                    let verb = try #require(call.operation.verb)
                    return try await snippet(placed(verb(linkPath), through: link), under: rule)
                case .snippetGraphQL:
                    return try await snippet(
                        "tools.graphql(\(LinkedFolderRuleTests.literal(placed(call.document, through: link))))",
                        under: rule)
                case .graphQLWithInnerCallCheck:
                    return try await graphQL(
                        placed(call.document, through: link), of: try builder().withInnerCallCheck(rule.check))
                case .graphQLWithFieldChecks:
                    return try await graphQL(
                        placed(call.document, through: link),
                        of: try builder().withGraphQLFieldChecks([rule.fieldCheck]))
                case .filesTool:
                    return try await direct(call.operation.fields, through: link, under: rule)
                case .hostGate:
                    let document = LinkedFolderRuleTests.endpointDocument(placed(call.document, through: link))
                    return try await Line.asModel {
                        try await Line.hostCall(document, of: Line.endpoint(root: root), check: rule.fieldCheck)
                    }
                }
            } catch {
                return String(describing: error)
            }
        }

        /// The builder with the files capability of the folder.
        ///
        /// - Returns: The builder.
        /// - Throws: An error of the capability.
        private func builder() throws -> MultiTool.Builder {
            Line.files(MultiTool.Builder(mode: .open), root: root)
        }

        /// Runs one call in a snippet under the inner-call check.
        ///
        /// - Parameters:
        ///   - code: The call.
        ///   - rule: The rule.
        /// - Returns: The output.
        /// - Throws: An error of the build or of the snippet.
        private func snippet(_ code: String, under rule: PersonRule) async throws -> String {
            let tool = MultiTool(registry: try builder().withInnerCallCheck(rule.check).buildRegistry())
            return try await Line.asModel {
                try await tool.call(
                    arguments: RunCodeArguments(
                        code: "try { return JSON.stringify(await \(code)); } catch (error) { return String(error); }"))
            }
        }

        /// Runs one document with the model tool `graphql`.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - builder: The builder, with the check of the host.
        /// - Returns: The response.
        /// - Throws: An error of the build or of the call.
        private func graphQL(_ document: String, of builder: MultiTool.Builder) async throws -> String {
            let registry = try builder.buildRegistry()
            let tool = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            return try await Line.asModel {
                try await tool.call(arguments: GraphQLArguments(query: document))
            }
        }

        /// Runs one operation of the `files` tool with the check of a rule.
        ///
        /// - Parameters:
        ///   - fields: The fields of the operation.
        ///   - link: The link.
        ///   - rule: The rule.
        /// - Returns: The answer.
        /// - Throws: An error of the tool.
        private func direct(_ fields: [String: Value], through link: String, under rule: PersonRule) async throws
            -> String
        {
            let tool = try Line.filesTool(root: root).checkingContentReads(with: rule.check)
            let properties: [(String, any ConvertibleToGeneratedContent)] = fields.keys.sorted().map { key in
                switch fields[key]! {
                case .text(let text): (key, placed(text, through: link))
                case .texts(let texts): (key, texts.map { placed($0, through: link) })
                case .flag(let flag): (key, flag)
                }
            }
            return try await tool.call(
                arguments: GeneratedContent(properties: properties, uniquingKeysWith: { first, _ in first }))
        }
    }

    @Test("an operation through a link meets the rule on the folder that it reaches", arguments: calls, Guarded.allCases)
    func theRuleOfTheRealFolderStopsTheOperation(_ call: Call, _ guarded: Guarded) async throws {
        try await expectTheRule(guarded, toStop: call, through: Self.deniedLink)
    }

    @Test("an operation by the path of the folder meets the rule on it", arguments: calls, Guarded.allCases)
    func theRuleStopsTheOperationWithNoLink(_ call: Call, _ guarded: Guarded) async throws {
        try await expectTheRule(guarded, toStop: call, through: Self.secretsFolder)
    }

    /// Runs one call through a path to the folder of the rule, and expects the
    /// answer of the rule.
    ///
    /// - Parameters:
    ///   - guarded: The rule.
    ///   - call: The call.
    ///   - link: The folder of the path: the link, or the folder itself.
    /// - Throws: An error of the fixture.
    private func expectTheRule(_ guarded: Guarded, toStop call: Call, through link: String) async throws {
        let fixture = try Fixture()
        let before = try fixture.secrets()

        let answer = try await fixture.run(call, through: link, under: guarded)

        let refused = Self.refusalCodes.contains { answer.contains($0) }
        let selected = guarded == .readsDenied ? Line.isAReadToo(call) : call.operation.changes
        #expect(refused == selected, "answer: \(answer)")
        if refused || !call.operation.changes {
            #expect(try fixture.secrets() == before, "answer: \(answer)")
        }
        if guarded == .readsDenied {
            #expect(!answer.contains(Self.mark), "answer: \(answer)")
        }
    }

    // MARK: - Patches

    /// Patches whose headers cannot be read, each with a path of the folder of
    /// the rule.
    static let unreadablePatches = [
        "*** Delete File: secrets/key.txt",
        "*** Begin Patch\n*** Remove File: secrets/key.txt\n*** End Patch\n",
        "*** Begin Patch\n*** Delete File: secrets/key.txt\n",
    ]

    @Test(
        "a patch whose paths cannot be read is refused under a check", arguments: unreadablePatches,
        [Door.snippet, .snippetGraphQL, .graphQLWithInnerCallCheck, .graphQLWithFieldChecks, .filesTool, .hostGate])
    func aPatchWithUnreadablePathsFailsClosed(_ patch: String, _ door: Door) async throws {
        let fixture = try Fixture()
        let before = try fixture.secrets()
        let operation = FileOperationCase(
            name: "unreadable patch", changes: true, verb: { _ in Line.patch(patch) },
            documents: ["mutation { files { patchFiles(input: { patch: \(Self.literal(patch)) }) { status } } }"],
            fields: ["op": .text("edit file"), "patch": .text(patch)])

        let answer = try await fixture.run(
            Call(operation: operation, door: door, document: operation.documents[0]), through: Self.openLink,
            under: .changesDenied)

        #expect(answer.contains(UnreadablePaths.code), "answer: \(answer)")
        #expect(try fixture.secrets() == before, "answer: \(answer)")
    }

    @Test(
        "a patch with relative headers meets a change rule on their folder",
        arguments: ["secrets", "alias"],
        [Door.snippet, .snippetGraphQL, .graphQLWithInnerCallCheck, .graphQLWithFieldChecks, .filesTool, .hostGate])
    func aRelativePatchHeaderMeetsTheRule(_ folder: String, _ door: Door) async throws {
        let fixture = try Fixture()
        let before = try fixture.secrets()
        let operation = Self.patchCase("patch: delete, relative", "*** Delete File: \(folder)/key.txt")

        let answer = try await fixture.run(
            Call(operation: operation, door: door, document: operation.documents[0]), through: Self.deniedLink,
            under: .changesDenied)

        #expect(answer.contains(PersonRule.deniedCode), "answer: \(answer)")
        #expect(try fixture.secrets() == before, "answer: \(answer)")
    }

    @Test("an operation through a link to another folder runs under the rule", arguments: calls, Guarded.allCases)
    func theOperationThroughAnOpenLinkRuns(_ call: Call, _ guarded: Guarded) async throws {
        let fixture = try Fixture()

        let answer = try await fixture.run(call, through: Self.openLink, under: guarded)

        #expect(!Self.refusalCodes.contains { answer.contains($0) }, "answer: \(answer)")
        #expect(!answer.contains("\"errors\""), "answer: \(answer)")
    }

    // MARK: - The snapshots

    /// The calls of the snapshots that touch files. They take no path: they act
    /// on the files of the work tree, which the check gets by their real
    /// places.
    static let snapshotCalls = [
        "tools.snapshots.take({})",
        "tools.graphql(\"mutation { snapshots { takeSnapshot(input: { sessionId: \\\"session-linked\\\" }) "
            + "{ index } } }\")",
        "tools.graphql(\"mutation { snapshots { rollbackSnapshot(input: { id: \\\"session-linked:0\\\" }) "
            + "{ index } } }\")",
    ]

    @Test(
        "a take and a rollback meet the rule on a folder that a link goes to", arguments: snapshotCalls,
        Guarded.allCases)
    func theRuleStopsASnapshotChange(_ call: String, _ guarded: Guarded) async throws {
        let key = "linked"
        let sessionID = "session-\(key)"
        let repository = try TemporaryGitRepository()
        let root = URL(
            fileURLWithPath: resolvedPath(repository.workDirectory.path(percentEncoded: false)), isDirectory: true)
        let secret = "\(Self.secretsFolder)/key.txt"
        try repository.write(Self.content, to: secret)
        try FileManager.default.createSymbolicLink(
            atPath: root.appendingPathComponent(Self.deniedLink, isDirectory: false).path(percentEncoded: false),
            withDestinationPath: Self.secretsFolder)
        try repository.commit(message: "one")
        let store = SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: "LinkedFolderRuleTests"))
        let session = HookSession(
            sessionID: sessionID, sessionKey: key, parentSessionID: nil, workingDirectory: root,
            dataDirectory: TestSupport.makeTemporaryDirectory(named: "LinkedFolderRuleTests"))
        try await store.open(sessionKey: key, owner: sessionID, workingDirectory: root)
        try repository.write("changed \(Self.mark)\n", to: secret)
        let registry = try Line.snapshots(MultiTool.Builder(mode: .open), store: store, key: key)
            .withInnerCallCheck(guarded.rule(in: root).check)
            .buildRegistry()

        let answer = try await Line.asModel {
            try await HookSession.$current.withValue(session) {
                try await MultiTool(registry: registry).call(
                    arguments: RunCodeArguments(
                        code: "try { return JSON.stringify(await \(call)); } catch (error) { return String(error); }"))
            }
        }

        #expect(answer.contains(PersonRule.deniedCode), "answer: \(answer)")
        #expect(
            try String(contentsOf: root.appendingPathComponent(secret), encoding: .utf8) == "changed \(Self.mark)\n")
    }
}
