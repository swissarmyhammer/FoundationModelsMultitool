// `ListFilterTermsTests` — the text of the `filter` of each list names only
// the terms that the items of that list can match, and names each key that
// the items give (card ^21b66ym).
//
// A term of a text is each part between two backticks. A sigil term names a
// key (`#<tag>` names `tags`, `^<id>` names `id`, `@<moniker or id>` names a
// cross reference), a date term names its date key (`after:` and `before:`
// name `updated`), `is:<key>` and `not:<key>` name their key, and a plain key
// names itself. A generic form (`<key>:<value>`, `word`) names no key.
//
// The keys of the items come from real items of each list, made with each
// optional value, through `searchMetadata` of the registry. No test reads a
// clock or waits for time to pass.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import FoundationModelsMetadataRegistry
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of the terms of the filter text of each list.
@Suite("ListFilterTermsTests", .ownsTemporaryDirectories)
struct ListFilterTermsTests {
    /// The key that a term with the sigil `@` names: the cross references of
    /// an item. No metadata key has this name.
    private static let referenceKey = "@"

    /// The key that the sigil `^` names. Each item has it.
    private static let idKey = "id"

    /// The generic form of a plain word. It names no key.
    private static let wordForm = "word"

    /// The date keys that the terms `after:` and `before:` name.
    private static let updatedTerms: Set<String> = ["after", "before"]

    /// A fixed time for each date of an item.
    private static let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

    /// One list that takes a `filter`.
    enum FilterList: String, CaseIterable, Sendable {
        /// `Query.mcpServers` and `list mcp servers`.
        case mcpServers

        /// `Query.searchMCPServers` and `search mcp servers`.
        case mcpServerSearch

        /// `Query.sessions`.
        case sessions

        /// `Query.messages`.
        case messages

        /// `Query.snapshots`.
        case snapshots

        /// `Query.files`.
        case files

        /// `Query.search` of the files.
        case fileSearch

        /// The text of the argument `filter` of the list.
        var text: String {
            switch self {
            case .mcpServers: MCPServerList.filterText
            case .mcpServerSearch: MCPServerSearch.filterText
            case .sessions: SessionsGraphAPI.sessionsFilterText
            case .messages: SessionsGraphAPI.messagesFilterText
            case .snapshots: SnapshotsGraphAPI.filterText
            case .files: FilesGraphAPI.filesFilterText
            case .fileSearch: FilesGraphAPI.searchFilterText
            }
        }

        /// The keys of the items that a filter of the list cannot name,
        /// because the list refuses a filter that names them. The search of the
        /// servers refuses a filter that asks for the Trash.
        var refusedKeys: Set<String> {
            self == .mcpServerSearch ? [SearchMetadata.Key.trashed] : []
        }

        /// The keys that the items of the list give, in lower case.
        ///
        /// - Returns: The keys.
        /// - Throws: What the fixture of the snapshots throws.
        func itemKeys() async throws -> Set<String> {
            switch self {
            case .mcpServers:
                ListFilterTermsTests.keys(of: ListFilterTermsTests.servers().map { MCPServerMetadata($0) } + [
                    MCPServerMetadata(
                        TrashedItem(
                            trashID: "trash-one", item: ListFilterTermsTests.servers()[0], index: 0,
                            trashed: ListFilterTermsTests.fixedDate))
                ])
            case .mcpServerSearch:
                ListFilterTermsTests.keys(of: ListFilterTermsTests.servers().map { MCPServerMetadata($0) })
            case .sessions:
                ListFilterTermsTests.keys(of: [SearchableSession(ListFilterTermsTests.summary())])
            case .messages:
                ListFilterTermsTests.keys(of: [ListFilterTermsTests.message()])
            case .snapshots:
                ListFilterTermsTests.keys(of: try await ListFilterTermsTests.snapshots())
            case .files:
                ListFilterTermsTests.keys(of: [
                    FilesGraphItemMetadata(
                        FilesGraphFile(path: "Sources/a.swift", kind: .file, url: URL(fileURLWithPath: "/tmp/a.swift")),
                        folders: ["Sources"])
                ])
            case .fileSearch:
                ListFilterTermsTests.keys(of: [
                    FilesGraphSearchHitMetadata(
                        .line(GrepMatch(file: "Sources/a.swift", line: 1, text: "let a = 1", isMatch: true)))
                ])
            }
        }
    }

    // MARK: - Tests

    /// Each term that the text of a filter names is a key that the items of
    /// its list give.
    @Test("each term of the filter text is a key of the items", arguments: FilterList.allCases)
    func eachNamedTermIsAKeyOfTheItems(list: FilterList) async throws {
        let unmatched = Self.namedKeys(in: list.text).subtracting(try await list.itemKeys())
        #expect(unmatched.isEmpty, "\(list.rawValue) names terms that no item can match: \(unmatched.sorted())")
    }

    /// The text of a filter names each key that the items of its list give,
    /// except a key that the list refuses.
    @Test("the filter text names each key of the items", arguments: FilterList.allCases)
    func eachKeyOfTheItemsIsNamed(list: FilterList) async throws {
        let unnamed = try await list.itemKeys().subtracting(list.refusedKeys).subtracting(Self.namedKeys(in: list.text))
        #expect(unnamed.isEmpty, "\(list.rawValue) leaves out the keys: \(unnamed.sorted())")
    }

    /// The text of the messages filter names `sentAt:`, and not `#<tag>` or
    /// `created:` (the example of the card).
    @Test("the messages filter text names sentAt and no tag or created term")
    func theMessagesFilterTextNamesSentAt() {
        let named = Self.namedKeys(in: FilterList.messages.text)
        #expect(named.contains("sentat") && !named.contains(SearchMetadata.Key.tags)
            && !named.contains(SearchMetadata.Key.created))
    }

    // MARK: - The terms of a text

    /// The keys that a text names: one for each term between two backticks
    /// that names a key.
    ///
    /// - Parameter text: The text of a filter.
    /// - Returns: The keys, in lower case.
    static func namedKeys(in text: String) -> Set<String> {
        let parts = text.split(separator: "`", omittingEmptySubsequences: false)
        let terms = parts.indices.filter { $0 % 2 == 1 }.map { String(parts[$0]) }
        return Set(terms.compactMap(key(of:)))
    }

    /// The key that one term names.
    ///
    /// - Parameter term: The term, with no backticks.
    /// - Returns: The key in lower case, or `nil` for a term that names no key.
    static func key(of term: String) -> String? {
        if term.hasPrefix("#") { return SearchMetadata.Key.tags }
        if term.hasPrefix("^") { return idKey }
        if term.hasPrefix("@") { return referenceKey }
        if term.contains("<key>") || term == wordForm { return nil }
        if let match = term.wholeMatch(of: /(?:is|not):([A-Za-z][\w.]*)/) {
            return String(match.1).lowercased()
        }
        if let match = term.wholeMatch(of: /([A-Za-z][\w.]*):.*/) {
            let key = String(match.1).lowercased()
            return updatedTerms.contains(key) ? SearchMetadata.Key.updated : key
        }
        if term.wholeMatch(of: /[A-Za-z][\w.]*/) != nil { return term.lowercased() }
        return nil
    }

    // MARK: - The keys of the items

    /// The keys that items give: each key of their metadata, the id, and the
    /// key of a cross reference when an item has one.
    ///
    /// - Parameter items: The items.
    /// - Returns: The keys, in lower case.
    static func keys(of items: [some SearchableMetadata]) -> Set<String> {
        let metadata = items.map(\.searchMetadata)
        let hasReference = metadata.contains { !$0.references.isEmpty }
        return Set(metadata.flatMap(\.values.keys) + [idKey] + (hasReference ? [referenceKey] : []))
    }

    /// Two live servers: one of each transport, each with a tag.
    ///
    /// - Returns: The servers.
    static func servers() -> [MCPServerEntry] {
        [
            MCPServerEntry(
                name: "files", transport: .stdio(command: "/bin/files", args: [], env: [:]), tags: ["work"]),
            MCPServerEntry(name: "github", transport: .http(url: "https://example.com", headers: [:]), tags: ["work"]),
        ]
    }

    /// A session with each optional value set.
    ///
    /// - Returns: The session.
    static func summary() -> SessionSummary {
        SessionSummary(
            id: ULID(), agentID: "agent-one", agentName: "Agent One",
            workingDirectory: URL(fileURLWithPath: "/tmp/work"), title: "A title", tags: ["work"],
            kind: .subagent, state: .working, parentID: ULID(), startedBy: ULID(), origin: .tool,
            createdAt: fixedDate, updatedAt: fixedDate, isLive: false, pinnedAt: fixedDate, lastUsedAt: fixedDate,
            trashedAt: fixedDate)
    }

    /// A message from a user, in reply to another message, with each value
    /// set.
    ///
    /// - Returns: The metadata of the message.
    static func message() -> SessionMessageMetadata {
        let target = SessionsGraphSession(summary())
        let message = SessionMessage(
            id: MailID(), from: .user(clientID: "client-one"), to: ULID(), text: "Hello",
            inReplyTo: MailID(), sentAt: fixedDate, deliveryNumber: 1, chainDepth: 1, isRead: true)
        return SessionMessageMetadata(message, to: target, visibleSenders: [])
    }

    /// The snapshots of a session with two snapshots.
    ///
    /// - Returns: The metadata of each snapshot.
    /// - Throws: What the repository or the store throws.
    static func snapshots() async throws -> [SnapshotMetadata] {
        let fixture = try await SnapshotsGraphTests.makeFixture()
        try await SnapshotsGraphTests.makeTwoCheckpoints(in: fixture)
        let key = SnapshotsGraphTests.sessionKey
        return try await fixture.store.timelineCheckpoints(sessionKey: key).map { checkpoint in
            SnapshotMetadata(
                SnapshotsGraphSnapshot(
                    checkpoint, sessionId: SnapshotsGraphTests.sessionId, sessionKey: key,
                    owner: ToolkitID(checkpoint.owner)))
        }
    }
}
