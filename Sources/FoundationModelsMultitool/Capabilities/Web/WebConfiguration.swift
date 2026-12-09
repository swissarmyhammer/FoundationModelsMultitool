// `WebConfiguration` — the configuration of the web capability: the search
// providers to try, the fetch limits, and the environment that the API keys
// come from (web.md § "Providers and API keys").
//
// No string form of a type in this file shows a key value. `WebAPIKey` shows
// `WebAPIKey(<redacted>)`, and `WebConfiguration` does not show the values of
// its environment dictionary.

import Foundation

/// A search provider that the web capability can send a query to.
///
/// `WebConfiguration.providers` holds the providers in the order to try. The
/// first provider that gives results wins.
public enum WebSearchProvider: Sendable, Hashable {
    /// The Brave search results page. It needs no key.
    case braveHTML
    /// The DuckDuckGo HTML results page. It needs no key.
    case duckDuckGoHTML
    /// The Brave Search API.
    case braveAPI(WebAPIKey)
    /// The Tavily search API.
    case tavily(WebAPIKey)
    /// The Exa search API.
    case exa(WebAPIKey)
    /// The Serper search API.
    case serper(WebAPIKey)
    /// The Kagi search API.
    case kagi(WebAPIKey)
    /// A SearXNG instance that the host runs, at this base URL.
    case searxng(URL)

    /// The name of the provider, for example `braveHTML`.
    ///
    /// The name is the name of the case. It holds no key and no URL, thus a
    /// note or a correction can show it.
    public var name: String {
        switch self {
        case .braveHTML: "braveHTML"
        case .duckDuckGoHTML: "duckDuckGoHTML"
        case .braveAPI: "braveAPI"
        case .tavily: "tavily"
        case .exa: "exa"
        case .serper: "serper"
        case .kagi: "kagi"
        case .searxng: "searxng"
        }
    }
}

/// An API key of a search provider.
///
/// A `.literal` key holds the value in memory. An `.environment` key holds
/// only the name of an environment variable. The capability reads the value
/// at the time of each call, from the environment dictionary of its
/// `WebConfiguration`.
///
/// `description`, `debugDescription`, and `customMirror` show
/// `WebAPIKey(<redacted>)`. They never show the value or the variable name.
public struct WebAPIKey: Sendable, Hashable {
    /// Where the key value comes from.
    private enum Source: Sendable, Hashable {
        /// The key value itself.
        case literal(String)
        /// The name of the environment variable that holds the key value.
        case environment(String)
    }

    /// Where the key value comes from.
    private let source: Source

    /// Makes a key that holds its value in memory.
    ///
    /// - Parameter value: The key value.
    /// - Returns: The key.
    public static func literal(_ value: String) -> WebAPIKey {
        WebAPIKey(source: .literal(value))
    }

    /// Makes a key that reads its value from an environment variable at the
    /// time of each call.
    ///
    /// - Parameter name: The name of the environment variable, for example
    ///   `TAVILY_API_KEY`.
    /// - Returns: The key.
    public static func environment(_ name: String) -> WebAPIKey {
        WebAPIKey(source: .environment(name))
    }

    /// Gets the key value.
    ///
    /// An empty value is not a usable key, thus it gives `nil` the same as a
    /// missing variable. The caller then goes to the next provider.
    ///
    /// - Parameter environment: The environment dictionary that an
    ///   `.environment` key reads its variable from. A `.literal` key does not
    ///   read it.
    /// - Returns: The key value, or `nil` when the variable is not set or the
    ///   value is empty.
    public func resolve(in environment: [String: String]) -> String? {
        let value: String? =
            switch source {
            case .literal(let value): value
            case .environment(let name): environment[name]
            }
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    /// The name of the environment variable of an `.environment` key, or
    /// `nil` for a `.literal` key.
    ///
    /// The search chain names the variable in the note when the variable is
    /// not set, for example `BRAVE_SEARCH_API_KEY is not set`. The string
    /// forms of a key do not show it.
    var variableName: String? {
        switch source {
        case .literal: nil
        case .environment(let name): name
        }
    }
}

extension WebAPIKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The text that each string form of a key shows.
    private static let redactedForm = "WebAPIKey(\(KeyRedaction.placeholder))"

    /// `WebAPIKey(<redacted>)`. It never shows the key value.
    public var description: String { Self.redactedForm }

    /// `WebAPIKey(<redacted>)`. It never shows the key value.
    public var debugDescription: String { Self.redactedForm }

    /// A mirror with no children. Thus `dump` shows only
    /// `WebAPIKey(<redacted>)`, and never the key value.
    public var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}

/// The limits and the user agent of each web request.
public struct WebFetchPolicy: Sendable, Equatable {
    /// The `User-Agent` of a request that does not set its own. It names this
    /// package.
    public static let packageUserAgent =
        "FoundationModelsMultitool (+https://github.com/swissarmyhammer/FoundationModelsMultitool)"

    /// The maximum number of body bytes to read from one response, or `nil`
    /// for no limit, the default. With a limit, the fetch stops there and
    /// notes that the page is not complete.
    ///
    /// No standard and no service gives the size of a page. The decision of
    /// the user (2026-12-07) is "No limit, to a file". The body goes to a file
    /// in ``pageDirectory``, and a cancel ends the download. A body with no
    /// end fills the disk until the run is cancelled. A body that ends is also
    /// read into memory whole: for the decode and the conversion, and again
    /// for each window of its page file. A host that wants a limit sets one
    /// here.
    public var maxBytes: Int?

    /// The `User-Agent` of a request that does not set its own.
    public var userAgent: String

    /// The maximum number of redirect hops for one request. A value above
    /// ``fetchStandardRedirectLimit`` has no effect: `URLSession` itself
    /// stops a chain after 20 hops (measured by the test
    /// `WebRedirectGuardTests.sessionLimitIsMeasured`; Apple does not
    /// document it).
    public var maxRedirects: Int

    /// The folder of the page files: the body of each response, and the
    /// converted text of each page that `tools.web.fetch` reads. Each fetcher
    /// writes in its own folder in it, with a new UUID as its name.
    ///
    /// The files follow "Keep everything", as the output of the shell does.
    /// This is the decision of the user (2026-12-07). Nothing of this package
    /// removes a file of this folder. A host can count the size of the
    /// folder, and a person removes the files.
    public var pageDirectory: URL

    /// The folder of the page files when the host gives none: `.web` in the
    /// temporary folder of the user, beside the `.shell` folder of the shell
    /// capability.
    public static var defaultPageDirectory: URL {
        UserFolder.inTemporaryFolder(named: ".web")
    }

    /// The redirect limit of the Fetch standard (WHATWG), section 4.5
    /// "HTTP-redirect fetch": "If request's redirect count is 20, then return
    /// a network error." The browsers use this limit, thus a page that a
    /// browser opens is not refused here.
    public static let fetchStandardRedirectLimit = 20

    /// Makes a fetch policy.
    ///
    /// The policy has no time limit. The one time limit of a web request is
    /// the tool-level timeout of the `runCode` call that makes it.
    ///
    /// - Parameters:
    ///   - maxBytes: The maximum number of body bytes to read from one
    ///     response, or `nil`, the default, for no limit.
    ///   - userAgent: The `User-Agent` of a request that does not set its
    ///     own. The default is ``packageUserAgent``.
    ///   - maxRedirects: The maximum number of redirect hops. The default is
    ///     ``fetchStandardRedirectLimit``.
    ///   - pageDirectory: The folder of the page files. The default is
    ///     ``defaultPageDirectory``.
    public init(
        maxBytes: Int? = nil,
        userAgent: String = WebFetchPolicy.packageUserAgent,
        maxRedirects: Int = WebFetchPolicy.fetchStandardRedirectLimit,
        pageDirectory: URL = WebFetchPolicy.defaultPageDirectory
    ) {
        self.maxBytes = maxBytes
        self.userAgent = userAgent
        self.maxRedirects = maxRedirects
        self.pageDirectory = pageDirectory
    }
}

/// The configuration of the web capability.
///
/// No string form of a configuration shows a key value: the providers show
/// only their names, and the environment dictionary shows no value.
public struct WebConfiguration: Sendable {
    /// The order to try. The first provider that gives results wins.
    public var providers: [WebSearchProvider]

    /// The limits and the user agent of each request.
    public var fetch: WebFetchPolicy

    /// The environment dictionary that each `.environment` key reads at the
    /// time of a call.
    public var environment: [String: String]

    /// Makes a configuration.
    ///
    /// - Parameters:
    ///   - providers: The providers, in the order to try.
    ///   - fetch: The limits and the user agent of each request.
    ///   - environment: The environment dictionary that each `.environment`
    ///     key reads. The default is empty.
    public init(
        providers: [WebSearchProvider],
        fetch: WebFetchPolicy = WebFetchPolicy(),
        environment: [String: String] = [:]
    ) {
        self.providers = providers
        self.fetch = fetch
        self.environment = environment
    }

    /// `duckDuckGoHTML`, then `braveHTML`. Reads no environment.
    ///
    /// The free Brave page blocks a burst of requests with HTTP 429, thus
    /// DuckDuckGo comes first and Brave is the fallback.
    public static let keyless = WebConfiguration(providers: [.duckDuckGoHTML, .braveHTML])

    /// Each keyed provider whose variable is set, in table order, then the
    /// keyless providers as the last fallback.
    ///
    /// The order is `braveAPI` (`BRAVE_SEARCH_API_KEY`, else `BRAVE_API_KEY`),
    /// `tavily` (`TAVILY_API_KEY`), `exa` (`EXA_API_KEY`), `serper`
    /// (`SERPER_API_KEY`), `kagi` (`KAGI_API_KEY`), `searxng` (`SEARXNG_URL`),
    /// `duckDuckGoHTML`, `braveHTML`. An empty variable is not set.
    ///
    /// A keyed provider holds `.environment(<name>)` and not the value. Thus
    /// the capability reads the value from ``environment`` at the time of
    /// each call. `SEARXNG_URL` is a base URL, not a key. It must be an
    /// `http` or `https` URL with a host, else it adds no provider.
    ///
    /// - Parameter environment: The environment dictionary to read. The
    ///   default is the environment of the process. The configuration keeps
    ///   it as ``environment``.
    /// - Returns: The configuration.
    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> WebConfiguration {
        let keyed = keyedProviders.compactMap { $0.provider(in: environment) }
        let searxng = searxngProvider(in: environment).map { [$0] } ?? []
        return WebConfiguration(
            providers: keyed + searxng + keyless.providers, environment: environment)
    }
}

extension WebConfiguration {
    /// One row of the keyed provider table: the variables that can hold the
    /// key, and the case that holds the key.
    private struct KeyedProvider: Sendable {
        /// The environment variables that can hold the key, in the order to
        /// use. The first variable that is set wins.
        let variables: [String]

        /// Makes the provider case from its key.
        let make: @Sendable (WebAPIKey) -> WebSearchProvider

        /// Makes the provider that reads the first set variable of this row.
        ///
        /// - Parameter environment: The environment dictionary to read.
        /// - Returns: The provider, or `nil` when no variable of this row is
        ///   set.
        func provider(in environment: [String: String]) -> WebSearchProvider? {
            variables
                .map(WebAPIKey.environment)
                .first { $0.resolve(in: environment) != nil }
                .map(make)
        }
    }

    /// The keyed providers, in the order to try (web.md § "The provider
    /// list").
    private static let keyedProviders: [KeyedProvider] = [
        KeyedProvider(variables: ["BRAVE_SEARCH_API_KEY", "BRAVE_API_KEY"]) { .braveAPI($0) },
        KeyedProvider(variables: ["TAVILY_API_KEY"]) { .tavily($0) },
        KeyedProvider(variables: ["EXA_API_KEY"]) { .exa($0) },
        KeyedProvider(variables: ["SERPER_API_KEY"]) { .serper($0) },
        KeyedProvider(variables: ["KAGI_API_KEY"]) { .kagi($0) },
    ]

    /// The environment variable that holds the base URL of a SearXNG
    /// instance.
    private static let searxngVariable = "SEARXNG_URL"

    /// The URL schemes that a SearXNG base URL can have.
    private static let searxngSchemes: Set<String> = ["http", "https"]

    /// Makes the `searxng` provider from `SEARXNG_URL`.
    ///
    /// URL schemes are not case-sensitive, thus `HTTPS://` is also correct.
    ///
    /// - Parameter environment: The environment dictionary to read.
    /// - Returns: The provider, or `nil` when the variable is not set or does
    ///   not hold an `http` or `https` URL with a host.
    private static func searxngProvider(in environment: [String: String]) -> WebSearchProvider? {
        guard let value = environment[searxngVariable],
            let base = URL(string: value),
            let scheme = base.scheme?.lowercased(),
            searxngSchemes.contains(scheme),
            base.host()?.isEmpty == false
        else { return nil }
        return .searxng(base)
    }
}

extension WebConfiguration: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The provider names, in order, for example `[braveAPI, braveHTML]`.
    private var providerNames: String {
        "[" + providers.map(\.name).joined(separator: ", ") + "]"
    }

    /// The text that the string forms show in place of the environment
    /// dictionary. It holds the number of variables and no value.
    private var redactedEnvironment: String {
        "\(environment.count) variables, \(KeyRedaction.placeholder)"
    }

    /// The providers by name, the fetch policy, and the number of environment
    /// variables. It never shows a key value.
    public var description: String {
        "WebConfiguration(providers: \(providerNames), fetch: \(fetch), environment: \(redactedEnvironment))"
    }

    /// The same text as ``description``. It never shows a key value.
    public var debugDescription: String { description }

    /// A mirror that `dump` reads. It shows the provider names and not the
    /// providers, and it shows no environment value.
    public var customMirror: Mirror {
        Mirror(
            self,
            children: [
                "providers": providerNames,
                "fetch": fetch,
                "environment": redactedEnvironment,
            ],
            displayStyle: .struct)
    }
}
