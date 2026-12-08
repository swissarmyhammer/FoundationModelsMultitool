import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the exposure of an operation on each mount path of
/// `MultiTool.RegistrySource.buildRegistry()`.
///
/// The registry mounts only the model view of an `OperationDescribing` tool
/// (`modelOperationDescriptors`) as verbs. Thus a `.graphQL` operation is not
/// in `tools.*` and is not in the searchTools index, which reads
/// `registry.surface.entries`. A `.tool` operation, a `.both` operation and an
/// operation that states no exposure are in both. See Extras
/// `docs/SHARED-SURFACES.md`, "The unified namespace", part 1.
@Suite("OperationExposureMountTests")
struct OperationExposureMountTests {
    /// One mount path of an operation tool, with ``ExposureOperationTool``
    /// under the noun ``noun``.
    enum MountPath: CaseIterable, Sendable, CustomTestStringConvertible {
        /// `withOperationTool(noun:tool:)` with the fixture.
        case hostOperationTool

        /// `withCapability(_:)` with a capability that holds the fixture.
        case capability

        /// `withOperationTool(noun:tool:)` with a tool that forwards to the
        /// fixture: the path of `SessionsTool` and `MCPServersTool`.
        case forwardingOperationTool

        /// The noun that each path mounts the fixture under.
        static let noun = "items"

        var testDescription: String {
            switch self {
            case .hostOperationTool: "withOperationTool"
            case .capability: "capability"
            case .forwardingOperationTool: "forwarding tool, as SessionsTool and MCPServersTool"
            }
        }

        /// Builds a registry with `tool` on this path.
        ///
        /// - Parameter tool: The fixture to mount. The default has one
        ///   operation for each exposure.
        /// - Returns: The registry.
        /// - Throws: What `buildRegistry()` throws.
        func registry(with tool: ExposureOperationTool = ExposureOperationTool()) throws -> MultiTool.Registry {
            let builder = MultiTool.Builder(mode: .open)
            switch self {
            case .hostOperationTool:
                builder.withOperationTool(noun: Self.noun, tool: tool)
            case .capability:
                builder.withCapability(FixtureCapability(noun: Self.noun, tools: [tool]))
            case .forwardingOperationTool:
                builder.withOperationTool(noun: Self.noun, tool: ForwardingExposureTool(operationTool: tool))
            }
            return try builder.buildRegistry()
        }
    }

    // MARK: - Helpers

    /// The verb path of `op` under the noun of the mount paths: the model
    /// name of the operation in the fixture tool.
    ///
    /// - Parameter op: The op string of an operation of the fixture.
    /// - Returns: The `<noun>.<verb>` path.
    /// - Throws: When the fixture has no operation `op`.
    private static func path(of op: String) throws -> String {
        let descriptors = ExposureOperationTool.eachExposureDescriptors + ExposureOperationTool.graphQLOnlyDescriptors
        let descriptor = try #require(descriptors.first { $0.opString == op })
        return "\(MountPath.noun).\(OperationVerbTool.modelName(of: descriptor, in: ExposureOperationTool()).snippet)"
    }

    /// The entry paths of the searchTools index of `registry`, in surface order.
    ///
    /// - Parameter registry: The registry to read.
    /// - Returns: The paths.
    private static func indexPaths(of registry: MultiTool.Registry) -> [String] {
        registry.surface.entries.map(\.path)
    }

    /// One verb path for each operation of `tool`, under the name of `tool`,
    /// in descriptor order.
    ///
    /// - Parameter tool: The operation tool.
    /// - Returns: The `<name>.<verb>` paths of the full list of operations.
    private static func verbPaths(ofEachOperationOf tool: any OperationDescribing) -> [String] {
        tool.operationDescriptors.map { "\(tool.name).\(OperationVerbTool.modelName(of: $0, in: tool).snippet)" }
    }

    // MARK: - The fixture on each mount path

    @Test("a .graphQL operation is not a verb in tools.*", arguments: MountPath.allCases)
    func graphQLOperationIsNotInTools(mountPath: MountPath) throws {
        let registry = try mountPath.registry()

        #expect(registry.tools[try Self.path(of: ExposureOperationTool.graphQLOp)] == nil)
    }

    @Test("a .graphQL operation is not in the searchTools index", arguments: MountPath.allCases)
    func graphQLOperationIsNotInTheIndex(mountPath: MountPath) throws {
        let registry = try mountPath.registry()

        #expect(!Self.indexPaths(of: registry).contains(try Self.path(of: ExposureOperationTool.graphQLOp)))
    }

    @Test("a .tool operation is a verb in tools.*", arguments: MountPath.allCases)
    func toolOperationIsInTools(mountPath: MountPath) throws {
        let registry = try mountPath.registry()

        #expect(registry.tools[try Self.path(of: ExposureOperationTool.toolOp)] is OperationVerbTool)
    }

    @Test("a .tool operation is in the searchTools index", arguments: MountPath.allCases)
    func toolOperationIsInTheIndex(mountPath: MountPath) throws {
        let registry = try mountPath.registry()

        #expect(Self.indexPaths(of: registry).contains(try Self.path(of: ExposureOperationTool.toolOp)))
    }

    @Test(
        "the verbs in tools.* are the model view: .tool, .both and no stated exposure",
        arguments: MountPath.allCases)
    func toolsHoldTheModelView(mountPath: MountPath) throws {
        let registry = try mountPath.registry()

        #expect(Set(registry.tools.keys) == Set(try ExposureOperationTool.modelViewOps.map(Self.path(of:))))
    }

    @Test(
        "the searchTools index is the model view in descriptor order: .tool, .both and no stated exposure",
        arguments: MountPath.allCases)
    func indexHoldsTheModelView(mountPath: MountPath) throws {
        let registry = try mountPath.registry()

        #expect(Self.indexPaths(of: registry) == (try ExposureOperationTool.modelViewOps.map(Self.path(of:))))
    }

    // MARK: - A tool whose operations all state `.graphQL`

    /// A fixture whose operations all state `.graphQL`: its model view is empty.
    private static let graphQLOnlyTool = ExposureOperationTool(
        operationDescriptors: ExposureOperationTool.graphQLOnlyDescriptors)

    @Test("a tool whose operations all state .graphQL gives no verb in tools.*", arguments: MountPath.allCases)
    func graphQLOnlyToolGivesNoVerb(mountPath: MountPath) throws {
        let registry = try mountPath.registry(with: Self.graphQLOnlyTool)

        #expect(registry.tools.isEmpty)
    }

    @Test("a tool whose operations all state .graphQL gives no searchTools entry", arguments: MountPath.allCases)
    func graphQLOnlyToolGivesNoIndexEntry(mountPath: MountPath) throws {
        let registry = try mountPath.registry(with: Self.graphQLOnlyTool)

        #expect(Self.indexPaths(of: registry).isEmpty)
    }

    // MARK: - The tools of this package, which state no exposure yet

    @Test("withSessions(_:) mounts each operation of SessionsTool, because no operation states an exposure")
    func sessionsToolMountsEachOperation() throws {
        let tool = try SessionsTool(directory: SessionsToolFixtures.directoryWithLauncher())
        let registry = try MultiTool.Builder(mode: .open).withSessions(tool).buildRegistry()

        #expect(
            Self.indexPaths(of: registry)
                == Self.verbPaths(ofEachOperationOf: tool))
    }

    @Test("withOperationTool(noun:tool:) mounts each operation of MCPServersTool, because no operation states an exposure")
    func mcpServersToolMountsEachOperation() throws {
        let tool = try MCPServersTool(registry: MCPServerRegistry(storage: InMemoryMCPServerStorage([]))) { _ in true }
        let registry = try MultiTool.Builder(mode: .open).withOperationTool(noun: tool.name, tool: tool).buildRegistry()

        #expect(
            Self.indexPaths(of: registry)
                == Self.verbPaths(ofEachOperationOf: tool))
    }
}
