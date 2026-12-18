// `ListFilterTermsTests` — the text of the `filter` of each list names only
// the terms that the items of that list can match, and names each key that
// the items give (card ^21b66ym). The text of the `query` of a search with the
// same items obeys the same rules (card ^1j7zr9k).
//
// A term of a text is each part between two backticks. The parser of the
// metadata registry (`SearchQuery(parsing:timeZone:)`) reads each term, so a
// term names the key that the parser tests: `#<tag>` names `tags`, `^<id>`
// names `id`, `after:<date>` names `updated`, a concrete term such as
// `is:read` names its key, and `@<moniker or id>` names a cross reference. A
// placeholder such as `<date>` gets an example value first. A term that the
// parser reads as one plain word is a key of the list of the keys. A general
// form of the syntax (`word`, `"two words"`, `<key>:<value>`, `is:<key>`,
// `not:<key>`) and an operator name no key: the test gets them from the text
// of `SearchQuery.syntaxText(keys:dateKeys:)` of the registry for no key.
//
// The keys of the items come from real items of each list, made with each
// optional value, through `searchMetadata` of the registry. Each date of an
// item is one fixed date. No test waits for time to pass.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import FoundationModelsMetadataRegistry
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of the terms of the text of the `filter` of each list and of the
/// `query` of each search.
@Suite("ListFilterTermsTests", .ownsTemporaryDirectories)
struct ListFilterTermsTests {
    /// The key that a term with the sigil `@` names: the cross references of
    /// an item. No metadata key has this name.
    private static let referenceKey = "@"

    /// The step from one code part of a text to the next: the parts between
    /// two backticks are each second part.
    private static let codePartStep = 2

    /// The example value of a `<date>` placeholder.
    private static let exampleDate = "2026-01-01"

    /// The example value of each other placeholder.
    private static let exampleValue = "x"

    /// The text of the syntax of the registry for a list with no key: the
    /// general forms, the form of the id and the operators.
    private static let textWithNoKey = FoundationModelsMetadataRegistry.SearchQuery.syntaxText(keys: [])

    /// The forms of the syntax that name no key: each form of
    /// ``textWithNoKey`` that the parser reads as a word, a phrase, or a test
    /// of a placeholder key. A form that names a real key is not in this set,
    /// and a form that the parser refuses is not in this set. So the term
    /// checks examine them.
    private static let formsWithNoKey = Set(
        parts(of: textWithNoKey, isCode: true).filter { (try? parsedTest(of: $0)).map(namesNoKey) == true })

    /// The key with no row of its own that ``dateRuleSentences`` uses: a date
    /// key adds only the date rule to the text of the registry.
    private static let ruleProbeKey = SearchMetadata.Key.name

    /// The text between two sentences of a text of the syntax.
    private static let sentenceBreak = ". "

    /// The mark at the end of a sentence.
    private static let sentenceEnd = "."

    /// The sentences that a date key adds to the text of the registry for the
    /// same key with no date. The date rule is the one sentence here.
    private static let dateRuleSentences: Set<String> = {
        let withNoDate = FoundationModelsMetadataRegistry.SearchQuery.syntaxText(keys: [ruleProbeKey])
        let withDate = FoundationModelsMetadataRegistry.SearchQuery.syntaxText(keys: [], dateKeys: [ruleProbeKey])
        return sentences(of: withDate).subtracting(sentences(of: withNoDate))
    }()

    /// The date rule of the text of the registry, or `nil` when a date key
    /// does not add exactly one sentence.
    private static let dateRule = dateRuleSentences.count == 1 ? dateRuleSentences.first : nil

    /// The date keys whose terms the syntax names: a list whose items have a
    /// date for one of these keys names its date terms.
    private static let syntaxDateKeys: Set<String> = [SearchMetadata.Key.created, SearchMetadata.Key.updated]

    /// The time zone of the parse of a term. A term names a key in each time
    /// zone, so the zone does not change a result.
    private static let parseTimeZone = TimeZone.gmt

    /// A fixed time for each date of an item.
    private static let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

    /// A term in the prose of a text: a sigil with a value, or a key with a
    /// value after its `:`. A text must write each term as code.
    private static var termOutsideCode: Regex<Substring> { /(?:^|\s)[#^@]\S|[A-Za-z]:\S/ }

    /// One key that a term names.
    struct NamedKey: Hashable {
        /// The key, in lower case.
        let key: String

        /// True when the term is a date term of the syntax: `created:`,
        /// `updated:`, `after:` or `before:`.
        let isDateTerm: Bool
    }

    /// One list that takes a `filter`, or the `query` of one search.
    enum FilterList: String, CaseIterable, Sendable {
        /// `Query.mcpServers` and `list mcp servers`.
        case mcpServers

        /// `Query.searchMCPServers` and `search mcp servers`.
        case mcpServerSearch

        /// The `query` of `Query.searchMCPServers` and `search mcp servers`.
        case mcpServerSearchQuery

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

        /// The text of the argument `filter` of the list, or of the argument
        /// `query` of the search.
        var text: String {
            switch self {
            case .mcpServers: MCPServerList.filterText
            case .mcpServerSearch: MCPServerSearch.filterText
            case .mcpServerSearchQuery: MCPServerSearch.queryText
            case .sessions: SessionsGraphAPI.sessionsFilterText
            case .messages: SessionsGraphAPI.messagesFilterText
            case .snapshots: SnapshotsGraphAPI.filterText
            case .files: FilesGraphAPI.filesFilterText
            case .fileSearch: FilesGraphAPI.searchFilterText
            }
        }

        /// The keys of the items that a filter or a query cannot name,
        /// because the list or the search refuses a filter or a query that
        /// names them. The search of the servers refuses a query or a filter
        /// that asks for the Trash.
        var refusedKeys: Set<String> {
            self == .mcpServerSearch || self == .mcpServerSearchQuery ? [SearchMetadata.Key.trashed] : []
        }

        /// The metadata of the items of the list, with each optional value.
        ///
        /// - Returns: The metadata of each item.
        /// - Throws: What the fixture of the snapshots throws.
        func itemMetadata() async throws -> [SearchMetadata] {
            switch self {
            case .mcpServers:
                (ListFilterTermsTests.servers().map { MCPServerMetadata($0) } + [
                    MCPServerMetadata(
                        TrashedItem(
                            trashID: "trash-one", item: ListFilterTermsTests.servers()[0], index: 0,
                            trashed: ListFilterTermsTests.fixedDate))
                ]).map(\.searchMetadata)
            case .mcpServerSearch, .mcpServerSearchQuery:
                ListFilterTermsTests.servers().map { MCPServerMetadata($0).searchMetadata }
            case .sessions:
                [SearchableSession(ListFilterTermsTests.summary()).searchMetadata]
            case .messages:
                [ListFilterTermsTests.message().searchMetadata]
            case .snapshots:
                try await ListFilterTermsTests.snapshots().map(\.searchMetadata)
            case .files:
                [
                    FilesGraphItemMetadata(
                        FilesGraphFile(path: "Sources/a.swift", kind: .file, url: URL(fileURLWithPath: "/tmp/a.swift")),
                        folders: ["Sources"]
                    ).searchMetadata
                ]
            case .fileSearch:
                [
                    FilesGraphSearchHitMetadata(
                        .line(GrepMatch(file: "Sources/a.swift", line: 1, text: "let a = 1", isMatch: true))
                    ).searchMetadata
                ]
            }
        }
    }

    // MARK: - Tests

    /// Each term that the text of a filter or of a query names is a key that
    /// its items give, and not a key that the list or the search refuses.
    @Test("each term of the filter or query text is a key of the items", arguments: FilterList.allCases)
    func eachNamedTermIsAKeyOfTheItems(list: FilterList) async throws {
        let usable = Self.keys(of: try await list.itemMetadata()).subtracting(list.refusedKeys)
        let unmatched = try Self.namedKeys(in: list.text).map(\.key).filter { !usable.contains($0) }
        #expect(unmatched.isEmpty, "\(list.rawValue) names terms that no item can match: \(unmatched.sorted())")
    }

    /// The text of a filter or of a query names each key that its items
    /// give, except a key that the list or the search refuses.
    @Test("the filter or query text names each key of the items", arguments: FilterList.allCases)
    func eachKeyOfTheItemsIsNamed(list: FilterList) async throws {
        let named = Set(try Self.namedKeys(in: list.text).map(\.key))
        let unnamed = Self.keys(of: try await list.itemMetadata()).subtracting(list.refusedKeys).subtracting(named)
        #expect(unnamed.isEmpty, "\(list.rawValue) leaves out the keys: \(unnamed.sorted())")
    }

    /// The text of a filter or of a query names the date terms of each
    /// `created` and `updated` key whose items have a date there.
    @Test("the filter or query text names the date terms of the date keys of the items", arguments: FilterList.allCases)
    func eachDateKeyHasItsDateTerms(list: FilterList) async throws {
        let dateKeys = Self.dateKeys(of: try await list.itemMetadata()).intersection(Self.syntaxDateKeys)
        let dateTermKeys = Set(try Self.namedKeys(in: list.text).filter(\.isDateTerm).map(\.key))
        #expect(dateKeys.isSubset(of: dateTermKeys), "\(list.rawValue) has no date terms for \(dateKeys.sorted())")
    }

    /// The text of a filter or of a query has the date rule exactly when its
    /// items have a date.
    @Test("the filter or query text has the date rule when the items have a date", arguments: FilterList.allCases)
    func theDateRuleFollowsTheDatesOfTheItems(list: FilterList) async throws {
        let hasDate = !Self.dateKeys(of: try await list.itemMetadata()).isEmpty
        #expect(list.text.contains(try #require(Self.dateRule)) == hasDate)
    }

    /// A date key adds exactly one sentence, the date rule, to the text of
    /// the registry. So the test of the date rule above looks for a real rule.
    @Test("a date key adds one sentence to the syntax text of the registry")
    func aDateKeyAddsOneSentence() {
        #expect(Self.dateRuleSentences.count == 1, "the added sentences: \(Self.dateRuleSentences.sorted())")
    }

    /// The parser of the registry reads each form of the text with no key. So
    /// no form goes out of ``formsWithNoKey`` because the parser refuses it.
    @Test("each form of the syntax text of the registry with no key parses")
    func eachFormWithNoKeyParses() {
        let refused = Self.parts(of: Self.textWithNoKey, isCode: true).filter { (try? Self.parsedTest(of: $0)) == nil }
        #expect(refused.isEmpty, "the parser refuses: \(refused)")
    }

    /// The text of a filter or of a query writes each term as code, so that
    /// the tests above read each term.
    @Test("the filter or query text has no term outside code", arguments: FilterList.allCases)
    func eachTermIsCode(list: FilterList) {
        let prose = Self.parts(of: list.text, isCode: false).joined(separator: " ")
        #expect(prose.firstMatch(of: Self.termOutsideCode) == nil)
    }

    /// The text of the messages filter names `sentAt:`, and not `#<tag>` or
    /// `created:` (the example of the card).
    @Test("the messages filter text names sentAt and no tag or created term")
    func theMessagesFilterTextNamesSentAt() throws {
        let named = Set(try Self.namedKeys(in: FilterList.messages.text).map(\.key))
        #expect(
            named.contains(SessionsGraphMessage.FieldName.sentAt.lowercased())
                && !named.contains(SearchMetadata.Key.tags) && !named.contains(SearchMetadata.Key.created))
    }

    // MARK: - The terms of a text

    /// The parts of a text between two backticks, or the parts outside them.
    ///
    /// - Parameters:
    ///   - text: The text of a filter or of a query.
    ///   - isCode: `true` for the parts between two backticks, `false` for the
    ///     prose.
    /// - Returns: The parts, in their order.
    static func parts(of text: String, isCode: Bool) -> [String] {
        let parts = text.split(separator: "`", omittingEmptySubsequences: false)
        return stride(from: isCode ? 1 : 0, to: parts.count, by: codePartStep).map { String(parts[$0]) }
    }

    /// The keys that a text names: one for each code part that names a key.
    ///
    /// - Parameter text: The text of a filter or of a query.
    /// - Returns: The keys.
    /// - Throws: `SearchQueryError` for a code part that does not parse.
    static func namedKeys(in text: String) throws -> Set<NamedKey> {
        Set(try parts(of: text, isCode: true).compactMap(namedKey(of:)))
    }

    /// The key that one term names, as the parser of the registry reads the
    /// term.
    ///
    /// - Parameter term: The term, with no backticks.
    /// - Returns: The key, or `nil` for a form that names no key.
    /// - Throws: `SearchQueryError` for a term that does not parse.
    static func namedKey(of term: String) throws -> NamedKey? {
        if formsWithNoKey.contains(term) { return nil }
        return try parsedTest(of: term).flatMap { namedKey(of: $0, term: term) }
    }

    /// The test of the first term of one form, as the parser of the registry
    /// reads the form. Each placeholder gets an example value first.
    ///
    /// - Parameter term: The form, with no backticks.
    /// - Returns: The test, or `nil` for a form with no term.
    /// - Throws: `SearchQueryError` for a form that does not parse.
    static func parsedTest(of term: String) throws -> FoundationModelsMetadataRegistry.SearchQuery.Test? {
        let concrete = term.replacing("<date>", with: exampleDate).replacing(/<[^>]*>/, with: exampleValue)
        let query = try FoundationModelsMetadataRegistry.SearchQuery(parsing: concrete, timeZone: parseTimeZone)
        return query.expression.terms.first?.test
    }

    /// Tells if the test of a form names no key: a word, a phrase, or a test
    /// of the example value that replaces a `<key>` placeholder.
    ///
    /// - Parameter test: The test of the form.
    /// - Returns: `true` for a test that names no key.
    static func namesNoKey(_ test: FoundationModelsMetadataRegistry.SearchQuery.Test) -> Bool {
        switch test {
        case .word, .phrase:
            true
        case .field(let key, _), .isTrue(let key), .isNotTrue(let key):
            key.lowercased() == exampleValue
        case .dates, .reference:
            false
        }
    }

    /// The sentences of a text of the syntax, each one with its end mark.
    ///
    /// - Parameter text: The text.
    /// - Returns: The sentences.
    static func sentences(of text: String) -> Set<String> {
        Set(text.split(separator: sentenceBreak).map { String($0.hasSuffix(sentenceEnd) ? $0 : $0 + sentenceEnd) })
    }

    /// The key that the test of one parsed term names.
    ///
    /// - Parameters:
    ///   - test: The test of the term.
    ///   - term: The text of the term. A plain word is a key of the list of
    ///     the keys.
    /// - Returns: The key, or `nil` for a phrase.
    static func namedKey(of test: FoundationModelsMetadataRegistry.SearchQuery.Test, term: String) -> NamedKey? {
        switch test {
        case .field(let key, _), .isTrue(let key), .isNotTrue(let key):
            NamedKey(key: key.lowercased(), isDateTerm: false)
        case .dates(let key, _):
            NamedKey(key: key.lowercased(), isDateTerm: true)
        case .reference:
            NamedKey(key: referenceKey, isDateTerm: false)
        case .word:
            NamedKey(key: term.lowercased(), isDateTerm: false)
        case .phrase:
            nil
        }
    }

    // MARK: - The keys of the items

    /// The keys that items give: each key of their metadata, the id, and the
    /// key of a cross reference when an item has one.
    ///
    /// - Parameter metadata: The metadata of each item.
    /// - Returns: The keys, in lower case.
    static func keys(of metadata: [SearchMetadata]) -> Set<String> {
        let hasReference = metadata.contains { !$0.references.isEmpty }
        return Set(
            metadata.flatMap(\.values.keys) + [SearchMetadata.Key.id] + (hasReference ? [referenceKey] : []))
    }

    /// The keys of items that have a date as a value.
    ///
    /// - Parameter metadata: The metadata of each item.
    /// - Returns: The keys, in lower case.
    static func dateKeys(of metadata: [SearchMetadata]) -> Set<String> {
        Set(
            metadata.flatMap { item in
                item.values.filter { $0.value.contains(where: isDate) }.map(\.key)
            })
    }

    /// Tells if a value is a date.
    ///
    /// - Parameter value: The value.
    /// - Returns: `true` for a date.
    static func isDate(_ value: MetadataScalar) -> Bool {
        if case .date = value { return true }
        return false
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
            kind: .subagent, state: .working, parentID: ULID(), parent: .session(ULID()), origin: .tool,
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
