// `SchemaOnlyGroupTests` — the schema-only form of each group of the package
// (Extras `docs/SHARED-SURFACES.md`, "THE SCHEMA-ONLY FORM OF A GROUP"; step
// 5): `files`, `sessions`, `snapshots`, `mcpServers`, `git` and
// `environment`. The host composes the one endpoint `sah` from these groups
// before a session exists, and binds the store of a group at the call.

import Darwin
import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `schemaOnlyGroup()` of each group of the package, and for the composer over these groups.
@Suite("SchemaOnlyGroupTests", .ownsTemporaryDirectories)
struct SchemaOnlyGroupTests {
    /// A group of the package.
    enum Group: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The `files` group.
        case files

        /// The `sessions` group.
        case sessions

        /// The `snapshots` group.
        case snapshots

        /// The `mcpServers` group.
        case mcpServers

        /// The `git` group.
        case git

        /// The `environment` group.
        case environment

        /// The name of the case in the test report.
        var testDescription: String { rawValue }

        /// Gives the schema-only form of the group.
        ///
        /// - Returns: The group.
        /// - Throws: The error of a schema that does not build.
        func schemaOnlyGroup() throws -> GraphQLCatalogGroup {
            switch self {
            case .files: try FilesGraph.schemaOnlyGroup()
            case .sessions: try SessionsGraph.schemaOnlyGroup()
            case .snapshots: try SnapshotsGraph.schemaOnlyGroup()
            case .mcpServers: try MCPServersGraph.schemaOnlyGroup()
            case .git: try GitGraph.schemaOnlyGroup()
            case .environment: try EnvironmentGraph.schemaOnlyGroup()
            }
        }

        /// Gives the group of a live endpoint, over a store of the test.
        ///
        /// - Returns: The group.
        func liveGroup() -> GraphQLCatalogGroup {
            switch self {
            case .files:
                FilesGraphTests.Setup().graph.catalogGroup
            case .sessions:
                SessionsGraph.endpoint(of: InMemorySessionDirectory()).catalogGroup
            case .snapshots:
                SnapshotsGraph(store: SnapshotStore(directory: temporaryFolder()), sessionKey: { _ in nil })
                    .catalogGroup
            case .mcpServers:
                MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage())).catalogGroup
            case .git:
                GitGraph(root: temporaryFolder(), deniedPaths: .none).catalogGroup
            case .environment:
                EnvironmentGraph().catalogGroup
            }
        }

        /// Makes a temporary folder of the test.
        ///
        /// - Returns: The folder.
        private func temporaryFolder() -> URL {
            TestSupport.makeTemporaryDirectory(named: SchemaOnlyGroupTests.testDirectoryName)
        }
    }

    /// The decoded response of a run.
    struct Response: Decodable {
        /// The `errors` of the response, each as a map.
        let errors: [Map]?

        /// The `extensions.code` of the first error, or `nil` when the response has no error.
        var firstCode: String? {
            errors?.first?.dictionary?["extensions"]?.dictionary?["code"]?.string
        }
    }

    /// The name of each temporary folder of a test.
    private static let testDirectoryName = "SchemaOnlyGroupTests"

    /// The session of a call that has one.
    private static let session = "session-1"

    /// Gives the schema-only form of each group of the package.
    ///
    /// - Returns: The groups.
    /// - Throws: The error of a schema that does not build.
    static func schemaOnlyGroups() throws -> [GraphQLCatalogGroup] {
        try Group.allCases.map { group in try group.schemaOnlyGroup() }
    }

    /// Decodes a response.
    ///
    /// - Parameter json: The response as JSON text.
    /// - Returns: The response.
    /// - Throws: A response that does not decode.
    private static func decode(_ json: String) throws -> Response {
        try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    // MARK: - The group

    @Test("the schema-only group is the live group", arguments: Group.allCases)
    func theSchemaOnlyGroupIsTheLiveGroup(_ group: Group) async throws {
        let live = group.liveGroup()

        #expect(
            await GraphQLSchemaOnlyGroupCheck.problems(
                schemaOnly: try group.schemaOnlyGroup(), live: live, liveEndpointNameHints: live.endpoint(nil).nameHints
            ).isEmpty)
    }

    @Test("a call through the schema-only endpoint of a session gets STORE_NOT_BOUND", arguments: Group.allCases)
    func aCallGetsStoreNotBound(_ group: Group) async throws {
        let json = try await group.schemaOnlyGroup().endpoint(Self.session).execute(
            query: "{ __typename }", variables: [:], operationName: nil, viewer: nil)

        #expect(try Self.decode(json).firstCode == SchemaOnlyGraphQLEndpoint.StoreNotBound.code)
    }

    @Test("the schema-only endpoint gives the schema that runs the documents of its group", arguments: Group.allCases)
    func theSchemaOnlyEndpointGivesItsRunningSchema(_ group: Group) throws {
        let endpoint = try group.schemaOnlyGroup().endpoint(nil)

        #expect(endpoint.executableSchema === group.liveGroup().endpoint(nil).executableSchema)
        #expect(endpoint.executableSchema != nil)
    }

    /// The start of each line of the output of the exit test that holds the fingerprint of one group.
    private static let fingerprintMark = "schema-only-group: "

    /// Gives the fingerprint of each schema-only group of the package, one line each (``GroupFingerprint``).
    ///
    /// - Returns: The lines, in the order of ``Group/allCases``.
    /// - Throws: The error of a schema that does not build.
    static func schemaOnlyFingerprints() throws -> [String] {
        try schemaOnlyGroups().map { group in fingerprintMark + GroupFingerprint.text(of: group) }
    }

    /// The exit test makes the groups in a new process, with no static value made yet, while the process can open
    /// no file descriptor: a file, a store or a connection needs one, so each `open` fails. It prints the
    /// fingerprint of the groups and of their endpoints. This test then makes the groups with free descriptors, and
    /// the two fingerprints must be the same: a maker that hides a failed `open` gives another group or endpoint.
    ///
    /// A known limit: the marks of `files`, `git` and `snapshots` read the `read file` operation from a `files`
    /// tool over the temporary folder (`FileContentMarks.describingTool()`), whose change journal resolves that path
    /// with `realpath(3)`. That lookup uses no descriptor and changes no group, so no test of the groups sees it.
    @Test("each schema-only group made with no free file descriptor is the group made with free descriptors")
    func theGroupsOpenNoFile() async throws {
        let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
            let lines = try FileDescriptorLimit.withNoNewDescriptor {
                try SchemaOnlyGroupTests.schemaOnlyFingerprints()
            }
            print(lines.joined(separator: "\n"))
        }
        let output = String(decoding: try #require(result).standardOutputContent, as: UTF8.self)

        #expect(
            output.split(separator: "\n").map(String.init).filter { line in line.hasPrefix(Self.fingerprintMark) }
                == (try Self.schemaOnlyFingerprints()))
    }

    // MARK: - The composer

    @Test("the composer builds the one endpoint from the schema-only groups with no session")
    func theComposerBuildsFromTheSchemaOnlyGroups() throws {
        let endpoint = try ComposedGraphQLEndpoint(groups: Self.schemaOnlyGroups(), gate: .rootRunWithNoHostRule)

        #expect(endpoint.wireGroups.map(\.name) == Group.allCases.map(\.rawValue).sorted())
    }

    @Test("a session folder field in a call with no session gives SESSION_REQUIRED")
    func aSessionFolderFieldWithNoSessionGivesSessionRequired() async throws {
        let endpoint = try ComposedGraphQLEndpoint(groups: Self.schemaOnlyGroups(), gate: .rootRunWithNoHostRule)

        let json = try await endpoint.execute(
            query: "{ files { cursor } }", variables: [:], operationName: nil, viewer: nil)

        #expect(try Self.decode(json).firstCode == ComposedGraphQLRefusal.sessionRequiredCode)
    }
}

/// A limit of the file descriptors of this process: while it holds, each `open`, socket and pipe of the process
/// fails. An exit test uses it, so that the limit holds in the process of the test only.
enum FileDescriptorLimit {
    /// The device that each held descriptor opens: it reads nothing.
    private static let nullDevice = "/dev/null"

    /// Runs `body` while the process can get no new file descriptor, and then gives back the old limit.
    ///
    /// The soft limit goes to one more than the highest open descriptor, and each free descriptor below it is taken
    /// by an open of ``nullDevice``. So each free number is held, and a file, a store or a connection that `body` opens
    /// fails.
    ///
    /// - Parameter body: The work to run.
    /// - Returns: The result of `body`.
    /// - Throws: The error of `body`, or `POSIXError` when the limit cannot be read or set.
    static func withNoNewDescriptor<Result>(_ body: () throws -> Result) throws -> Result {
        var old = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &old) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EINVAL)
        }
        var held = old
        held.rlim_cur = rlim_t(highestOpenDescriptor() + 1)
        guard setrlimit(RLIMIT_NOFILE, &held) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EINVAL)
        }
        let fillers = takeEachFreeDescriptor()
        defer {
            for descriptor in fillers {
                close(descriptor)
            }
            setrlimit(RLIMIT_NOFILE, &old)
        }
        return try body()
    }

    /// Gives the highest descriptor that the process has open.
    ///
    /// - Returns: The descriptor, or -1 when none is open.
    private static func highestOpenDescriptor() -> Int32 {
        (0..<getdtablesize()).last { descriptor in fcntl(descriptor, F_GETFD) != -1 } ?? -1
    }

    /// Opens ``nullDevice`` until the process can get no new descriptor.
    ///
    /// - Returns: The descriptors that it opened.
    private static func takeEachFreeDescriptor() -> [Int32] {
        var descriptors: [Int32] = []
        var descriptor = open(nullDevice, O_RDONLY)
        while descriptor != -1 {
            descriptors.append(descriptor)
            descriptor = open(nullDevice, O_RDONLY)
        }
        return descriptors
    }
}

/// The fingerprint of a group: each value of the group, and each value of its endpoint for a call with no session,
/// as one line of text that is the same in each process. A set and a dictionary have their elements in sorted order,
/// because their order of iteration changes from one process to the next.
enum GroupFingerprint {
    /// The label of the endpoint resolver of a group. It is a closure, so the fingerprint reads the endpoint that it
    /// gives in its place.
    private static let endpointLabel = "endpoint"

    /// Gives the fingerprint of a group.
    ///
    /// - Parameter group: The group.
    /// - Returns: The text, with no line break.
    static func text(of group: GraphQLCatalogGroup) -> String {
        let values = Mirror(reflecting: group).children.filter { child in child.label != endpointLabel }
            .map { child in "\(child.label ?? ""):\(text(ofValue: child.value))" }
        return (values + ["\(endpointLabel):\(text(ofValue: group.endpoint(nil)))"])
            .joined(separator: ";")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    /// Gives the text of one value: its type and its children, or its own description when it has no child.
    ///
    /// - Parameter value: The value.
    /// - Returns: The text.
    private static func text(ofValue value: Any) -> String {
        // A schema is a graph of objects with cycles, which a walk of its children does not end: its SDL says it.
        if let schema = value as? GraphQLSchema {
            return printSchema(schema: schema)
        }
        let mirror = Mirror(reflecting: value)
        let parts = mirror.children.map { child in "\(child.label ?? ""):\(text(ofValue: child.value))" }
        guard !parts.isEmpty else {
            return String(reflecting: value)
        }
        let isUnordered = mirror.displayStyle == .set || mirror.displayStyle == .dictionary
        return "\(mirror.subjectType)(\((isUnordered ? parts.sorted() : parts).joined(separator: ",")))"
    }
}
