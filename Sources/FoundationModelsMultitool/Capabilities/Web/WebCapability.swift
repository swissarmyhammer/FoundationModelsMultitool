// `WebCapability` — the `web` noun, and the `web` noun tool that renders under
// it (web.md § "Mount in code mode").
//
// This type has the same shape as `FilesCapability`. It holds no logic of its
// own. It names the noun one time, and it gives the one `WebTool`, whose two
// operations `search web` and `read web` call the engines `Search` and
// `Fetch`.
//
// **The capability makes the two operations one session.** The initializer
// makes one `WebContext` and gives it to the tool. Thus the two operations
// send each request through one session and one address guard, and they
// share the page files of the session.
//
// **The capability is off by default.** A host that never calls
// `MultiTool.Builder.withWeb(configuration:sessionConfiguration:)` renders no
// `tools.web` namespace.
//
// **The initializer sends no request.** It makes the session, the page reader
// and the search chain only. Each network question is answered per call, as a
// correction in the result of the operation.

import Foundation
import FoundationModels

/// The web capability: one noun, and the `web` noun tool that searches the
/// web and reads a page.
///
/// ```swift
/// let surface = try MultiTool.Builder(mode: .open)
///     .withWeb()          // tools.web.search, tools.web.read
///     .build()
/// ```
///
/// `MultiTool.Builder.withWeb(configuration:sessionConfiguration:)` is the
/// short form of `withCapability(try WebCapability(...))`, and it takes the
/// same two arguments. Register this type directly where a host makes the
/// capability one time and gives it on.
///
/// The one tool of the capability is ``WebTool``. Its two operations render
/// as these verbs, in this order:
///
/// | Path | What it does |
/// |---|---|
/// | `tools.web.search` | Finds pages on the web, and gives one page of ranked hits. |
/// | `tools.web.read` | Downloads one page, and gives one window of its content. |
public struct WebCapability: Capability {

    /// The one namespace that each verb of this capability renders under: the
    /// first segment of `tools.web.<verb>`.
    ///
    /// The capability OWNS this noun. `MultiTool.Builder.withCapability(_:)`
    /// claims the whole `tools.web` namespace, thus a second owner of the noun
    /// fails at `buildRegistry()` and not at dispatch.
    public let noun = WebNames.noun

    /// The one tool of the capability: the `web` noun tool (``WebTool``).
    /// The registry renders one verb for each of its operations.
    public let tools: [any Tool]

    /// Makes the web capability over one session context.
    ///
    /// The initializer makes one `WebContext` from its two arguments, and it
    /// gives that context to the `web` tool. It sends no request.
    ///
    /// - Parameters:
    ///   - configuration: The search providers in the order to try, the fetch
    ///     policy, and the environment that the API keys come from. The
    ///     default, `.fromEnvironment()`, uses each keyed provider whose
    ///     variable is set, then the keyless providers.
    ///   - sessionConfiguration: The configuration of the one `URLSession` of
    ///     the capability. The default is `.ephemeral`. A test gives a
    ///     configuration whose `protocolClasses` holds a stub.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations of ``WebTool`` cannot be fused.
    public init(
        configuration: WebConfiguration = .fromEnvironment(),
        sessionConfiguration: URLSessionConfiguration = .ephemeral
    ) throws {
        try self.init(
            configuration: configuration, sessionConfiguration: sessionConfiguration,
            resolver: SystemHostResolver())
    }

    /// Makes the web capability over one session context, with the resolver
    /// of its address guard.
    ///
    /// - Parameters:
    ///   - configuration: The search providers in the order to try, the fetch
    ///     policy, and the environment that the API keys come from.
    ///   - sessionConfiguration: The configuration of the one `URLSession` of
    ///     the capability.
    ///   - resolver: The resolver of the address guard. A test gives a stub,
    ///     thus no lookup goes to the network.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations of ``WebTool`` cannot be fused.
    init(
        configuration: WebConfiguration,
        sessionConfiguration: URLSessionConfiguration,
        resolver: any HostResolver
    ) throws {
        // The one context of the session. The tool holds it, thus the two
        // operations share one session, one guard and the page files of the
        // session.
        let context = WebContext(
            configuration: configuration, sessionConfiguration: sessionConfiguration, resolver: resolver)

        self.tools = [try WebTool(context: context)]
    }
}
