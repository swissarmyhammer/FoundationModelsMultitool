import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsRouter
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the description of `runCode` at a registry swap (task `^y2z0j2t`).
///
/// The SDK makes the tool definitions of each request from the live tool, so a
/// changed description reaches the model at the next request. These tests show
/// that a staged registry changes the description that the backend of a Router
/// session reads at the next submission, and that the bundle of a swap makes
/// the description one time.
@Suite("RunCodeDescriptionSwapTests", .ownsTemporaryDirectories)
struct RunCodeDescriptionSwapTests {
    /// A registry over `tool` alone, in discovery mode.
    ///
    /// - Parameter tool: The one tool of the catalog.
    /// - Returns: The registry.
    /// - Throws: What `buildRegistry()` throws.
    private static func registry(over tool: some Tool) throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open).addTool(tool).buildRegistry()
    }

    /// The shape of a bundle that binds no `searchTools` and builds no
    /// discovery searcher.
    private static let shapeWithNoDiscovery = MultiTool.RegistryBundleShape(
        bindsSearchTools: false, discovery: .none, embedder: nil)

    @Test("a staged registry changes the description of runCode at the next submission")
    func stagedRegistryChangesTheDescriptionAtTheNextSubmission() async throws {
        let first = try Self.registry(over: CitiesTool()).directMode()
        let next = try Self.registry(over: TempTool()).directMode()
        let (tools, staging) = try first.makeSessionToolsAndStaging(selection: nil)
        let seen = MailProbePrompts()
        let step = runCodeStep { _, runCode in
            _ = seen.record(runCode.description)
            return "recorded"
        }
        // No folder: the tools of this session have no root folder.
        let stub = try await makeStubSession(
            workingDirectory: nil,
            mounting: tools, loader: StubModelLoader(container: MailProbeContainer(prompts: MailProbePrompts(), step: step)),
            standardModel: ModelRef(stringLiteral: "stub/description-\(ULID.generate())"))

        try await closing(stub.session) {
            _ = try await stub.session.respond(to: "first")
            staging.stage(next)
            _ = try await stub.session.respond(to: "second")
        }

        #expect(
            seen.all == [
                MultiTool.directDescription(declaring: first.surface),
                MultiTool.directDescription(declaring: next.surface),
            ])
    }

    @Test("the bundle of a direct-mode registry holds the direct description of its surface")
    func bundleHoldsTheDirectDescription() throws {
        let registry = try Self.registry(over: CitiesTool()).directMode()

        let bundle = MultiTool.RegistryBundle(registry: registry, shape: Self.shapeWithNoDiscovery)

        #expect(bundle.runCodeDescription == MultiTool.directDescription(declaring: registry.surface))
    }

    @Test("the bundle of a discovery-mode registry holds the discovery description")
    func bundleHoldsTheDiscoveryDescription() throws {
        let registry = try Self.registry(over: CitiesTool())

        let bundle = MultiTool.RegistryBundle(registry: registry, shape: Self.shapeWithNoDiscovery)

        #expect(bundle.runCodeDescription == MultiTool.discoveryDescription)
    }
}
