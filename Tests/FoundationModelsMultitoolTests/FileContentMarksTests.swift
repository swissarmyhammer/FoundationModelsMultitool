// `FileContentMarksTests` — the field marks of the groups files, snapshots
// and git through `GraphQLGate` (step 3b, card 01M9B5X64DK068DCEC7DGYHW6Q): a
// field that gives the content of a file runs `read file` at each depth and in
// a fragment, a selection with no content runs no read, and a mutation with no
// operation goes to `checkUnresolved`.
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

        /// Denies each mutation that runs no operation.
        ///
        /// - Parameter work: The field.
        /// - Returns: The denial.
        func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
            GraphQLFieldDenial(code: Self.unresolvedCode, message: "The field \(work.field) runs no operation.")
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
    private static func denialCode(
        of document: String, on endpoint: any GraphQLEndpoint, denying opString: String = readFile
    ) async -> String? {
        await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: endpoint, viewer: nil,
            checks: [DenyingCheck(opString: opString)]
        )?.code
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
    func theIdOfAFileIsNoRead() async {
        #expect(await Self.denialCode(of: #"{ file(id: "a.txt") { id } }"#, on: Self.files) == nil)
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

    @Test("addFolder runs no operation, so the check gets it in checkUnresolved")
    func addFolderIsUnresolved() async {
        let document = #"mutation { addFolder(input: { path: "New" }) { path } }"#

        #expect(await Self.denialCode(of: document, on: Self.files) == DenyingCheck.unresolvedCode)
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
    func theIdOfASnapshotIsNoRead() async {
        #expect(await Self.denialCode(of: #"{ snapshot(id: "s:1") { id } }"#, on: Self.snapshots) == nil)
    }

    @Test("rollbackSnapshot runs no operation, so the check gets it in checkUnresolved")
    func rollbackSnapshotIsUnresolved() async {
        let document = #"mutation { rollbackSnapshot(input: { id: "s:1" }) { id } }"#

        #expect(await Self.denialCode(of: document, on: Self.snapshots) == DenyingCheck.unresolvedCode)
    }

    // MARK: - git

    @Test("the diff of a changed file of the status runs read file")
    func theDiffOfTheStatusIsARead() async {
        let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName))

        let code = await Self.denialCode(of: "{ status { files { items { diff } } } }", on: git)

        #expect(code == DenyingCheck.deniedCode)
    }

    @Test("the paths of the changed files of the status run no read")
    func thePathsOfTheStatusAreNoRead() async {
        let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName))

        #expect(await Self.denialCode(of: "{ status { files { items { path } } } }", on: git) == nil)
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
        default:
            let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: testDirectoryName))
            return (git.fieldMarks, git.catalogGroup.fieldMarks)
        }
    }

    @Test(
        "each group gives the marks of its endpoint",
        arguments: [FilesGraph.endpointName, SnapshotsGraph.endpointName, GitGraph.endpointName])
    func eachGroupGivesTheMarksOfItsEndpoint(_ name: String) {
        let marks = Self.marks(ofGroup: name)

        #expect(marks.group == marks.endpoint)
    }
}
