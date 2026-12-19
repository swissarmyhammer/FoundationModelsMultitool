// `MCPServerRegistryTests` — the behavioral suite of `MCPServerRegistry`: the
// item API over the MCP servers of the host (one item at a time, not a
// rewrite of the whole list), its validation, its errors and its change
// events.
//
// Each case uses its own `InMemoryMCPServerStorage`. No case reads a clock or
// waits for a time.

import Foundation
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for ``MCPServerRegistry``.
@Suite("MCPServerRegistryTests")
struct MCPServerRegistryTests {

    // MARK: - Fixtures

    /// A stdio server with one env value.
    private static let github = MCPServerEntry(
        name: "github",
        transport: .stdio(command: "/usr/local/bin/github-mcp", args: ["--stdio"], env: ["LOG": "info"]))

    /// An http server with one header reference.
    private static let linear = MCPServerEntry(
        name: "linear",
        transport: .http(url: "https://mcp.linear.app/mcp", headers: ["Authorization": "keychain:linear-token"]))

    /// The names that a host keeps for its own capabilities.
    private static let reserved: Set<String> = ["files", "shell"]

    /// A registry over a storage that holds `entries`.
    ///
    /// - Parameter entries: The first servers of the storage.
    /// - Returns: The storage and the registry.
    private static func registry(
        holding entries: [MCPServerEntry] = []
    ) -> (InMemoryMCPServerStorage, MCPServerRegistry) {
        let storage = InMemoryMCPServerStorage(entries)
        return (storage, MCPServerRegistry(storage: storage, reservedNames: reserved))
    }

    /// The error that `body` throws, as a registry error.
    ///
    /// - Parameter body: The call.
    /// - Returns: The error, or `nil` when the call does not throw a
    ///   registry error.
    private static func registryError(_ body: () async throws -> Void) async -> MCPServerRegistryError? {
        do {
            try await body()
            return nil
        } catch {
            return error as? MCPServerRegistryError
        }
    }

    // MARK: - Read

    @Test("list gives each server of the storage in its order, and server(named:) gives one")
    func listAndGet() async throws {
        let (_, registry) = Self.registry(holding: [Self.github, Self.linear])

        #expect(try await registry.list() == [Self.github, Self.linear])
        #expect(try await registry.server(named: "linear") == Self.linear)
        #expect(try await registry.server(named: "absent") == nil)
    }

    // MARK: - Add

    @Test("add appends the server, saves it, and the new server is enabled by default")
    func addSavesTheServer() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github])

        let added = try await registry.add(Self.linear)

        #expect(added == Self.linear)
        #expect(added.enabled)
        #expect(try await storage.loadServers() == [Self.github, Self.linear])
    }

    @Test("add of a name that a server has already is duplicateName, and nothing changes")
    func addOfADuplicateName() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github])
        var copy = Self.linear
        copy.name = "github"

        let error = await Self.registryError { _ = try await registry.add(copy) }

        #expect(error == .duplicateName("github"))
        #expect(try await storage.loadServers() == [Self.github])
    }

    /// One server that the registry refuses, and the error.
    struct InvalidCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let testDescription: String

        /// The server.
        let entry: MCPServerEntry

        /// The error.
        let error: MCPServerRegistryError
    }

    /// Each rule of a valid server.
    static let invalidCases: [InvalidCase] = [
        InvalidCase(
            testDescription: "an upper-case name",
            entry: MCPServerEntry(name: "GitHub", transport: .stdio(command: "/bin/x", args: [], env: [:])),
            error: .invalidName("GitHub")),
        InvalidCase(
            testDescription: "a name with a dot",
            entry: MCPServerEntry(name: "git.hub", transport: .stdio(command: "/bin/x", args: [], env: [:])),
            error: .invalidName("git.hub")),
        InvalidCase(
            testDescription: "an empty name",
            entry: MCPServerEntry(name: "", transport: .stdio(command: "/bin/x", args: [], env: [:])),
            error: .invalidName("")),
        InvalidCase(
            testDescription: "a reserved name",
            entry: MCPServerEntry(name: "files", transport: .stdio(command: "/bin/x", args: [], env: [:])),
            error: .reservedName("files")),
        InvalidCase(
            testDescription: "a relative command",
            entry: MCPServerEntry(name: "local", transport: .stdio(command: "npx", args: [], env: [:])),
            error: .relativeCommand(server: "local", command: "npx")),
        InvalidCase(
            testDescription: "a url that is not http or https",
            entry: MCPServerEntry(name: "remote", transport: .http(url: "ftp://example.com", headers: [:])),
            error: .invalidURL(server: "remote", url: "ftp://example.com")),
        InvalidCase(
            testDescription: "a literal header value",
            entry: MCPServerEntry(
                name: "remote", transport: .http(url: "https://example.com/mcp", headers: ["Authorization": "abc"])),
            error: .literalSecret(server: "remote", header: "Authorization")),
        InvalidCase(
            testDescription: "a keychain reference with no name",
            entry: MCPServerEntry(
                name: "remote", transport: .http(url: "https://example.com/mcp", headers: ["Token": "keychain:"])),
            error: .literalSecret(server: "remote", header: "Token")),
    ]

    @Test("add refuses a server that breaks a rule, and saves nothing", arguments: invalidCases)
    func addRefusesAnInvalidServer(_ invalid: InvalidCase) async throws {
        let (storage, registry) = Self.registry()

        let error = await Self.registryError { _ = try await registry.add(invalid.entry) }

        #expect(error == invalid.error)
        #expect(try await storage.loadServers().isEmpty)
    }

    /// The name rule has no length: the MCP schema gives none for the name of
    /// a server, and the name is the noun of its tools.
    @Test("add accepts a name of 65 characters")
    func addAcceptsALongName() async throws {
        let name = "a" + String(repeating: "b", count: 64)
        let entry = MCPServerEntry(name: name, transport: .stdio(command: "/bin/x", args: [], env: [:]))
        let (storage, registry) = Self.registry()

        _ = try await registry.add(entry)

        #expect(try await storage.loadServers().map(\.name) == [name])
    }

    @Test("an error text names the key of a literal secret but never its value")
    func anErrorTextHasNoSecretValue() {
        let error = MCPServerRegistryError.literalSecret(server: "remote", header: "Authorization")

        #expect(error.description.contains("Authorization"))
        #expect(error.description.contains("keychain:"))
    }

    // MARK: - Update

    @Test("update changes only the given fields of one server")
    func updateChangesOnlyTheGivenFields() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github, Self.linear])

        let updated = try await registry.update(named: "github", with: MCPServerUpdate(args: .set(["--stdio", "--verbose"])))

        let expected = MCPServerEntry(
            name: "github",
            transport: .stdio(
                command: "/usr/local/bin/github-mcp", args: ["--stdio", "--verbose"], env: ["LOG": "info"]))
        #expect(updated == expected)
        #expect(try await storage.loadServers() == [expected, Self.linear])
    }

    @Test("update with a new name renames the server in its place")
    func updateRenames() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github, Self.linear])

        let renamed = try await registry.update(named: "github", with: MCPServerUpdate(name: .set("gh")))

        #expect(renamed.name == "gh")
        #expect(try await storage.loadServers().map(\.name) == ["gh", "linear"])
    }

    @Test("update to the name of another server is duplicateName")
    func updateToADuplicateName() async throws {
        let (_, registry) = Self.registry(holding: [Self.github, Self.linear])

        let error = await Self.registryError {
            _ = try await registry.update(named: "github", with: MCPServerUpdate(name: .set("linear")))
        }

        #expect(error == .duplicateName("linear"))
    }

    @Test("update with a url changes a stdio server to an http server")
    func updateChangesTheTransport() async throws {
        let (_, registry) = Self.registry(holding: [Self.github])

        let updated = try await registry.update(
            named: "github", with: MCPServerUpdate(url: .set("https://api.github.com/mcp")))

        #expect(updated.transport == .http(url: "https://api.github.com/mcp", headers: [:]))
    }

    @Test("update with a command and a url is conflictingTransport")
    func updateWithTwoTransports() async throws {
        let (_, registry) = Self.registry(holding: [Self.github])

        let error = await Self.registryError {
            _ = try await registry.update(
                named: "github", with: MCPServerUpdate(command: .set("/bin/x"), url: .set("https://example.com/mcp")))
        }

        #expect(error == .conflictingTransport(server: "github"))
    }

    @Test("update with headers for a stdio server is conflictingTransport")
    func updateWithKeysOfTheOtherTransport() async throws {
        let (_, registry) = Self.registry(holding: [Self.github])

        let error = await Self.registryError {
            _ = try await registry.update(named: "github", with: MCPServerUpdate(headers: .set(["A": "keychain:a"])))
        }

        #expect(error == .conflictingTransport(server: "github"))
    }

    @Test("update and trash of an unknown server are unknownServer")
    func unknownServer() async throws {
        let (_, registry) = Self.registry(holding: [Self.github])

        let update = await Self.registryError {
            _ = try await registry.update(named: "absent", with: MCPServerUpdate(enabled: .set(false)))
        }
        let trash = await Self.registryError { _ = try await registry.trash(named: "absent", at: Self.trashTime) }
        let enable = await Self.registryError { _ = try await registry.setEnabled(true, named: "absent") }

        #expect(update == .unknownServer("absent"))
        #expect(trash == .unknownServer("absent"))
        #expect(enable == .unknownServer("absent"))
    }

    // MARK: - Trash and enable

    /// The time of a trash of a case.
    private static let trashTime = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("trash takes out one server and gives its record")
    func trashTakesOutOneServer() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github, Self.linear])

        let record = try await registry.trash(named: "github", at: Self.trashTime)

        #expect(record.item == Self.github)
        #expect(try await storage.loadServers() == [Self.linear])
    }

    @Test("trash writes the record, with the given time, to the Trash of the storage")
    func trashWritesTheRecord() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github])

        let record = try await registry.trash(named: "github", at: Self.trashTime)

        #expect(try await storage.loadTrash() == [record])
        #expect(record.trashed == Self.trashTime)
    }

    @Test("setEnabled turns a server off and on")
    func setEnabledTurnsAServerOffAndOn() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github])

        let off = try await registry.setEnabled(false, named: "github")
        let stored = try await storage.loadServers()
        let on = try await registry.setEnabled(true, named: "github")

        #expect(off.enabled == false)
        #expect(stored.first?.enabled == false)
        #expect(on.enabled)
    }

    // MARK: - Another writer

    @Test("each change reads the storage again, so a change of another writer stays")
    func aChangeOfAnotherWriterStays() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github])
        _ = try await registry.list()
        try await storage.saveServers([Self.github, Self.linear])

        _ = try await registry.setEnabled(false, named: "github")

        #expect(try await storage.loadServers().map(\.name) == ["github", "linear"])
    }

    /// The change of the args that each approval case asks for.
    private static let newArgs = MCPServerUpdate(args: .set(["--verbose"]))

    /// The write of another writer while the user decides: it turns `github` off.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The approval that makes the write and approves.
    private static func approvalThatRaces(
        _ registry: MCPServerRegistry
    ) -> @Sendable (MCPServerEntry) async throws -> Void {
        { _ in _ = try await registry.setEnabled(false, named: "github") }
    }

    @Test("an edit whose server another writer changes while the user decides is changedWhileDeciding")
    func anEditThatAWriteRacesIsRefused() async throws {
        let (_, registry) = Self.registry(holding: [Self.github])

        let error = await Self.registryError {
            _ = try await registry.edit(named: "github", with: Self.newArgs, after: Self.approvalThatRaces(registry))
        }

        #expect(error == .changedWhileDeciding("github"))
    }

    @Test("an edit that a write races saves nothing, and the other write stays")
    func anEditThatAWriteRacesKeepsTheOtherWrite() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github])
        var turnedOff = Self.github
        turnedOff.enabled = false

        _ = try? await registry.edit(named: "github", with: Self.newArgs, after: Self.approvalThatRaces(registry))

        #expect(try await storage.loadServers() == [turnedOff])
    }

    @Test("an edit that no write races saves the server that the user approved")
    func anEditWithNoRaceSavesTheApprovedServer() async throws {
        let (storage, registry) = Self.registry(holding: [Self.github])
        let approved = Mutex<[MCPServerEntry]>([])

        _ = try await registry.edit(named: "github", with: Self.newArgs) { entry in
            approved.withLock { $0.append(entry) }
        }

        #expect(try await storage.loadServers() == approved.withLock { $0 })
    }

    // MARK: - Change events

    @Test("each change gives one event with the server after the change and the name before it")
    func eachChangeGivesOneEvent() async throws {
        let (_, registry) = Self.registry()
        var events = registry.changes().makeAsyncIterator()

        _ = try await registry.add(Self.github)
        _ = try await registry.update(named: "github", with: MCPServerUpdate(name: .set("gh")))
        _ = try await registry.setEnabled(false, named: "gh")
        _ = try await registry.trash(named: "gh", at: Self.trashTime)

        var renamed = Self.github
        renamed.name = "gh"
        var disabled = renamed
        disabled.enabled = false
        #expect(await events.next() == .added(Self.github))
        #expect(await events.next() == .updated(renamed, previousName: "github"))
        #expect(await events.next() == .updated(disabled, previousName: "gh"))
        #expect(await events.next() == .removed(disabled))
    }

    @Test("a refused change gives no event")
    func aRefusedChangeGivesNoEvent() async throws {
        let (_, registry) = Self.registry(holding: [Self.github])
        var events = registry.changes().makeAsyncIterator()

        _ = await Self.registryError { _ = try await registry.add(Self.github) }
        _ = try await registry.add(Self.linear)

        #expect(await events.next() == .added(Self.linear))
    }
}
