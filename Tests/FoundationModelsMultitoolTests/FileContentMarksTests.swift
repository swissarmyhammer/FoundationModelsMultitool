// `FileContentMarksTests` — the field marks of the groups files, snapshots
// and git through `GraphQLGate` (step 3b, card 01M9B5X64DK068DCEC7DGYHW6Q): a
// field that gives the content of a file runs `read file` at each depth and in
// a fragment, a selection with no content runs no read, and each mutation runs
// an operation, so the check never gets one in `checkUnresolved`.
//
// The gate reads the schema and the marks of an endpoint and runs no field, so
// no case needs a file or a repository.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the marks of the fields that give the content of a
/// file, and of the mutations with no operation.
@Suite("FileContentMarksTests", .ownsTemporaryDirectories)
struct FileContentMarksTests {

    /// A check that denies each field that runs one operation, and each
    /// mutation that runs no operation.
    struct DenyingCheck: GraphQLFieldCheck {
        /// The code of a denial of a field that runs the operation.
        static let deniedCode = "DENIED"

        /// The code of a denial of a mutation that runs no operation.
        static let unresolvedCode = "UNRESOLVED"

        /// The op string of the operation that the check denies.
        let opString: String

        /// Whether the check denies a mutation that runs no operation. The
        /// default is `true`.
        var deniesUnresolved = true

        /// Denies a field whose operations have ``opString``.
        ///
        /// - Parameter work: The field and its operations.
        /// - Returns: The denial, or `nil`.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            guard work.operations.contains(where: { operation in operation.op == opString }) else {
                return nil
            }
            return GraphQLFieldDenial(code: Self.deniedCode, message: "The field \(work.field) runs \(opString).")
        }

        /// Denies each mutation that runs no operation, when
        /// ``deniesUnresolved`` is `true`.
        ///
        /// - Parameter work: The field.
        /// - Returns: The denial, or `nil`.
        func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
            guard deniesUnresolved else {
                return nil
            }
            return GraphQLFieldDenial(code: Self.unresolvedCode, message: "The field \(work.field) runs no operation.")
        }
    }

    /// The name of each temporary folder of a test.
    private static let testDirectoryName = "FileContentMarksTests"

    /// The op string of a read of the content of a file.
    private static let readFile = ReadFile.opString

    /// Runs the gate on a document, with a check that denies one operation.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - endpoint: The endpoint.
    ///   - opString: The operation that the check denies. The default is
    ///     `read file`.
    /// - Returns: The code of the denial, or `nil` when the document can run.
    static func denialCode(
        of document: String, on endpoint: any GraphQLEndpoint, denying opString: String = readFile,
        deniesUnresolved: Bool = true
    ) async -> String? {
        await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: endpoint,
            schema: GraphQLGateSchema(endpoint: endpoint), viewer: nil,
            checks: [DenyingCheck(opString: opString, deniesUnresolved: deniesUnresolved)],
            isChildRun: false, refusesUnknownCaller: false, nameHints: [:]
        )?.code
    }

    /// Requires that a document is valid on an endpoint, so that a case that
    /// expects no denial does not pass for a document that no field can run.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - endpoint: The endpoint.
    /// - Throws: An error when the document does not parse or does not
    ///   validate on the schema of the endpoint.
    static func requireValid(_ document: String, on endpoint: any GraphQLEndpoint) throws {
        let errors = validate(schema: try buildSchema(source: endpoint.schema), ast: try parse(source: document))
        try #require(errors.isEmpty, "errors: \(errors)")
    }

    /// The endpoint of a case of ``contentCases``.
    enum CaseEndpoint: Sendable {
        /// The `files` endpoint.
        case files

        /// The `snapshots` endpoint.
        case snapshots

        /// The `git` endpoint.
        case git
    }

    /// One field that gives the content of a file, through one root field.
    struct ContentCase: Sendable, CustomTestStringConvertible {
        /// The endpoint.
        let endpoint: CaseEndpoint

        /// The document that selects the field.
        let document: String

        /// The name of the case in the test report.
        var testDescription: String { document }
    }

    /// Each field of each `contentFields` list, through each root field that
    /// gives it.
    static let contentCases = [
        ContentCase(endpoint: .files, document: "{ diffs { diff } }"),
        ContentCase(endpoint: .files, document: #"{ diff(path: "a.txt") { diff } }"#),
        ContentCase(endpoint: .files, document: #"{ grep(pattern: "a") { matches { text } } }"#),
        ContentCase(endpoint: .files, document: #"{ search(query: "a") { rows { snippet } } }"#),
        ContentCase(
            endpoint: .files, document: #"mutation { removeFile(input: { path: "a.txt" }) { file { text } } }"#),
        ContentCase(endpoint: .snapshots, document: #"{ checkpoints(sessionId: "s") { changes { diff } } }"#),
        ContentCase(endpoint: .snapshots, document: #"{ checkpoint(sessionId: "s", index: 1) { changes { path } } }"#),
        ContentCase(
            endpoint: .snapshots,
            document: #"mutation { rollbackTimeline(input: { sessionId: "s", index: 1 }) { changes { diff } } }"#),
        ContentCase(
            endpoint: .snapshots,
            document: #"mutation { takeSnapshot(input: { sessionId: "s" }) { changes { diff } } }"#),
        ContentCase(endpoint: .git, document: #"{ commit(ref: "HEAD") { diff } }"#),
        ContentCase(endpoint: .git, document: #"{ blame(path: "a.txt") { lines { text } } }"#),
        ContentCase(endpoint: .git, document: "{ diff { changes { items { beforeContent } } } }"),
        ContentCase(endpoint: .git, document: "{ diff { changes { items { afterContent } } } }"),
    ]

    /// Gives the endpoint of a case.
    ///
    /// - Parameter endpoint: The endpoint of the case.
    /// - Returns: The endpoint.
    private static func endpoint(_ endpoint: CaseEndpoint) -> any GraphQLEndpoint {
        switch endpoint {
        case .files: files
        case .snapshots: snapshots
        case .git: GitGraph(root: TestSupport.makeTemporaryDirectory(named: testDirectoryName), deniedPaths: .none)
        }
    }

    @Test("each field that gives the content of a file runs read file", arguments: contentCases)
    func eachContentFieldIsARead(_ contentCase: ContentCase) async {
        let code = await Self.denialCode(
            of: contentCase.document, on: Self.endpoint(contentCase.endpoint), deniesUnresolved: false)

        #expect(code == DenyingCheck.deniedCode)
    }

    /// The `files` endpoint of a new session folder.
    private static var files: FilesGraph {
        FilesGraphTests.Setup().graph
    }

    /// The `snapshots` endpoint over a new store.
    private static var snapshots: SnapshotsGraph {
        SnapshotsGraph(
            store: SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: testDirectoryName)),
            sessionKey: { _ in nil })
    }

    // MARK: - files

    @Test("file(id:) { text } runs read file")
    func theTextOfAFileIsARead() async {
        let code = await Self.denialCode(of: #"{ file(id: "a.txt") { text } }"#, on: Self.files)

        #expect(code == DenyingCheck.deniedCode)
    }

    @Test("files { items { text } } runs read file")
    func theTextOfTheItemsOfAPageIsARead() async {
        let code = await Self.denialCode(of: "{ files { items { text } } }", on: Self.files)

        #expect(code == DenyingCheck.deniedCode)
    }

    @Test("a fragment that selects text runs read file")
    func aFragmentWithTheTextIsARead() async {
        let document = #"{ file(id: "a.txt") { ...Content } } fragment Content on File { text }"#

        #expect(await Self.denialCode(of: document, on: Self.files) == DenyingCheck.deniedCode)
    }

    @Test("file(id:) { id } runs no read")
    func theIdOfAFileIsNoRead() async throws {
        let document = #"{ file(id: "a.txt") { id } }"#
        try Self.requireValid(document, on: Self.files)

        #expect(await Self.denialCode(of: document, on: Self.files) == nil)
    }

    @Test("the text of a hit of search runs read file")
    func theTextOfASearchHitIsARead() async {
        let document = #"{ search(query: "a") { items { text } } }"#

        #expect(await Self.denialCode(of: document, on: Self.files) == DenyingCheck.deniedCode)
    }

    @Test("trashFile runs trash file")
    func trashFileRunsItsOperation() async {
        let document = #"mutation { trashFile(input: { id: "a.txt" }) { id } }"#

        let code = await Self.denialCode(of: document, on: Self.files, denying: TrashFile.opString)

        #expect(code == DenyingCheck.deniedCode)
    }

    @Test("addFolder runs write file, which makes each folder of its path")
    func addFolderRunsWriteFile() async {
        let document = #"mutation { addFolder(input: { path: "New" }) { path } }"#

        let code = await Self.denialCode(of: document, on: Self.files, denying: WriteFile.opString)

        #expect(code == DenyingCheck.deniedCode)
    }

    // MARK: - snapshots

    @Test("snapshot(id:) { changes } runs read file")
    func theChangesOfASnapshotAreARead() async {
        let document = #"{ snapshot(id: "s:1") { changes { diff } } }"#

        #expect(await Self.denialCode(of: document, on: Self.snapshots) == DenyingCheck.deniedCode)
    }

    @Test("snapshots { items { changes } } runs read file")
    func theChangesOfTheItemsOfAPageAreARead() async {
        let document = "{ snapshots { items { changes { path } } } }"

        #expect(await Self.denialCode(of: document, on: Self.snapshots) == DenyingCheck.deniedCode)
    }

    @Test("a fragment that selects the changes of a snapshot runs read file")
    func aFragmentWithTheChangesIsARead() async {
        let document = #"{ snapshot(id: "s:1") { ...Diffs } } fragment Diffs on Snapshot { changes { diff } }"#

        #expect(await Self.denialCode(of: document, on: Self.snapshots) == DenyingCheck.deniedCode)
    }

    @Test("snapshot(id:) { id } runs no read")
    func theIdOfASnapshotIsNoRead() async throws {
        let document = #"{ snapshot(id: "s:1") { id } }"#
        try Self.requireValid(document, on: Self.snapshots)

        #expect(await Self.denialCode(of: document, on: Self.snapshots) == nil)
    }

    @Test("rollbackSnapshot runs the GraphQL-only operation rollback snapshot")
    func rollbackSnapshotRunsItsOperation() async {
        let document = #"mutation { rollbackSnapshot(input: { id: "s:1" }) { id } }"#

        let code = await Self.denialCode(of: document, on: Self.snapshots, denying: RollbackSnapshotOperation.opString)

        #expect(code == DenyingCheck.deniedCode)
    }

    // MARK: - git

    @Test("the diff of a changed file of the status runs read file")
    func theDiffOfTheStatusIsARead() async {
        let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName), deniedPaths: .none)

        let code = await Self.denialCode(of: "{ status { files { items { diff } } } }", on: git)

        #expect(code == DenyingCheck.deniedCode)
    }

    @Test("the paths of the changed files of the status run no read")
    func thePathsOfTheStatusAreNoRead() async throws {
        let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName), deniedPaths: .none)
        let document = "{ status { files { items { path } } } }"
        try Self.requireValid(document, on: git)

        #expect(await Self.denialCode(of: document, on: git) == nil)
    }

    // MARK: - The group and the endpoint

    /// Gives the marks of an endpoint and of its group.
    ///
    /// - Parameter name: The name of the group.
    /// - Returns: The marks of the endpoint, and of the group.
    private static func marks(ofGroup name: String) -> (endpoint: GraphQLFieldMarks, group: GraphQLFieldMarks) {
        switch name {
        case FilesGraph.endpointName:
            let files = Self.files
            return (files.fieldMarks, files.catalogGroup.fieldMarks)
        case SnapshotsGraph.endpointName:
            let snapshots = Self.snapshots
            return (snapshots.fieldMarks, snapshots.catalogGroup.fieldMarks)
        case GitGraph.endpointName:
            let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: testDirectoryName), deniedPaths: .none)
            return (git.fieldMarks, git.catalogGroup.fieldMarks)
        default:
            let environment = EnvironmentGraph()
            return (environment.fieldMarks, environment.catalogGroup.fieldMarks)
        }
    }

    @Test(
        "each group gives the marks of its endpoint",
        arguments: [
            FilesGraph.endpointName, SnapshotsGraph.endpointName, GitGraph.endpointName, EnvironmentGraph.endpointName,
        ])
    func eachGroupGivesTheMarksOfItsEndpoint(_ name: String) {
        let marks = Self.marks(ofGroup: name)

        #expect(marks.group == marks.endpoint)
    }
}
