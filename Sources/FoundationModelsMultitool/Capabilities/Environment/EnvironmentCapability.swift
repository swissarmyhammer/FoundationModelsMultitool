// `EnvironmentCapability` — the `environment` noun, and the `environment`
// GraphQL group.
//
// The capability is built the same way as `GitCapability`. The type holds no
// logic of its own. It names the noun one time, it holds the one
// `EnvironmentContext` of the session, and it gives the group of the
// `EnvironmentGraph` endpoint over that context.
//
// **The environment is a GraphQL group only** (the user, 2026-12-08:
// "ENVIRONMENT: GraphQL only (a small group)"). The capability gives no
// tool, so the registry renders no `tools.environment.*` verb and no search
// entry. The model reads the variables, the operating system and the date
// through the tool `graphql`, in the group `environment`. The engines of the
// group (`Variables`, `OperatingSystem`, `Now`) stay in this folder.
//
// **The capability is off by default**, and nothing here makes it otherwise.
// eventplan.md § "The capability contract": "The modules are opt-in ... They
// are off by default." A host that never calls
// `MultiTool.Builder.withEnvironment()` gives no `environment` group.
//
// **The capability is read-only.** No field changes the environment of the
// process.

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The environment capability: one noun, and the `environment` GraphQL group
/// that reads the process that runs the session.
///
/// ```swift
/// let surface = try MultiTool.Builder(mode: .open)
///     .withEnvironment()        // the group `environment`
///     .build()
/// ```
///
/// `MultiTool.Builder.withEnvironment()` is the short form of
/// `withCapability(EnvironmentCapability())`. Register this type directly
/// where a host builds the capability one time and hands it on.
public struct EnvironmentCapability: Capability {

    /// The noun of the capability.
    ///
    /// The capability OWNS this noun: `MultiTool.Builder.withCapability(_:)`
    /// claims the whole `tools.environment` namespace, so a second
    /// registration under it fails loudly at `buildRegistry()` rather than
    /// quietly at dispatch. The claim holds with no verb.
    public let noun = "environment"

    /// The tools of the capability: none. The environment is a GraphQL group
    /// only.
    public let tools: [any Tool] = []

    /// The one context of the session: the inputs that each field of the
    /// group reads.
    let context: EnvironmentContext

    /// The GraphQL catalog groups of the capability: the group `environment`
    /// of the `environment` endpoint over ``context``
    /// (``EnvironmentGraph/catalogGroup``).
    public var graphQLGroups: [GraphQLCatalogGroup] {
        [EnvironmentGraph(context: context).catalogGroup]
    }

    /// Makes the environment capability over the real process: its
    /// environment variables, the facts of its host, its clock, and its time
    /// zone.
    public init() {
        self.init(context: EnvironmentContext())
    }

    /// Makes the environment capability over a context that the caller
    /// gives. A test uses this initializer to inject each input.
    ///
    /// - Parameter context: The inputs that each field of the group reads.
    init(context: EnvironmentContext) {
        self.context = context
    }
}
