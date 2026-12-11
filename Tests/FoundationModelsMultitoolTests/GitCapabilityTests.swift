import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for `GitCapability` and for `MultiTool.Builder.withGit(root: , deniedPaths: .none)` —
/// git.md § "Proposed shape" and § "Decisions", item 8.
///
/// Three properties carry this suite, and each one is a sentence of
/// eventplan.md § "The capability contract":
///
/// 1. The capability owns ONE noun, `git`, and gives the GraphQL group `git`
///    and no tool.
/// 2. Git is OFF by default: a builder that never calls `withGit(root: , deniedPaths: .none)`
///    renders no entry under that noun, and a second registration of the noun
///    fails loudly at `buildRegistry()`.
/// 3. The capability acquires no resource that can fail at construction: a
///    root in no repository does not throw at build time.
@Suite("GitCapabilityTests", .ownsTemporaryDirectories)
struct GitCapabilityTests {

    /// The name of the temporary folder of one test. Thus a leaked folder is
    /// traceable to this suite.
    private static let testDirectoryName = "GitCapabilityTests"

    /// The one noun this capability owns.
    private static let gitNoun = "git"

    /// The first segment of every path the capability claims, with its
    /// separator.
    private static let gitPathPrefix = "\(gitNoun)."

    /// The rendered call path of the one tool the off-by-default test
    /// registers instead, which proves that test reads a surface that was
    /// really built.
    private static let unrelatedToolPath = "getWeather"

    // MARK: - The noun

    /// The capability owns the `git` noun, and holds no tool: git is a
    /// GraphQL group only.
    @Test("the capability owns the git noun and holds no tool")
    func theCapabilityOwnsTheGitNounAndHoldsNoTool() throws {
        let repository = try TemporaryGitRepository()

        let capability = GitCapability(root: repository.workDirectory, deniedPaths: .none)

        #expect(capability.noun == Self.gitNoun)
        #expect(capability.tools.isEmpty)
    }

    /// `withGit(root:deniedPaths:)` renders no verb, and gives the group
    /// `git`.
    @Test("withGit renders no verb and gives the git group")
    func withGitRendersNoVerbAndGivesTheGroup() throws {
        let repository = try TemporaryGitRepository()

        let registry = try MultiTool.Builder(mode: .open)
            .withGit(root: repository.workDirectory, deniedPaths: .none).buildRegistry()

        #expect(registry.surface.entries.isEmpty)
        #expect(registry.graphQLGroups.map(\.name) == [Self.gitNoun])
    }

    /// The capability holds the one context of its root, and that context
    /// found the repository of the root.
    @Test("the capability holds the context of its root")
    func theCapabilityHoldsTheContextOfItsRoot() throws {
        let repository = try TemporaryGitRepository()

        let capability = GitCapability(root: repository.workDirectory, deniedPaths: .none)

        #expect(capability.context.root == repository.workDirectory)
        let location = try capability.context.repository.get()
        #expect(location.workDirectory.path == resolvedPath(repository.workDirectory.path))
    }

    // MARK: - The builder short form

    /// `withGit(root: , deniedPaths: .none)` claims the whole `tools.git` namespace: a tool that
    /// another registration puts under the noun fails at `buildRegistry()`.
    @Test("withGit claims the git noun, and a second registration under it makes buildRegistry() throw")
    func withGitClaimsTheGitNoun() throws {
        let repository = try TemporaryGitRepository()

        #expect {
            try MultiTool.Builder(mode: .open)
                .withGit(root: repository.workDirectory, deniedPaths: .none)
                .register(noun: Self.gitNoun, tool: WeatherTool())
                .buildRegistry()
        } throws: { error in
            Self.isDuplicateGitNoun(error)
        }
    }

    /// A second `withGit(root:deniedPaths:)` is a second claim on the same
    /// noun, so `buildRegistry()` fails loudly, and never merges quietly.
    @Test("a second withGit registration makes buildRegistry() throw")
    func aSecondWithGitRegistrationThrows() throws {
        let repository = try TemporaryGitRepository()

        #expect {
            try MultiTool.Builder(mode: .open)
                .withGit(root: repository.workDirectory, deniedPaths: .none)
                .withGit(root: repository.workDirectory, deniedPaths: .none)
                .buildRegistry()
        } throws: { error in
            guard let builderError = error as? MultiToolBuilderError else { return false }
            return builderError.kind == .duplicateNoun && builderError.name == Self.gitNoun
        }
    }

    /// eventplan.md § "The capability contract": "The modules are opt-in ...
    /// They are off by default." A builder that never asked for the git
    /// capability renders nothing under its noun.
    @Test("a builder with no withGit renders no entry under the git noun")
    func aBuilderWithNoWithGitRendersNoGitEntry() throws {
        let surface = try MultiTool.Builder(mode: .open).addTool(WeatherTool()).build()

        // The unrelated tool proves the surface was really built, thus the two
        // expectations below read an answer rather than an empty catalog.
        #expect(surface.entries.map(\.path) == [Self.unrelatedToolPath])
        #expect(!surface.entries.contains { $0.path.hasPrefix(Self.gitPathPrefix) })
        #expect(!surface.entries.contains { $0.path == Self.gitNoun })
    }

    /// A root in no repository does not throw at build time. The fields of
    /// the group answer the error, request by request.
    @Test("a root outside any repository gives no throw at build time")
    func aRootOutsideAnyRepositoryGivesNoThrowAtBuildTime() throws {
        let outside = TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName)

        let registry = try MultiTool.Builder(mode: .open)
            .withGit(root: outside, deniedPaths: .none)
            .addTool(WeatherTool())
            .buildRegistry()

        #expect(registry.surface.entries.map(\.path) == [Self.unrelatedToolPath])
        #expect(registry.graphQLGroups.map(\.name) == [Self.gitNoun])
    }

    // MARK: - Helpers

    /// Whether `error` is the `.duplicateNoun` failure for the `git` noun.
    ///
    /// - Parameter error: The error that `buildRegistry()` threw.
    /// - Returns: `true` for that failure.
    private static func isDuplicateGitNoun(_ error: any Error) -> Bool {
        guard let builderError = error as? MultiToolBuilderError else { return false }
        return builderError.kind == .duplicateNoun && builderError.name == gitNoun
    }
}
