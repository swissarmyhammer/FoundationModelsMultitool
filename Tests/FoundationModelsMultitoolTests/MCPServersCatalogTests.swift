// `MCPServersCatalogTests` — the `mcpServers` tool and endpoint as a noun of
// the catalog contract: the conformance check of Extras, the pages of 10, the
// search, the tags, the switch with its new connect, the connections, the
// diagnostics, and the change feed.
//
// Each case uses its own registry over an `InMemoryMCPServerStorage`. No case
// reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool

@Suite("MCPServersCatalogTests", .timeLimit(.minutes(1)))
struct MCPServersCatalogTests {
    // MARK: - Fixtures

    /// A connections port that gives fixed connections and records each new
    /// connect.
    final class RecordingConnections: MCPServerConnections {
        /// The connections of each server.
        let fixed: [String: [MCPServerConnection]]

        /// The servers of each new connect, in order.
        private let reconnects = Mutex<[String]>([])

        /// The server and the refusal of each disconnect, in order.
        private let disconnects = Mutex<[(server: String, refusal: MCPServerDisabledRefusal)]>([])

        /// Makes the port.
        ///
        /// - Parameter fixed: The connections of each server.
        init(_ fixed: [String: [MCPServerConnection]] = [:]) {
            self.fixed = fixed
        }

        /// The servers of each new connect.
        var reconnected: [String] {
            reconnects.withLock { $0 }
        }

        func connections(of server: String) async -> [MCPServerConnection] {
            fixed[server] ?? []
        }

        func changes() -> AsyncStream<String> {
            AsyncStream { $0.finish() }
        }

        func reconnect(_ server: String) async {
            reconnects.withLock { $0.append(server) }
        }

        /// The servers of each disconnect.
        var disconnected: [String] {
            disconnects.withLock { $0.map(\.server) }
        }

        /// The server that the refusal of each disconnect names.
        var refusedServers: [String] {
            disconnects.withLock { $0.map(\.refusal.server) }
        }

        /// The trash id of each trash, in order.
        private let trashes = Mutex<[String]>([])

        /// The trash id and the switch of each restore, in order.
        private let restores = Mutex<[(trashID: String, enabled: Bool)]>([])

        /// The trash id of each trash.
        var trashedIDs: [String] {
            trashes.withLock { $0 }
        }

        /// The switch of the server of each restore.
        var restoredSwitches: [Bool] {
            restores.withLock { $0.map(\.enabled) }
        }

        /// The trash id of each restore.
        var restoredIDs: [String] {
            restores.withLock { $0.map(\.trashID) }
        }

        /// Records the trash as a disconnect with its trash id.
        ///
        /// - Parameters:
        ///   - server: The name of the server.
        ///   - trashID: The trash id of the record.
        ///   - refusal: The refusal of a later call.
        func trash(_ server: String, trashID: String, refusing refusal: MCPServerDisabledRefusal) async {
            trashes.withLock { $0.append(trashID) }
            await disconnect(server, refusing: refusal)
        }

        /// Records the restore.
        ///
        /// - Parameters:
        ///   - server: The name of the server.
        ///   - trashID: The trash id of the restored record.
        ///   - enabled: The switch of the server.
        func restore(_ server: String, trashID: String, enabled: Bool) async {
            restores.withLock { $0.append((trashID, enabled)) }
        }

        /// The code of the refusal of each disconnect.
        var refusalCodes: [String] {
            disconnects.withLock { $0.map(\.refusal.code) }
        }

        /// Records the disconnect.
        ///
        /// - Parameters:
        ///   - server: The name of the server in the sessions.
        ///   - refusal: The refusal of a later call.
        func disconnect(_ server: String, refusing refusal: MCPServerDisabledRefusal) async {
            disconnects.withLock { $0.append((server, refusal)) }
        }

        /// The server name and the new entry of each edit, in order.
        private let edits = Mutex<[(server: String, entry: MCPServerEntry)]>([])

        /// The new entry of each edit.
        var editedEntries: [MCPServerEntry] {
            edits.withLock { $0.map(\.entry) }
        }

        /// The server name of each edit.
        var editedServers: [String] {
            edits.withLock { $0.map(\.server) }
        }

        /// The name of each change of the secrets, in order.
        private let secretChanges = Mutex<[String]>([])

        /// The name of each change of the secrets.
        var secretsChangedNames: [String] {
            secretChanges.withLock { $0 }
        }

        /// Records the change of the secrets.
        ///
        /// - Parameter server: The name of the servers.
        func secretsChanged(of server: String) async {
            secretChanges.withLock { $0.append(server) }
        }

        /// True: the recording port stands for a port with a maker.
        var connectsWithNewSettings: Bool {
            true
        }

        /// Records the edit.
        ///
        /// - Parameters:
        ///   - server: The name of the server in the sessions.
        ///   - entry: The server after the change.
        func edit(_ server: String, to entry: MCPServerEntry) async {
            edits.withLock { $0.append((server, entry)) }
        }
    }

    /// The session of the fixed connections.
    private static let session = ULID()

    /// A stdio server with the name `name`.
    ///
    /// - Parameter name: The name.
    /// - Returns: The server.
    private static func server(_ name: String, enabled: Bool = true) -> MCPServerEntry {
        MCPServerEntry(name: name, transport: .stdio(command: "/bin/\(name)", args: [], env: [:]), enabled: enabled)
    }

    /// One registry, its tool and its endpoint.
    private struct Setup {
        let storage: InMemoryMCPServerStorage

        let connections: RecordingConnections

        let registry: MCPServerRegistry

        let tool: MCPServersTool

        let graph: MCPServersGraph

        init(_ entries: [MCPServerEntry], connections: RecordingConnections = RecordingConnections()) throws {
            storage = InMemoryMCPServerStorage(entries)
            self.connections = connections
            registry = MCPServerRegistry(
                storage: storage, secrets: MCPSecretFixtures.RecordingSecrets(), connections: connections)
            tool = try MCPServersTool(registry: registry) { _ in true }
            graph = MCPServersGraph.endpoint(of: registry)
        }

        func call(_ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)] = []) async throws -> String {
            try await tool.call(arguments: SessionsToolFixtures.payload(op, fields))
        }

        func run(_ document: String) async throws -> GraphQLReply {
            try await GraphQLReply.run(document, on: graph)
        }
    }

    // MARK: - The contract

    @Test("the group and the tool conform to the group check")
    func theGroupAndTheToolConform() async throws {
        let setup = try Setup([Self.server("github")])
        let group = try #require(setup.tool.graphQLGroups.first)

        let problems = await GraphQLCatalogGroupConformance.problems(
            group: group, tool: setup.tool, noun: MCPServerNames.server, columns: MCPServersGraph.catalogColumns)

        #expect(problems.withoutMarkProblems == [])
    }

    @Test("the group states the package that gives it, so the group check gives no owner line")
    func theGroupStatesItsOwner() throws {
        let setup = try Setup([Self.server("github")])
        let group = try #require(setup.tool.graphQLGroups.first)

        let lines = GraphQLCatalogGroupConformance.diagnostics(
            group: group, tool: setup.tool, noun: MCPServerNames.server)

        #expect(lines.filter { $0.hasPrefix("The group \(group.name) states no owner.") } == [])
    }

    // MARK: - Pages

    @Test("a list gives pages of 10 with a cursor, in the tool and in the endpoint")
    func aListGivesPagesOfTen() async throws {
        let names = (1...12).map { String(format: "s%02d", $0) }
        let setup = try Setup(names.map { Self.server($0) })

        let first = try await setup.run("{ mcpServers { items { id } nextCursor } }").object("mcpServers")
        let cursor = try #require(first["nextCursor"] as? String)
        let second = try await setup.run("{ mcpServers(after: \"\(cursor)\") { items { id } nextCursor } }")
            .object("mcpServers")
        let tool = try await setup.call("list mcp servers", [("cursor", cursor)])

        #expect((first["items"] as? [[String: Any]])?.count == ListPaging.defaultSize)
        #expect((second["items"] as? [[String: Any]])?.compactMap { $0["id"] as? String } == ["s11", "s12"])
        #expect(second["nextCursor"] is NSNull)
        #expect(tool.hasPrefix("- s11"), "tool: \(tool)")
    }

    @Test("a cursor that names no server is INVALID_CURSOR, in the tool and in the endpoint")
    func anUnknownCursorIsInvalid() async throws {
        let setup = try Setup([Self.server("github")])

        let reply = try await setup.run("{ mcpServers(after: \"gone\") { nextCursor } }")
        let tool = try await setup.call("list mcp servers", [("cursor", "gone")])

        #expect(reply.codes == ["INVALID_CURSOR"])
        #expect(tool.hasPrefix("INVALID_CURSOR: "), "tool: \(tool)")
    }

    // MARK: - The filter of the list

    /// The servers of a filter case: two with the tag `work`, and one with no tag.
    private static let taggedServers = [
        MCPServerEntry(name: "github", transport: .stdio(command: "/bin/github", args: [], env: [:]), tags: ["work"]),
        Self.server("linear"),
        MCPServerEntry(name: "gitlab", transport: .stdio(command: "/bin/gitlab", args: [], env: [:]), tags: ["work"]),
    ]

    /// The filter that the servers with the tag `work` match.
    private static let workFilter = "#work"

    /// A filter that no server matches.
    private static let absentFilter = "#absent"

    /// The size of a page that holds one server.
    private static let onePage = 1

    /// A page size below 1.
    private static let noPage = 0

    /// The ids of the items of a page of `mcpServers`.
    ///
    /// - Parameter reply: The reply.
    /// - Returns: The ids.
    /// - Throws: An error when the reply has no `mcpServers`.
    private static func ids(of reply: GraphQLReply) throws -> [String]? {
        (try reply.object("mcpServers")["items"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
    }

    @Test("a filter gives only the servers that match it, the same in the tool and in the endpoint")
    func aFilterGivesTheMatchingServers() async throws {
        let setup = try Setup(Self.taggedServers)

        let reply = try await setup.run(#"{ mcpServers(filter: "\#(Self.workFilter)") { items { id } nextCursor } }"#)
        let tool = try await setup.call("list mcp servers", [("filter", Self.workFilter)])

        let ids = try #require(try Self.ids(of: reply))
        let toolIDs = tool.split(separator: "\n").compactMap { line in
            line.split(separator: " ").dropFirst().first.map(String.init)
        }
        #expect(ids == ["github", "gitlab"])
        #expect(toolIDs == ids)
    }

    @Test("a filter that no server matches gives an empty page, in the tool and in the endpoint")
    func aFilterThatMatchesNoServerGivesAnEmptyPage() async throws {
        let setup = try Setup(Self.taggedServers)

        let reply = try await setup.run(
            #"{ mcpServers(filter: "\#(Self.absentFilter)") { items { id } nextCursor } }"#)
        let tool = try await setup.call("list mcp servers", [("filter", Self.absentFilter)])

        #expect(try Self.ids(of: reply) == [])
        #expect(try reply.object("mcpServers")["nextCursor"] is NSNull)
        #expect(tool == MCPServersToolText.noMatch(filter: Self.absentFilter))
    }

    /// A filter on a metadata key that no server has.
    private static let absentKeyFilter = "absentkey:value"

    /// The key of ``absentKeyFilter``.
    private static let absentKey = "absentkey"

    @Test("a filter on a key that no server has gives the key in unknownKeys of the page")
    func aFilterOnAnAbsentKeyGivesTheKey() async throws {
        let setup = try Setup(Self.taggedServers)

        let reply = try await setup.run(#"{ mcpServers(filter: "\#(Self.absentKeyFilter)") { unknownKeys } }"#)

        #expect(try reply.object("mcpServers")["unknownKeys"] as? [String] == [Self.absentKey])
    }

    @Test("a filter that does not parse is INVALID_QUERY, in the tool and in the endpoint")
    func aFilterThatDoesNotParseIsInvalidQuery() async throws {
        let setup = try Setup(Self.taggedServers)

        let reply = try await setup.run(#"{ mcpServers(filter: "(") { nextCursor } }"#)
        let tool = try await setup.call("list mcp servers", [("filter", "(")])

        #expect(reply.codes == [SearchQueryError.code])
        #expect(tool.hasPrefix("\(SearchQueryError.code): "), "tool: \(tool)")
    }

    @Test("a cursor of the list with no filter is INVALID_CURSOR with a filter, in the tool and the endpoint")
    func aCursorOfAnotherFilterIsInvalid() async throws {
        let setup = try Setup(Self.taggedServers)
        let first = try await setup.run("{ mcpServers(first: 1) { nextCursor } }").object("mcpServers")
        let cursor = try #require(first["nextCursor"] as? String)

        let reply = try await setup.run(
            #"{ mcpServers(after: "\#(cursor)", filter: "\#(Self.workFilter)") { nextCursor } }"#)
        let tool = try await setup.call("list mcp servers", [("cursor", cursor), ("filter", Self.workFilter)])

        #expect(reply.codes == [PageError.invalidCursor.code])
        #expect(tool.hasPrefix("\(PageError.invalidCursor.code): "), "tool: \(tool)")
    }

    @Test("the next-page line of a filtered list names the filter and the cursor of the endpoint")
    func theNextPageLineNamesTheFilter() async throws {
        let setup = try Setup(Self.taggedServers)
        let first = try await setup.run(
            #"{ mcpServers(first: \#(Self.onePage), filter: "\#(Self.workFilter)") { nextCursor } }"#)
        let cursor = try #require(try first.object("mcpServers")["nextCursor"] as? String)

        let tool = try await setup.call("list mcp servers", [("limit", Self.onePage), ("filter", Self.workFilter)])

        let line = MCPServersToolText.nextPage(op: ListMCPServers.opString, cursor: cursor, filter: Self.workFilter)
        #expect(tool.hasSuffix(line), "tool: \(tool)")
    }

    @Test("the second page of a filtered list gives the same servers in the tool and in the endpoint")
    func theSecondPageOfAFilteredList() async throws {
        let setup = try Setup(Self.taggedServers)
        let first = try await setup.run(
            #"{ mcpServers(first: \#(Self.onePage), filter: "\#(Self.workFilter)") { nextCursor } }"#)
        let cursor = try #require(try first.object("mcpServers")["nextCursor"] as? String)

        let arguments = #"first: \#(Self.onePage), after: "\#(cursor)", filter: "\#(Self.workFilter)""#
        let reply = try await setup.run("{ mcpServers(\(arguments)) { items { id } nextCursor } }")
        let tool = try await setup.call(
            "list mcp servers", [("limit", Self.onePage), ("cursor", cursor), ("filter", Self.workFilter)])

        #expect(try Self.ids(of: reply) == ["gitlab"])
        #expect(tool.hasPrefix("- gitlab "), "tool: \(tool)")
    }

    @Test("a list with a limit below 1 is INVALID_PAGE_SIZE in the tool")
    func aListLimitBelowOneIsInvalid() async throws {
        let setup = try Setup(Self.taggedServers)

        let tool = try await setup.call("list mcp servers", [("limit", Self.noPage)])

        #expect(tool.hasPrefix("\(PageError.pageSizeBelowOne.code): "), "tool: \(tool)")
    }

    @Test("a search with a query that does not parse is INVALID_QUERY, in the tool and in the endpoint")
    func aSearchQueryThatDoesNotParseIsInvalid() async throws {
        let setup = try Setup(Self.taggedServers)

        let reply = try await setup.run(#"{ searchMCPServers(query: "(") { nextCursor } }"#)
        let tool = try await setup.call("search mcp servers", [("query", "(")])

        #expect(reply.codes == [SearchQueryError.code])
        #expect(tool.hasPrefix("\(SearchQueryError.code): "), "tool: \(tool)")
    }

    @Test("a search with a limit below 1 is INVALID_PAGE_SIZE, in the tool and in the endpoint")
    func aSearchLimitBelowOneIsInvalid() async throws {
        let setup = try Setup(Self.taggedServers)

        let reply = try await setup.run(
            #"{ searchMCPServers(query: "github", first: \#(Self.noPage)) { nextCursor } }"#)
        let tool = try await setup.call("search mcp servers", [("query", "github"), ("limit", Self.noPage)])

        #expect(reply.codes == [PageError.pageSizeBelowOne.code])
        #expect(tool.hasPrefix("\(PageError.pageSizeBelowOne.code): "), "tool: \(tool)")
    }

    @Test("the pages of mcpServers conform, and a cursor of one filter opens no list of another filter")
    func thePagesConform() async throws {
        let names = (1...GraphQLPageConformance.itemCount).map { String(format: "s%02d", $0) }
        let setup = try Setup(names.map { Self.server($0) })

        let problems = await GraphQLPageConformance.problems(
            ofList: "mcpServers", on: setup.graph, otherValues: ["filter": #""\#(Self.workFilter)""#],
            otherLists: ["searchMCPServers": #"query: "s01""#])

        #expect(problems == [])
    }

    @Test("a search finds a server by its name, with find as the verb too")
    func aSearchFindsAServer() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])

        let reply = try await setup.run("{ searchMCPServers(query: \"linear\") { items { item { id } } } }")
        let tool = try await setup.call("find mcp servers", [("query", "linear")])

        let items = try reply.object("searchMCPServers")["items"] as? [[String: Any]]
        #expect(items?.compactMap { ($0["item"] as? [String: Any])?["id"] as? String } == ["linear"])
        #expect(tool.hasPrefix("- linear"), "tool: \(tool)")
    }

    /// A query that each server matches: the word of the command of each test server.
    private static let everyServerQuery = "bin"

    /// The ids of the items of a page of `searchMCPServers`.
    ///
    /// - Parameter reply: The reply.
    /// - Returns: The ids.
    /// - Throws: An error when the reply has no `searchMCPServers`.
    private static func searchIDs(of reply: GraphQLReply) throws -> [String]? {
        (try reply.object("searchMCPServers")["items"] as? [[String: Any]])?
            .compactMap { ($0["item"] as? [String: Any])?["id"] as? String }
    }

    @Test("a search with a filter gives only its servers, with total and rows, in the tool and the endpoint")
    func aSearchWithAFilter() async throws {
        let setup = try Setup(Self.taggedServers)

        let reply = try await setup.run(
            #"{ searchMCPServers(query: "\#(Self.everyServerQuery)", filter: "\#(Self.workFilter)") "#
                + "{ items { item { id } } total rows { id noun title } } }")
        let tool = try await setup.call(
            "search mcp servers", [("query", Self.everyServerQuery), ("filter", Self.workFilter)])

        let ids = try #require(try Self.searchIDs(of: reply))
        #expect(Set(ids) == ["github", "gitlab"])
        let page = try reply.object("searchMCPServers")
        #expect(page["total"] as? Int == 2)
        let rows = try #require(page["rows"] as? [[String: Any]])
        #expect(rows.compactMap { $0["id"] as? String } == ids)
        #expect(rows.allSatisfy { $0["noun"] as? String == "mcp server" })
        #expect(tool.contains("- github") && tool.contains("- gitlab") && !tool.contains("- linear"), "tool: \(tool)")
    }

    /// A production change that fails this test: the searcher has no `nouns:`,
    /// so a search of the Trash gives an empty page with no reason. The Trash
    /// term is in the query or in the filter.
    @Test(
        "a search that asks for the Trash gives the Trash corrective of Extras, in the tool and the endpoint",
        arguments: [
            (query: "is:trashed", filter: nil), (query: "trashed:true", filter: nil),
            (query: MCPServersCatalogTests.everyServerQuery, filter: "is:trashed"),
            (query: MCPServersCatalogTests.everyServerQuery, filter: "trashed:true"),
        ] as [(query: String, filter: String?)])
    func aSearchOfTheTrashGivesTheCorrective(query: String, filter: String?) async throws {
        let setup = try Setup(Self.taggedServers)
        let corrective = Trash.searchCorrective(nouns: ListMCPServers.noun)
        let filterArgument = filter.map { #", filter: "\#($0)""# } ?? ""

        let reply = try await setup.run(
            #"{ searchMCPServers(query: "\#(query)"\#(filterArgument)) { nextCursor } }"#)
        var fields: [(String, any ConvertibleToGeneratedContent)] = [("query", query)]
        if let filter { fields.append(("filter", filter)) }
        let tool = try await setup.call("search mcp servers", fields)

        #expect(reply.codes == [SearchQueryError.code])
        #expect(reply.messages.contains(corrective), "messages: \(reply.messages)")
        #expect(tool == "\(SearchQueryError.code): \(corrective)", "tool: \(tool)")
    }

    @Test("a search with a filter that does not parse is INVALID_QUERY, in the tool and in the endpoint")
    func aSearchFilterThatDoesNotParseIsInvalid() async throws {
        let setup = try Setup(Self.taggedServers)

        let reply = try await setup.run(
            #"{ searchMCPServers(query: "\#(Self.everyServerQuery)", filter: "(") { nextCursor } }"#)
        let tool = try await setup.call(
            "search mcp servers", [("query", Self.everyServerQuery), ("filter", "(")])

        #expect(reply.codes == [SearchQueryError.code])
        #expect(tool.hasPrefix("\(SearchQueryError.code): "), "tool: \(tool)")
    }

    @Test("a cursor of a filtered search opens no search with another filter, and the next page names the filter")
    func aSearchCursorOfAnotherFilterIsInvalid() async throws {
        let setup = try Setup(Self.taggedServers)
        let first = try await setup.run(
            #"{ searchMCPServers(query: "\#(Self.everyServerQuery)", filter: "\#(Self.workFilter)", "#
                + #"first: \#(Self.onePage)) { nextCursor } }"#)
        let cursor = try #require(try first.object("searchMCPServers")["nextCursor"] as? String)

        let other = try await setup.run(
            #"{ searchMCPServers(query: "\#(Self.everyServerQuery)", after: "\#(cursor)") { nextCursor } }"#)
        let tool = try await setup.call(
            "search mcp servers",
            [("query", Self.everyServerQuery), ("filter", Self.workFilter), ("limit", Self.onePage)])

        #expect(other.codes == [PageError.invalidCursor.code])
        #expect(tool.contains("filter \"\(Self.workFilter)\" and the cursor "), "tool: \(tool)")
    }

    @Test("a server added between two pages: a new search finds it, and the next page repeats no server")
    func aServerAddedBetweenTwoPages() async throws {
        let setup = try Setup(["s1", "s2", "s3"].map { Self.server($0) })
        let firstQuery =
            #"{ searchMCPServers(query: "\#(Self.everyServerQuery)", first: \#(Self.onePage)) "#
            + "{ items { item { id } } nextCursor } }"
        let first = try await setup.run(firstQuery)
        var seen = try #require(try Self.searchIDs(of: first))
        var cursor = try first.object("searchMCPServers")["nextCursor"] as? String

        _ = try await setup.registry.add(Self.server("s4"))
        while let after = cursor {
            let next = try await setup.run(
                #"{ searchMCPServers(query: "\#(Self.everyServerQuery)", first: \#(Self.onePage), "#
                    + #"after: "\#(after)") { items { item { id } } nextCursor } }"#)
            seen += try #require(try Self.searchIDs(of: next))
            cursor = try next.object("searchMCPServers")["nextCursor"] as? String
        }
        let fresh = try await setup.run(
            #"{ searchMCPServers(query: "\#(Self.everyServerQuery)") { items { item { id } } } }"#)

        #expect(seen.count == Set(seen).count, "a repeat: \(seen)")
        #expect(Set(["s1", "s2", "s3", "s4"]).isSubset(of: Set(seen)), "the new server is on a later page: \(seen)")
        #expect(try Self.searchIDs(of: fresh)?.contains("s4") == true)
    }

    // MARK: - Tags

    @Test("tag adds tags, and untag removes only the tags that it names")
    func tagAndUntag() async throws {
        let setup = try Setup([Self.server("github")])

        _ = try await setup.call("tag mcp server", [("id", "github"), ("tags", ["work", "git"])])
        let answer = try await setup.call("untag mcp server", [("id", "github"), ("tags", ["git", "absent"])])

        #expect(answer == "MCP server github has the tags: work.")
        #expect(try await setup.storage.loadServers().first?.tags == ["work"])
    }

    @Test("a tag that the server has in another case or with other separators stays one tag")
    func aTagComparesByItsKey() async throws {
        let setup = try Setup([MCPServerEntry(
            name: "github", transport: .stdio(command: "/bin/github", args: [], env: [:]), tags: ["bug-fix"])])

        let answer = try await setup.call("tag mcp server", [("id", "github"), ("tags", ["Bug Fix"])])

        #expect(answer == "MCP server github has the tags: bug-fix.")
    }

    @Test("untag removes a tag that the call names in another case")
    func untagComparesByTheKey() async throws {
        let setup = try Setup([MCPServerEntry(
            name: "github", transport: .stdio(command: "/bin/github", args: [], env: [:]), tags: ["work"])])

        let answer = try await setup.call("untag mcp server", [("id", "github"), ("tags", ["WORK"])])

        #expect(answer == "MCP server github has no tags.")
    }

    // MARK: - The switch and the connections

    @Test("enabled true on a server that is on writes nothing and starts a new connect, in each form")
    func enabledTrueOnAServerThatIsOnReconnects() async throws {
        let setup = try Setup([Self.server("github")])
        let changes = setup.registry.changes()
        var iterator = changes.makeAsyncIterator()

        _ = try await setup.call("enable mcp server", [("id", "github")])
        _ = try await setup.call("edit mcp server", [("id", "github"), ("enabled", true)])
        _ = try await setup.run("mutation { updateMCPServer(input: {id: \"github\", enabled: true}) { id } }")
        _ = try await setup.call("disable mcp server", [("id", "github")])

        #expect(setup.connections.reconnected == ["github", "github", "github"])
        #expect(await iterator.next()?.entry.enabled == false)
    }

    @Test("enabled false disconnects the server, in each form")
    func enabledFalseDisconnects() async throws {
        let setup = try Setup([Self.server("github")])

        _ = try await setup.call("disable mcp server", [("id", "github")])
        _ = try await setup.call("edit mcp server", [("id", "github"), ("enabled", false)])
        _ = try await setup.run("mutation { updateMCPServer(input: {id: \"github\", enabled: false}) { id } }")

        #expect(setup.connections.disconnected == ["github", "github", "github"])
    }

    @Test("a rename that turns a server off disconnects the old name, and the refusal names the new one")
    func aRenameThatTurnsOffNamesBoth() async throws {
        let setup = try Setup([Self.server("github")])

        _ = try await setup.call("edit mcp server", [("id", "github"), ("newName", "gh"), ("enabled", false)])

        #expect([setup.connections.disconnected, setup.connections.refusedServers] == [["github"], ["gh"]])
    }

    @Test("enabled true on a server that is off starts a new connect")
    func enabledTrueOnAServerThatIsOffReconnects() async throws {
        let setup = try Setup([Self.server("github", enabled: false)])

        _ = try await setup.call("enable mcp server", [("id", "github")])

        #expect(setup.connections.reconnected == ["github"])
    }

    @Test("show and the endpoint give the connections of a server, with the reason of a fault")
    func theConnectionsShow() async throws {
        let connections = RecordingConnections([
            "github": [MCPServerConnection(sessionID: Self.session, state: .faulted("the program ended"))]
        ])
        let setup = try Setup([Self.server("github")], connections: connections)

        let shown = try await setup.call("show mcp server", [("id", "github")])
        let reply = try await setup.run("{ mcpServer(id: \"github\") { connections { sessionId state reason } } }")

        let rows = try reply.object("mcpServer")["connections"] as? [[String: Any]]
        #expect(shown.contains("session \(Self.session.ulidString): faulted: the program ended"), "shown: \(shown)")
        #expect(rows?.first?["state"] as? String == "FAULTED")
        #expect(rows?.first?["reason"] as? String == "the program ended")
    }

    // MARK: - Diagnostics

    @Test("a stored server that breaks a rule is a diagnostic, in the tool and in the endpoint")
    func aBrokenServerIsADiagnostic() async throws {
        let broken = MCPServerEntry(name: "local", transport: .stdio(command: "npx", args: [], env: [:]))
        let setup = try Setup([broken])

        let reply = try await setup.run("{ diagnostics { items { code severity id } nextCursor } }")
        let tool = try await setup.call("list diagnostics")

        let items = try #require(try reply.object("diagnostics")["items"] as? [[String: Any]])
        #expect(items.first?["code"] as? String == "RELATIVE_COMMAND")
        #expect(tool.contains("local ERROR RELATIVE_COMMAND"), "tool: \(tool)")
    }

    // MARK: - Changes

    @Test("a change names the ids to read again, and a rename removes the old id")
    func aChangeNamesTheIDs() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        var responses = try await setup.graph.subscribe(
            query: "subscription($after: String) { changes(after: $after) { added changed removed } }",
            variables: ["after": .string(cursor)], operationName: nil, viewer: nil
        ).makeAsyncIterator()

        _ = try await setup.run("mutation { updateMCPServer(input: {id: \"github\", newName: \"gh\"}) { id } }")
        _ = try await setup.run("mutation { trashMCPServer(input: {id: \"linear\"}) { id } }")
        var changes: [[String: Any]] = []
        for _ in 0..<2 {
            changes.append(try GraphQLReply(json: try #require(try await responses.next())).object("changes"))
        }

        #expect(changes.map { $0["changed"] as? [String] } == [["gh"], []])
        #expect(changes.map { $0["removed"] as? [String] } == [["github"], ["linear"]])
    }

    // MARK: - The skill

    @Test("the built-in skill mcp-servers names each operation of the tool")
    func theSkillNamesEachOperation() throws {
        let setup = try Setup([])
        let file = BuiltinSkills.directory.appendingPathComponent("mcp-servers/SKILL.md")

        let text = try String(contentsOf: file, encoding: .utf8)

        let missing = setup.tool.operationDescriptors.map(\.opString).filter { !text.contains("\"\($0)\"") }
        #expect(missing == [])
    }

    // MARK: - Names

    @Test("name is an alias of the key in the tool")
    func theOldNamesWork() async throws {
        let setup = try Setup([Self.server("github")])

        let shown = try await setup.call("show mcp server", [("name", "github")])

        #expect(shown.hasPrefix("- github"), "shown: \(shown)")
    }

    @Test("the secret names of the tool have no alias, so a name never looks like a value of the endpoint")
    func theSecretNamesHaveNoAlias() throws {
        let setup = try Setup([])

        let aliases = setup.tool.operationDescriptors.flatMap(\.parameters)
            .filter { ["secretHeaderNames", "secretEnvNames"].contains($0.name) }
            .flatMap(\.aliases)

        #expect(aliases == [])
    }

    // MARK: - The review of 2026-12-07

    @Test("show mcp servers with no id gives the first page of the list")
    func showWithNoIDGivesTheList() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])

        let shown = try await setup.call("show mcp servers")
        let listed = try await setup.call("list mcp servers")

        #expect(shown == listed)
    }

    @Test("show mcp server has a required id, so the shared tool code runs the list for a show with no id")
    func showHasARequiredID() throws {
        let setup = try Setup([])
        let show = try #require(setup.tool.operationDescriptors.first { $0.opString == ShowMCPServer.opString })

        #expect(show.parameters.first { $0.name == "id" }?.required == true)
    }

    @Test("a wrong cursor gives INVALID_CURSOR also when no server exists, in the tool and in the endpoint")
    func aWrongCursorOfAnEmptyList() async throws {
        let setup = try Setup([])

        let tool = try await setup.call("list mcp servers", [("cursor", "gone")])
        let reply = try await setup.run(#"{ mcpServers(after: "gone") { nextCursor } }"#)

        #expect(tool.hasPrefix(PageError.invalidCursor.code), "tool: \(tool)")
        #expect(reply.codes == [PageError.invalidCursor.code])
    }

    @Test("the texts of the switch say that an enable applies to later sessions, and a disable disconnects now")
    func theTextsOfTheSwitchSayWhatTheyApplyTo() throws {
        let setup = try Setup([])
        let ops: Set = ["add mcp server", "edit mcp server", "enable mcp server", "disable mcp server"]
        let operations = setup.tool.operationDescriptors.filter { ops.contains($0.opString) }
        let texts = operations.flatMap { operation in
            [operation.description] + operation.parameters.filter { $0.name == "enabled" }.map(\.description)
        }
        let trash = try #require(setup.tool.operationDescriptors.first { $0.opString == "trash mcp server" })

        #expect(operations.count == ops.count)
        for text in texts {
            #expect(!text.contains("in each session") && !text.contains("and connect"), "text: \(text)")
        }
        let edit = try #require(operations.first { $0.opString == "edit mcp server" })
        let editedEnabled = try #require(edit.parameters.first { $0.name == "enabled" }).description
        #expect(editedEnabled.contains("start after the change"), "text: \(editedEnabled)")
        #expect(editedEnabled.contains("disconnects it from each session that runs now"), "text: \(editedEnabled)")
        #expect(trash.description.contains("each session that runs now disconnects the server at once."))
    }

    @Test("edit mcp server and updateMCPServer add and remove only the named tags")
    func anEditAddsAndRemovesTags() async throws {
        let setup = try Setup([MCPServerEntry(
            name: "github", transport: .stdio(command: "/bin/github", args: [], env: [:]), tags: ["old", "kept"])])

        _ = try await setup.call("edit mcp server", [("id", "github"), ("addTags", ["new"]), ("removeTags", ["old"])])
        let afterTool = try await setup.registry.server(named: "github")?.tags
        let reply = try await setup.run(
            #"mutation { updateMCPServer(input: {id: "github", removeTags: ["kept"]}) { tags } }"#)

        #expect(afterTool == ["kept", "new"])
        #expect(try reply.object("updateMCPServer")["tags"] as? [String] == ["new"])
    }

    @Test("a tag in addTags and in removeTags is INVALID_TAGS, and nothing changes")
    func aTagInBothListsIsRefused() async throws {
        let setup = try Setup([MCPServerEntry(
            name: "github", transport: .stdio(command: "/bin/github", args: [], env: [:]), tags: ["kept"])])

        let tool = try await setup.call(
            "edit mcp server", [("id", "github"), ("addTags", ["x"]), ("removeTags", ["x"])])
        let reply = try await setup.run(
            #"mutation { updateMCPServer(input: {id: "github", addTags: ["x"], removeTags: ["x"]}) { tags } }"#)

        let refusal = TagEditError.inBothLists(tag: "x")
        #expect(tool == "\(refusal.code): \(refusal.correction ?? refusal.message)", "tool: \(tool)")
        #expect(reply.codes == [CatalogTags.Code.invalidTags])
        #expect(try await setup.registry.server(named: "github")?.tags == ["kept"])
    }

    /// A storage with one entry that does not decode.
    private struct UndecodableStorage: MCPServerStorage {
        /// The servers that decode.
        let servers: [MCPServerEntry]

        func loadServers() async throws -> [MCPServerEntry] {
            servers
        }

        func saveServers(_ servers: [MCPServerEntry]) async throws {}

        func undecodableEntries() async throws -> [String] {
            ["entry 2 of tools.mcp has no transport"]
        }
    }

    @Test("an entry that does not decode is DECODE_FAILURE, and a stdio server with no programs is STDIO_UNAVAILABLE")
    func theStorageAndTheModeGiveDiagnostics() async throws {
        let registry = MCPServerRegistry(
            storage: UndecodableStorage(servers: [Self.server("local")]), canRunPrograms: false)

        let diagnostics = try await registry.diagnostics()

        #expect(diagnostics.map(\.code) == ["DECODE_FAILURE", "STDIO_UNAVAILABLE"])
        #expect(diagnostics.first?.message.contains("entry 2 of tools.mcp") == true)
        #expect(diagnostics.last?.id?.text == "local")
    }

    /// A storage whose first save waits until the test opens its gate, and
    /// that records the order of its loads and saves.
    private final class GatedStorage: MCPServerStorage {
        /// The servers.
        private let inner: InMemoryMCPServerStorage

        /// The steps, in order: `load` and `save`.
        private let steps = Mutex<[String]>([])

        /// The wait of the first save, and whether it started.
        private let gate = Mutex<(started: Bool, waiter: CheckedContinuation<Void, Never>?)>((false, nil))

        /// The signal that the first save waits at the gate.
        private let (firstSave, firstSaveSignal) = AsyncStream<Void>.makeStream()

        /// Makes the storage.
        ///
        /// - Parameter servers: The first servers.
        init(_ servers: [MCPServerEntry]) {
            inner = InMemoryMCPServerStorage(servers)
        }

        /// The steps, in order.
        var order: [String] {
            steps.withLock { $0 }
        }

        func loadServers() async throws -> [MCPServerEntry] {
            steps.withLock { $0.append("load") }
            return try await inner.loadServers()
        }

        func saveServers(_ servers: [MCPServerEntry]) async throws {
            let isFirst = gate.withLock { state in
                defer { state.started = true }
                return !state.started
            }
            if isFirst {
                await withCheckedContinuation { continuation in
                    gate.withLock { $0.waiter = continuation }
                    firstSaveSignal.yield()
                }
            }
            steps.withLock { $0.append("save") }
            try await inner.saveServers(servers)
        }

        /// Waits until the first save waits at the gate.
        func waitForTheFirstSave() async {
            var signals = firstSave.makeAsyncIterator()
            _ = await signals.next()
        }

        /// Opens the gate of the first save.
        func open() {
            gate.withLock { $0.waiter }?.resume()
        }
    }

    @Test("two tags at the same time keep the two tags: the second change waits for the first")
    func twoTagsAtTheSameTimeKeepBothTags() async throws {
        let storage = GatedStorage([Self.server("github")])
        let registry = MCPServerRegistry(storage: storage)

        let first = Task { try await registry.tag(["x"], named: "github") }
        await storage.waitForTheFirstSave()
        let second = Task { try await registry.tag(["y"], named: "github") }
        // The second tag is now at the registry. With no chain, it loads the list here, before the first save.
        await Task.yield()
        storage.open()
        _ = try await (first.value, second.value)
        let order = storage.order

        #expect(order == ["load", "save", "load", "save"])
        #expect(try await registry.server(named: "github")?.tags == ["x", "y"])
    }

    // MARK: - The pages of the tool: a given count, a new server and the budget

    /// One list of the tool: `list mcp servers`, `search mcp servers`.
    enum ToolList: CaseIterable, Sendable, CustomTestStringConvertible {
        /// `list mcp servers`.
        case list

        /// `search mcp servers`.
        case search

        /// The op string.
        var op: String {
            self == .list ? "list mcp servers" : "search mcp servers"
        }

        /// The fields of the first call.
        var fields: [(String, any ConvertibleToGeneratedContent)] {
            self == .list ? [] : [("query", MCPServersCatalogTests.everyServerQuery)]
        }

        /// The name of the case.
        var testDescription: String {
            op
        }
    }

    /// The size of the small pages of the cursor cases.
    private static let smallPage = 3

    /// The servers of the cases of the pages of the tool: more than one page.
    private static let pagedServers = (1...12).map { String(format: "s%02d", $0) }

    /// The ids of the servers in an answer of a list of the tool, in order.
    ///
    /// - Parameter answer: The answer.
    /// - Returns: The ids.
    private static func ids(in answer: String) -> [String] {
        answer.matches(of: #/(?m)^- (\S+)/#).map { String($0.output.1) }
    }

    /// The cursor that an answer of a list of the tool names for the next call.
    ///
    /// - Parameter answer: The answer.
    /// - Returns: The cursor, or `nil` when the answer names none.
    private static func cursor(in answer: String) -> String? {
        answer.firstMatch(of: #/(?m)the cursor (\S+)\.$/#).map { String($0.output.1) }
    }

    @Test("a limit gives that many servers, and the cursor gives the next ones", arguments: ToolList.allCases)
    func aLimitGivesThatCountAndTheCursorTheNext(_ list: ToolList) async throws {
        let setup = try Setup(Self.pagedServers.map { Self.server($0) })
        let page: [(String, any ConvertibleToGeneratedContent)] = [("limit", Self.smallPage)]
        let whole = Self.ids(in: try await setup.call(list.op, list.fields + [("limit", Self.pagedServers.count)]))

        let first = try await setup.call(list.op, list.fields + page)
        let cursor = try #require(Self.cursor(in: first), "answer: \(first)")
        let second = try await setup.call(list.op, list.fields + page + [("cursor", cursor)])

        #expect(Self.ids(in: first) == Array(whole.prefix(Self.smallPage)))
        #expect(Self.ids(in: second) == Array(whole[Self.smallPage..<(Self.smallPage * 2)]))
    }

    @Test("a server that comes between two calls moves no server of the next page", arguments: ToolList.allCases)
    func aNewServerMovesNoPage(_ list: ToolList) async throws {
        let setup = try Setup(Self.pagedServers.map { Self.server($0) })
        let page: [(String, any ConvertibleToGeneratedContent)] = [("limit", Self.smallPage)]
        let whole = Self.ids(in: try await setup.call(list.op, list.fields + [("limit", Self.pagedServers.count)]))
        let first = try await setup.call(list.op, list.fields + page)
        let cursor = try #require(Self.cursor(in: first), "answer: \(first)")

        _ = try await setup.registry.add(Self.server("a00"))
        let second = try await setup.call(list.op, list.fields + page + [("cursor", cursor)])

        #expect(Self.ids(in: second) == Array(whole[Self.smallPage..<(Self.smallPage * 2)]))
    }

    @Test(
        "a page that does not fit the budget gives the servers that fit, and the cursor gives the first one cut",
        arguments: ToolList.allCases)
    func aCutPageCursorGivesTheFirstCutServer(_ list: ToolList) async throws {
        let setup = try Setup(Self.pagedServers.map { Self.server($0) })
        let all: [(String, any ConvertibleToGeneratedContent)] = [("limit", Self.pagedServers.count)]
        let whole = try await setup.call(list.op, list.fields + all)
        let ids = Self.ids(in: whole)

        // No folder: the registry has no root folder.
        // The next call names a long cursor, so the budget stays near the whole page: one item and that call fit.
        let cut = try await withModelTextBudget(.units(whole.utf16.count - 1), workingDirectory: nil) {
            try await setup.call(list.op, list.fields + all)
        }
        let cursor = try #require(Self.cursor(in: cut), "answer: \(cut)")
        let next = try await setup.call(list.op, list.fields + all + [("cursor", cursor)])

        let shown = Self.ids(in: cut)
        #expect(!shown.isEmpty && shown.count < ids.count)
        #expect(shown == Array(ids.prefix(shown.count)))
        #expect(Self.ids(in: next).first == ids[shown.count])
    }

    // MARK: - The shape of env: a stated exception

    /// The env of the programs of the two servers that ``theEnvShapesStoreTheSameEnv()`` adds.
    private static let envNames = ["LOG": "info", "MODE": "fast"]

    @Test(
        "the tool gives env as NAME=value text and the endpoint as name and value objects, a stated exception: both store the same env")
    func theEnvShapesStoreTheSameEnv() async throws {
        let setup = try Setup([])
        let text = Self.envNames.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        let objects = Self.envNames.sorted { $0.key < $1.key }.map { #"{name: "\#($0.key)", value: "\#($0.value)"}"# }

        _ = try await setup.call("add mcp server", [("name", "via-tool"), ("command", "/bin/env-tool"), ("env", text)])
        let reply = try await GraphQLReply.run(
            #"mutation { addMCPServer(input: {id: "via-endpoint", command: "/bin/env-tool", env: [\#(objects.joined(separator: ", "))]}) { id } }"#,
            viewer: .testClient, on: setup.graph)
        let stored = try await setup.storage.loadServers()

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(stored.compactMap { Self.env(of: $0, named: "via-tool") }.first == Self.envNames)
        #expect(stored.compactMap { Self.env(of: $0, named: "via-endpoint") }.first == Self.envNames)
    }

    /// The env of a stdio server.
    ///
    /// - Parameters:
    ///   - entry: The server.
    ///   - name: The name that the server must have.
    /// - Returns: The env, or `nil` for another name or a server that is not a program.
    private static func env(of entry: MCPServerEntry, named name: String) -> [String: String]? {
        guard entry.name == name, case .stdio(_, _, let env) = entry.transport else {
            return nil
        }
        return env
    }
}
