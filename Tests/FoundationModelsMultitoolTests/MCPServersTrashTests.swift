// `MCPServersTrashTests` — the Trash of the MCP servers, in the settings form
// of Extras (`docs/SHARED-SURFACES.md`, "The Trash", form 2): `trash mcp
// server`, `restore mcp server`, `empty trash` and the list filter
// `is:trashed`, in the registry, in the tool and in the endpoint, and a
// storage with no Trash.
//
// Each case uses its own registry over an `InMemoryMCPServerStorage`. The time
// of a trash comes from a clock of the case, which gives a fixed series of
// times: no case reads the clock of the system or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool

@Suite("MCPServersTrashTests", .timeLimit(.minutes(1)))
struct MCPServersTrashTests {
    // MARK: - Fixtures

    /// The time of the first trash of a case.
    private static let firstTime = Date(timeIntervalSince1970: 1_800_000_000)

    /// The time of the second trash of a case: after the first one.
    private static let secondTime = Date(timeIntervalSince1970: 1_800_000_060)

    /// The trash id of a record that a case writes into the storage.
    private static let trashID = "01KAAAAAAAAAAAAAAAAAAAAAAA"

    /// A clock that gives a fixed series of times, one for each call, and the
    /// last time again after the end of the series.
    final class SeriesClock: Sendable {
        /// The times that are not given yet.
        private let times: Mutex<[Date]>

        /// Makes a clock.
        ///
        /// - Parameter times: The times, in the order of the calls.
        init(_ times: [Date]) {
            self.times = Mutex(times)
        }

        /// The next time.
        ///
        /// - Returns: The time.
        func next() -> Date {
            times.withLock { times in times.count > 1 ? times.removeFirst() : times[0] }
        }
    }

    /// A storage with no Trash: it does not adopt `TrashStorage`.
    final class StorageWithNoTrash: MCPServerStorage {
        /// The servers.
        private let servers: Mutex<[MCPServerEntry]>

        /// Makes a storage that holds `servers`.
        ///
        /// - Parameter servers: The servers.
        init(_ servers: [MCPServerEntry]) {
            self.servers = Mutex(servers)
        }

        func loadServers() async throws -> [MCPServerEntry] {
            servers.withLock { $0 }
        }

        func saveServers(_ servers: [MCPServerEntry]) async throws {
            self.servers.withLock { $0 = servers }
        }
    }

    /// A stdio server with the name `name`.
    ///
    /// - Parameter name: The name.
    /// - Returns: The server.
    private static func server(_ name: String) -> MCPServerEntry {
        MCPServerEntry(name: name, transport: .stdio(command: "/bin/\(name)", args: [], env: [:]))
    }

    /// One registry over a storage with a Trash, its tool and its endpoint.
    private struct Setup {
        let storage: InMemoryMCPServerStorage

        let registry: MCPServerRegistry

        let tool: MCPServersTool

        let graph: MCPServersGraph

        init(_ entries: [MCPServerEntry], times: [Date] = [MCPServersTrashTests.firstTime]) throws {
            storage = InMemoryMCPServerStorage(entries)
            let clock = SeriesClock(times)
            registry = MCPServerRegistry(
                storage: storage, connections: MCPServersCatalogTests.RecordingConnections(), now: clock.next)
            tool = try MCPServersTool(registry: registry) { _ in true }
            graph = MCPServersGraph.endpoint(of: registry)
        }

        func call(_ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)] = []) async throws -> String {
            try await tool.call(arguments: SessionsToolFixtures.payload(op, fields))
        }

        func run(_ document: String) async throws -> GraphQLReply {
            try await GraphQLReply.run(document, on: graph)
        }

        /// The names of the live servers, in their stored order.
        var liveNames: [String] {
            get async throws { try await storage.loadServers().map(\.name) }
        }
    }

    // MARK: - The registry

    @Test("trash moves a server from the live list to the Trash")
    func trashMovesAServerToTheTrash() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])

        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)

        #expect(try await setup.liveNames == ["linear"])
    }

    @Test("a trash keeps the server, its old index and the time that the caller gives")
    func aTrashKeepsTheRecord() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])

        let record = try await setup.registry.trash(named: "linear", at: Self.firstTime)

        #expect([record.item.name, "\(record.index)", "\(record.trashed)"] == ["linear", "1", "\(Self.firstTime)"])
    }

    @Test("a trash of a name that no live server has is unknownServer")
    func aTrashOfAnUnknownNameIsRefused() async throws {
        let setup = try Setup([Self.server("github")])

        await #expect(throws: MCPServerRegistryError.unknownServer("absent")) {
            try await setup.registry.trash(named: "absent", at: Self.firstTime)
        }
    }

    @Test("a storage with no Trash refuses a trash with noTrash, and the server stays")
    func aStorageWithNoTrashRefusesATrash() async throws {
        let storage = StorageWithNoTrash([Self.server("github")])
        let registry = MCPServerRegistry(storage: storage)

        await #expect(throws: MCPServerRegistryError.noTrash) {
            try await registry.trash(named: "github", at: Self.firstTime)
        }
        #expect(try await storage.loadServers().map(\.name) == ["github"])
    }

    @Test("a storage with no Trash refuses a restore with noTrash")
    func aStorageWithNoTrashRefusesARestore() async throws {
        let registry = MCPServerRegistry(storage: StorageWithNoTrash([]))

        await #expect(throws: MCPServerRegistryError.noTrash) {
            try await registry.restore(named: "github")
        }
    }

    @Test("a restore puts the server back at its old index")
    func aRestorePutsTheServerBack() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear"), Self.server("slack")])
        _ = try await setup.registry.trash(named: "linear", at: Self.firstTime)

        _ = try await setup.registry.restore(named: "linear")

        #expect(try await setup.liveNames == ["github", "linear", "slack"])
    }

    @Test("a restore clamps the old index to the end of a shorter live list")
    func aRestoreClampsTheIndex() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])
        _ = try await setup.registry.trash(named: "linear", at: Self.firstTime)
        _ = try await setup.registry.trash(named: "github", at: Self.secondTime)

        _ = try await setup.registry.restore(named: "linear")

        #expect(try await setup.liveNames == ["linear"])
    }

    @Test("a restore of a name that is live again is duplicateName, and nothing changes")
    func aRestoreOfALiveNameIsRefused() async throws {
        let setup = try Setup([Self.server("github")])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)
        _ = try await setup.registry.add(Self.server("github"))

        await #expect(throws: MCPServerRegistryError.liveNameTaken("github")) {
            try await setup.registry.restore(named: "github")
        }
    }

    @Test("a restore of a name that is not in the Trash is notInTrash")
    func aRestoreOfANameNotInTheTrashIsRefused() async throws {
        let setup = try Setup([])

        await #expect(throws: MCPServerRegistryError.notInTrash("github")) {
            try await setup.registry.restore(named: "github")
        }
    }

    @Test("a restore with no trashID puts back the newest record of the name")
    func aRestoreTakesTheNewestRecord() async throws {
        let older = MCPServerEntry(name: "github", transport: .http(url: "https://old.example.com", headers: [:]))
        let setup = try Setup([older])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)
        _ = try await setup.registry.add(Self.server("github"))
        _ = try await setup.registry.trash(named: "github", at: Self.secondTime)

        let restored = try await setup.registry.restore(named: "github")

        #expect(restored == Self.server("github"))
    }

    @Test("a restore with a trashID puts back that record")
    func aRestoreTakesTheNamedRecord() async throws {
        let older = MCPServerEntry(name: "github", transport: .http(url: "https://old.example.com", headers: [:]))
        let setup = try Setup([older])
        let first = try await setup.registry.trash(named: "github", at: Self.firstTime)
        _ = try await setup.registry.add(Self.server("github"))
        _ = try await setup.registry.trash(named: "github", at: Self.secondTime)

        let restored = try await setup.registry.restore(named: "github", trashID: first.trashID)

        #expect(restored == older)
    }

    @Test("the Trash gives the newest record first")
    func theTrashIsNewestFirst() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)
        _ = try await setup.registry.trash(named: "linear", at: Self.secondTime)

        let names = try await setup.registry.trashed().map(\.item.name)

        #expect(names == ["linear", "github"])
    }

    @Test("an empty of the Trash with no ids deletes each record for good")
    func anEmptyWithNoIDsDeletesEachRecord() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)
        _ = try await setup.registry.trash(named: "linear", at: Self.secondTime)

        _ = try await setup.registry.emptyTrash()

        #expect(try await setup.registry.trashed().isEmpty)
    }

    @Test("an empty of the Trash with a name deletes only the records of that name")
    func anEmptyWithANameDeletesItsRecords() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)
        _ = try await setup.registry.trash(named: "linear", at: Self.secondTime)

        _ = try await setup.registry.emptyTrash(ids: ["github"])

        #expect(try await setup.registry.trashed().map(\.item.name) == ["linear"])
    }

    @Test("an empty of the Trash with an id that is not in the Trash is notInTrash, and nothing changes")
    func anEmptyWithAnUnknownIDIsRefused() async throws {
        let setup = try Setup([Self.server("github")])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)

        await #expect(throws: MCPServerRegistryError.notInTrash("absent")) {
            try await setup.registry.emptyTrash(ids: ["github", "absent"])
        }
        #expect(try await setup.registry.trashed().count == 1)
    }

    @Test("a trash gives the change removed, and a restore gives the change added")
    func theChangesOfATrashAndARestore() async throws {
        let setup = try Setup([Self.server("github")])
        var changes = setup.registry.changes().makeAsyncIterator()

        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)
        _ = try await setup.registry.restore(named: "github")

        let expected: [MCPServerChange?] = [.removed(Self.server("github")), .added(Self.server("github"))]
        #expect(await [changes.next(), changes.next()] == expected)
    }

    // MARK: - The tool

    @Test("trash mcp server moves the server to the Trash and names its trashID", arguments: [
        "trash", "remove", "delete", "rm", "del",
    ])
    func theToolTrashesAServer(verb: String) async throws {
        let setup = try Setup([Self.server("github")])

        let answer = try await setup.call("\(verb) mcp server", [("id", "github")])

        let record = try #require(try await setup.registry.trashed().first)
        #expect(answer.contains("trashID \(record.trashID)"), "answer: \(answer)")
    }

    @Test("restore mcp server puts the server back")
    func theToolRestoresAServer() async throws {
        let setup = try Setup([Self.server("github")])
        _ = try await setup.call("trash mcp server", [("id", "github")])

        _ = try await setup.call("restore mcp server", [("id", "github")])

        #expect(try await setup.liveNames == ["github"])
    }

    @Test("empty trash deletes the records for good and gives their count")
    func theToolEmptiesTheTrash() async throws {
        let setup = try Setup([Self.server("github")])
        _ = try await setup.call("trash mcp server", [("id", "github")])

        let answer = try await setup.call("empty trash")

        #expect(answer.hasPrefix("Deleted 1 record of the Trash for good"), "answer: \(answer)")
    }

    @Test("trash mcp server in a host with no Trash gives the shared code and text")
    func theToolNamesAHostWithNoTrash() async throws {
        let registry = MCPServerRegistry(storage: StorageWithNoTrash([Self.server("github")]))
        let tool = try MCPServersTool(registry: registry) { _ in true }

        let answer = try await tool.call(
            arguments: SessionsToolFixtures.payload("trash mcp server", [("id", "github")]))

        #expect(answer == "\(Trash.unavailableCode(nouns: MCPServerNames.server.plural)): \(Trash.noTrashMessage)")
    }

    @Test("a storage with no Trash refuses an empty of the Trash with noTrash")
    func aStorageWithNoTrashRefusesAnEmpty() async throws {
        let registry = MCPServerRegistry(storage: StorageWithNoTrash([Self.server("github")]))

        await #expect(throws: MCPServerRegistryError.noTrash) {
            try await registry.emptyTrash()
        }
    }

    @Test("a restore checks the rules of the registry, so a name that is now reserved stays in the Trash")
    func aRestoreChecksTheRules() async throws {
        let storage = InMemoryMCPServerStorage(
            [],
            trash: [TrashedItem(trashID: Self.trashID, item: Self.server("files"), index: 0, trashed: Self.firstTime)])
        let registry = MCPServerRegistry(storage: storage, reservedNames: ["files"])

        await #expect(throws: MCPServerRegistryError.reservedName("files")) {
            try await registry.restore(named: "files")
        }
    }

    @Test("an empty of the Trash with a trash id deletes only that record")
    func anEmptyWithATrashIDDeletesOneRecord() async throws {
        let older = MCPServerEntry(name: "github", transport: .http(url: "https://old.example.com", headers: [:]))
        let setup = try Setup([older])
        let first = try await setup.registry.trash(named: "github", at: Self.firstTime)
        _ = try await setup.registry.add(Self.server("github"))
        let second = try await setup.registry.trash(named: "github", at: Self.secondTime)

        _ = try await setup.registry.emptyTrash(ids: [first.trashID])

        #expect(try await setup.registry.trashed().map(\.trashID) == [second.trashID])
    }

    @Test("an empty of the Trash gives no change: the next change is the one after it")
    func anEmptyGivesNoChange() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)
        var changes = setup.registry.changes().makeAsyncIterator()

        _ = try await setup.registry.emptyTrash()
        _ = try await setup.registry.trash(named: "linear", at: Self.secondTime)

        #expect(await changes.next() == .removed(Self.server("linear")))
    }

    @Test("the list is:trashed pages two records of one name, each by its trash id")
    func theTrashPagesTwoRecordsOfOneName() async throws {
        let setup = try Setup([Self.server("github")], times: [Self.firstTime, Self.secondTime])
        _ = try await setup.call("trash mcp server", [("id", "github")])
        _ = try await setup.registry.add(Self.server("github"))
        _ = try await setup.call("trash mcp server", [("id", "github")])
        let first = try await setup.run(
            #"{ mcpServers(first: 1, filter: "is:trashed") { items { trashID } nextCursor } }"#)
        let cursor = try #require(try first.object("mcpServers")["nextCursor"] as? String)

        let second = try await setup.run(
            #"{ mcpServers(first: 1, after: "\#(cursor)", filter: "is:trashed") { items { trashID } nextCursor } }"#)

        let records = try await setup.registry.trashed().map(\.trashID)
        let pages = try [first, second].flatMap { reply in
            (try reply.object("mcpServers")["items"] as? [[String: Any]])?.compactMap { $0["trashID"] as? String } ?? []
        }
        #expect(pages == records)
    }

    @Test("an empty tag in the tags of an add is INVALID_TAGS, in the tool and in the endpoint")
    func anEmptyTagOfAnAddIsRefused() async throws {
        let setup = try Setup([])

        let tool = try await setup.call(
            "add mcp server", [("id", "github"), ("command", "/bin/github"), ("tags", [""])])
        let reply = try await setup.run(
            #"mutation { addMCPServer(input: {id: "linear", command: "/bin/linear", tags: [""]}) { id } }"#)

        #expect(tool.hasPrefix("\(CatalogTags.Code.invalidTags): "), "tool: \(tool)")
        #expect(reply.codes == [CatalogTags.Code.invalidTags])
    }

    @Test("a restore in the endpoint gives the change added in the feed")
    func aRestoreIsAnAddedChange() async throws {
        let setup = try Setup([Self.server("github")])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        var responses = try await setup.graph.subscribe(
            query: "subscription($after: String) { changes(after: $after) { added } }",
            variables: ["after": .string(cursor)], operationName: nil, viewer: nil
        ).makeAsyncIterator()

        _ = try await setup.run(#"mutation { restoreMCPServer(input: {id: "github"}) { id } }"#)

        let change = try GraphQLReply(json: try #require(try await responses.next())).object("changes")
        #expect(change["added"] as? [String] == ["github"])
    }

    @Test("list mcp servers with is:trashed gives the Trash, the newest first, and the plain list hides it")
    func theToolListsTheTrash() async throws {
        let setup = try Setup(
            [Self.server("github"), Self.server("linear"), Self.server("slack")],
            times: [Self.firstTime, Self.secondTime])
        _ = try await setup.call("trash mcp server", [("id", "github")])
        _ = try await setup.call("trash mcp server", [("id", "linear")])

        let trashed = try await setup.call("list mcp servers", [("filter", "is:trashed")])
        let live = try await setup.call("list mcp servers")

        #expect(trashed.split(separator: "\n").map { $0.split(separator: " ")[1] } == ["linear", "github"])
        #expect(live.split(separator: "\n").map { $0.split(separator: " ")[1] } == ["slack"])
    }

    // MARK: - The endpoint

    @Test("trashMCPServer gives the server with its trashID and its trashedAt")
    func theEndpointTrashesAServer() async throws {
        let setup = try Setup([Self.server("github")])

        let reply = try await setup.run(
            #"mutation { trashMCPServer(input: {id: "github"}) { id trashID trashedAt uncovered { id } } }"#)

        let record = try #require(try await setup.registry.trashed().first)
        let item = try reply.object("trashMCPServer")
        #expect(item["trashID"] as? String == record.trashID)
        #expect(item["trashedAt"] as? String == Self.firstTime.formatted(.iso8601))
        #expect(item["uncovered"] is NSNull)
    }

    @Test("removeMCPServer is refused with a correction that names trashMCPServer")
    func removeIsRefused() async throws {
        let setup = try Setup([Self.server("github")])

        let reply = try await setup.run(#"mutation { removeMCPServer(input: {id: "github"}) { trashID } }"#)

        #expect(reply.refusesWrongName(correctingTo: "trashMCPServer"), "errors: \(reply.messages)")
    }

    @Test("restoreMCPServer gives the live server, with no trashID")
    func theEndpointRestoresAServer() async throws {
        let setup = try Setup([Self.server("github")])
        let record = try await setup.registry.trash(named: "github", at: Self.firstTime)

        let reply = try await setup.run(
            #"mutation { restoreMCPServer(input: {id: "github", trashID: "\#(record.trashID)"}) { id trashID } }"#)

        #expect(try reply.object("restoreMCPServer")["trashID"] is NSNull)
    }

    @Test("restoreMCPServer of a name that is live again is MCP_SERVER_EXISTS")
    func theEndpointRefusesARestoreOfALiveName() async throws {
        let setup = try Setup([Self.server("github")])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)
        _ = try await setup.registry.add(Self.server("github"))

        let reply = try await setup.run(#"mutation { restoreMCPServer(input: {id: "github"}) { id } }"#)

        #expect(reply.codes == ["MCP_SERVER_EXISTS"])
    }

    @Test("restoreMCPServer of a name that is not in the Trash is NOT_FOUND")
    func theEndpointRefusesARestoreOfAnAbsentRecord() async throws {
        let setup = try Setup([])

        let reply = try await setup.run(#"mutation { restoreMCPServer(input: {id: "github"}) { id } }"#)

        #expect(reply.codes == ["NOT_FOUND"])
    }

    @Test("emptyTrash with the input {} deletes each record and gives the count and the trash ids")
    func theEndpointEmptiesTheTrash() async throws {
        let setup = try Setup([Self.server("github")])
        let record = try await setup.registry.trash(named: "github", at: Self.firstTime)

        let reply = try await setup.run("mutation { emptyTrash(input: {}) { count ids } }")

        let payload = try reply.object("emptyTrash")
        #expect(payload["count"] as? Int == 1)
        #expect(payload["ids"] as? [String] == [record.trashID])
    }

    @Test("trashMCPServer in a host with no Trash is MCP_SERVERS_UNAVAILABLE")
    func theEndpointNamesAHostWithNoTrash() async throws {
        let registry = MCPServerRegistry(storage: StorageWithNoTrash([Self.server("github")]))

        let reply = try await GraphQLReply.run(
            #"mutation { trashMCPServer(input: {id: "github"}) { id } }"#, on: MCPServersGraph.endpoint(of: registry))

        #expect(reply.codes == [Trash.unavailableCode(nouns: MCPServerNames.server.plural)])
    }

    @Test("mcpServers with is:trashed gives the Trash, and with no filter hides it")
    func theEndpointListsTheTrash() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])
        _ = try await setup.registry.trash(named: "github", at: Self.firstTime)

        let trashed = try await setup.run(#"{ mcpServers(filter: "is:trashed") { items { id trashID } } }"#)
        let live = try await setup.run("{ mcpServers { items { id } } }")

        #expect((try trashed.object("mcpServers")["items"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
            == ["github"])
        #expect((try live.object("mcpServers")["items"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
            == ["linear"])
    }

    @Test("a trash in the endpoint gives the change removed in the feed")
    func aTrashIsARemovedChange() async throws {
        let setup = try Setup([Self.server("github")])
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        var responses = try await setup.graph.subscribe(
            query: "subscription($after: String) { changes(after: $after) { removed } }",
            variables: ["after": .string(cursor)], operationName: nil, viewer: nil
        ).makeAsyncIterator()

        _ = try await setup.run(#"mutation { trashMCPServer(input: {id: "github"}) { id } }"#)

        let change = try GraphQLReply(json: try #require(try await responses.next())).object("changes")
        #expect(change["removed"] as? [String] == ["github"])
    }
}
