// `SessionsSearchPortTests` — the search is correct with a host that does not
// read `SessionSearchRequest.includesExternalSessions` yet, and with a host
// that obeys it.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// A searcher that finds each session of its two lists.
private struct TwoListSearcher: SessionTranscriptSearcher {
    /// The sessions of this server, in the order of the results.
    let own: [SessionSummary]

    /// The sessions of other agents, in the order of the results.
    let external: [ExternalSessionSummary]

    /// True for a host that obeys
    /// ``SessionSearchRequest/includesExternalSessions``. False for a host that
    /// gives the external sessions only on a first page with no session filter,
    /// and whose cursor is for the own sessions only.
    let obeysField: Bool

    func search(_ request: SessionSearchRequest) async throws -> SessionSearchPage {
        guard let offset = request.cursor.map({ Int($0) }) ?? 0 else {
            throw SessionSearchError.invalidCursor(request.cursor ?? "")
        }
        let found = own.filter { session in
            (request.sessions?.contains(session.id) ?? true) && (request.session ?? session.id) == session.id
        }
        let isFirstUnfiltered = request.sessions == nil && request.session == nil && request.cursor == nil
        let givesExternal = obeysField ? request.includesExternalSessions : isFirstUnfiltered
        let externalLimit = obeysField ? request.limit : ExternalSessionSearchResult.maximumCount
        let next = offset + request.limit
        let count = max(found.count, obeysField && givesExternal ? external.count : 0)
        return SessionSearchPage(
            sessions: found.dropFirst(offset).prefix(request.limit).map {
                SessionSearchResult(session: $0.id, score: 1, hitCount: 0, hits: [])
            },
            nextCursor: next < count ? String(next) : nil, unavailableFolders: [],
            externalSessions: (givesExternal ? external : []).dropFirst(offset).prefix(externalLimit).map {
                ExternalSessionSearchResult(session: $0, score: 1, field: nil)
            })
    }
}

/// The tests of the two forms of a host.
@Suite("SessionsSearchPortTests")
struct SessionsSearchPortTests {
    private typealias Fixtures = SessionsToolFixtures

    /// The tag of the first owned session.
    private static let tag = "review"

    /// The sessions that the external client owns.
    private static let owned = [Fixtures.summary(tags: [tag]), Fixtures.summary(), Fixtures.summary()]

    /// The sessions that the external client cannot see.
    private static let hidden = [Fixtures.summary(tags: [tag]), Fixtures.summary()]

    /// The sessions of other agents: more than the own sessions, so the list
    /// ends later.
    private static let external = (0..<7).map { index in
        ExternalSessionSummary(
            source: "codex", sourceID: "external-\(index)", path: "\(index).jsonl", size: 1,
            modified: Fixtures.fixedDate, state: .read)
    }

    /// Who makes a search.
    enum Caller: String, CaseIterable, Sendable {
        /// The agent.
        case agent
        /// A device of the user.
        case device
        /// An external client that owns ``owned``.
        case externalClient

        /// The viewer of the call.
        var viewer: GraphQLViewer? {
            switch self {
            case .agent: nil
            case .device: GraphQLViewer(clientId: "device", trust: .userDevice)
            case .externalClient: .external(owning: Set(owned.map(\.id.ulidString)))
            }
        }

        /// The ids of the own sessions that the caller can see.
        var visible: [String] {
            (self == .externalClient ? owned : hidden + owned).map(\.id.ulidString)
        }
    }

    /// One page of the endpoint.
    private struct Page: Equatable {
        /// The ids of the own sessions.
        let own: [String]

        /// The ids of the external sessions.
        let external: [String]

        /// The cursor of the next page.
        let nextCursor: String?
    }

    /// Makes a directory and a searcher over the fixed sessions.
    ///
    /// - Parameter obeysField: True for a host that obeys the field.
    /// - Returns: The directory and the searcher.
    private static func server(obeysField: Bool) -> (InMemorySessionDirectory, TwoListSearcher) {
        let directory = InMemorySessionDirectory()
        (hidden + owned).forEach(directory.register)
        return (directory, TwoListSearcher(own: hidden + owned, external: external, obeysField: obeysField))
    }

    /// Runs one search of the endpoint.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of `searchSessions`.
    ///   - caller: The caller.
    ///   - obeysField: True for a host that obeys the field.
    /// - Returns: The page.
    /// - Throws: What the endpoint throws, or an error for a refusal.
    private static func page(_ arguments: String, by caller: Caller, obeysField: Bool) async throws -> Page {
        let (directory, searcher) = server(obeysField: obeysField)
        let reply = try await GraphQLReply.run(
            """
            {
              searchSessions(\(arguments)) {
                nextCursor results { session { id } } externalSessions { session { sourceId } }
              }
            }
            """,
            viewer: caller.viewer, on: SessionsGraph.endpoint(of: directory, searcher: searcher))
        let page = try reply.object("searchSessions")
        let ids = { (list: String, key: String) throws -> [String] in
            try #require(page[list] as? [[String: Any]]).map { row in
                try #require((row["session"] as? [String: Any])?[key] as? String)
            }
        }
        return Page(
            own: try ids("results", "id"), external: try ids("externalSessions", "sourceId"),
            nextCursor: page["nextCursor"] as? String)
    }

    /// Reads each page of a search.
    ///
    /// - Parameters:
    ///   - caller: The caller.
    ///   - obeysField: True for a host that obeys the field.
    /// - Returns: The pages.
    /// - Throws: What ``page(_:by:obeysField:)`` throws.
    private static func pages(of caller: Caller, obeysField: Bool) async throws -> [Page] {
        var pages = [try await page(#"query: "retry", first: 2"#, by: caller, obeysField: obeysField)]
        while let cursor = pages.last?.nextCursor, pages.count <= external.count {
            pages.append(
                try await page(
                    #"query: "retry", first: 2, after: "\#(cursor)""#, by: caller, obeysField: obeysField))
        }
        return pages
    }

    @Test("a first page with room for each result is the same from the two hosts", arguments: Caller.allCases)
    func theFirstPageIsTheSame(_ caller: Caller) async throws {
        let old = try await Self.page(#"query: "retry", first: 10"#, by: caller, obeysField: false)
        let new = try await Self.page(#"query: "retry", first: 10"#, by: caller, obeysField: true)

        #expect(old == Page(own: caller.visible, external: Self.external.map(\.sourceID), nextCursor: nil))
        #expect(new == old)
    }

    @Test("the pages give each result one time from the two hosts", arguments: Caller.allCases, [false, true])
    func eachResultComesOneTime(_ caller: Caller, _ obeysField: Bool) async throws {
        let pages = try await Self.pages(of: caller, obeysField: obeysField)

        #expect(pages.count > 1)
        #expect(pages.last?.nextCursor == nil)
        #expect(pages.flatMap(\.own) == caller.visible)
        #expect(pages.flatMap(\.external) == Self.external.map(\.sourceID))
        #expect(pages.dropFirst().contains { !$0.external.isEmpty } == obeysField)
    }

    @Test(
        "a search with a filter gives no external session from the two hosts", arguments: Caller.allCases,
        [
            #"query: "retry #review""#, #"query: "retry agent:none""#, #"query: "retry folder:/work/none""#,
            #"query: "retry", session: "\#(owned[0].id.ulidString)""#,
            #"query: "retry @\#(owned[0].id.ulidString)""#,
        ])
    func aFilterGivesNoExternalSession(_ caller: Caller, _ arguments: String) async throws {
        let old = try await Self.page(arguments, by: caller, obeysField: false)
        let new = try await Self.page(arguments, by: caller, obeysField: true)

        #expect(old.external == [])
        #expect(new == old)
        #expect(Set(new.own).isSubset(of: caller.visible))
    }

    @Test("the tool gives the same answer from the two hosts", arguments: ["", #", "folder": "/work/none""#])
    func theToolGivesTheSameAnswer(_ folder: String) async throws {
        var answers: [String] = []
        for obeysField in [false, true] {
            let (directory, searcher) = Self.server(obeysField: obeysField)
            answers.append(
                try await SessionsTool(directory: directory, searcher: searcher).call(
                    arguments: GeneratedContent(json: #"{"op": "search sessions", "query": "retry"\#(folder)}"#)))
        }

        #expect(answers.first == answers.last)
        #expect(answers.allSatisfy { $0.contains("external-0") == folder.isEmpty }, "answers: \(answers)")
    }

    @Test("a coded request with no includesExternalSessions asks for no external session")
    func aRequestWithNoKeyDecodes() throws {
        let request = SessionSearchRequest(
            query: try SessionSearchQuery(parsing: "retry", timeZone: .gmt), sessions: [ULID()],
            includeArchived: true, preferredFolder: Fixtures.workingFolder, session: ULID(), limit: 3, cursor: "c",
            includesExternalSessions: true)
        let data = try JSONEncoder().encode(request)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["includesExternalSessions"] = nil
        var expected = request
        expected.includesExternalSessions = false

        #expect(try JSONDecoder().decode(SessionSearchRequest.self, from: data) == request)
        #expect(
            try JSONDecoder().decode(
                SessionSearchRequest.self, from: JSONSerialization.data(withJSONObject: object)) == expected)
    }
}
