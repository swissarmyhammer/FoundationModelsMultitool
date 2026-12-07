// `SessionsSearchVisibilityTests` — a search tells an external client nothing
// about a session that it cannot see: the answer is the answer of a server
// that does not have the session.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool

/// A searcher that finds each of its sessions with three hits, and pages after
/// its filter, as the searcher of a host does.
private struct PagingSearcher: SessionTranscriptSearcher {
    /// The number of hits of each session.
    private static let hitCount = 3

    /// The sessions of the index, in the order of the results.
    let indexed: [SessionSummary]

    /// The id of the external session that a search with no session filter
    /// finds.
    static let externalID = "a1"

    func search(_ request: SessionSearchRequest) async throws -> SessionSearchPage {
        let found = indexed.filter { session in
            (request.sessions?.contains(session.id) ?? true) && (request.session ?? session.id) == session.id
        }
        let offset = try request.cursor.map { try #require(Int($0)) } ?? 0
        let count = request.session == nil ? found.count : found.isEmpty ? 0 : Self.hitCount
        let next = offset + request.limit
        let sessions = request.session == nil ? Array(found.dropFirst(offset).prefix(request.limit)) : found
        let givesExternal = request.sessions == nil && request.session == nil && request.cursor == nil
        return SessionSearchPage(
            sessions: sessions.map { SessionSearchResult(session: $0.id, score: 1, hitCount: Self.hitCount, hits: []) },
            nextCursor: next < count ? String(next) : nil,
            unavailableFolders: sessions.map(\.workingDirectory),
            externalSessions: givesExternal
                ? [ExternalSessionSearchResult(session: external, score: 1, field: nil)] : [])
    }

    /// The external session, with a continuation for each session of the
    /// index.
    private var external: ExternalSessionSummary {
        var external = ExternalSessionSummary(
            source: "codex", sourceID: Self.externalID, path: "a1.jsonl", size: 1,
            modified: SessionsToolFixtures.fixedDate, state: .read)
        external.continuedSessions = indexed.map { session in
            ExternalSessionContinuation(sessionID: session.id, createdAt: session.createdAt)
        }
        return external
    }
}

/// The tests of the search of an external client.
@Suite("SessionsSearchVisibilityTests")
struct SessionsSearchVisibilityTests {
    private typealias Fixtures = SessionsToolFixtures

    /// The folder of the hidden sessions, which the server cannot read.
    private static let hiddenFolder = URL(fileURLWithPath: "/work/hidden")

    /// The session of the client.
    private static let owned = Fixtures.summary(title: "owned")

    /// The sessions that the client cannot see.
    private static let hidden = [Fixtures.summary(folder: hiddenFolder), Fixtures.summary(folder: hiddenFolder)]

    /// Sessions that the client sees through ``owned``: a recorded session, an
    /// archived session, and a child of a recorded session.
    private static let reachable: [SessionSummary] = {
        let recorded = recordedSession(startedBy: owned.id)
        var archived = Fixtures.summary(title: "archived", startedBy: owned.id)
        archived.isLive = false
        archived.state = .archived
        let child = Fixtures.summary(title: "child", kind: .subagent, parentID: recorded.id)
        return [recorded, archived, child]
    }()

    /// A recorded session.
    ///
    /// - Parameter starter: The session that started it.
    /// - Returns: The session.
    private static func recordedSession(startedBy starter: ULID) -> SessionSummary {
        var recorded = Fixtures.summary(title: "recorded", startedBy: starter)
        recorded.isLive = false
        return recorded
    }

    /// Runs a search of an external client.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of `searchSessions` but the query.
    ///   - sessions: The sessions of the server.
    ///   - ownedSessions: The sessions that the client owns. The default is
    ///     only ``owned``.
    ///   - reads: The counter of the reads of the directory, or `nil`.
    /// - Returns: The `data` of the response as JSON, and its codes.
    /// - Throws: What the endpoint throws.
    private static func answer(
        to arguments: String, of sessions: [SessionSummary], owning ownedSessions: [SessionSummary] = [owned],
        reads: SessionDirectoryReads? = nil
    ) async throws -> [String] {
        let backing = InMemorySessionDirectory()
        sessions.forEach(backing.register)
        let directory = ForwardingSessionDirectory(backing: backing, reads: reads)
        let reply = try await GraphQLReply.run(
            """
            {
              searchSessions(query: "retry"\(arguments)) {
                nextCursor unavailableFolders results { session { id } score hitCount }
                externalSessions { session { sourceId continuedSessions { id } } }
              }
            }
            """,
            viewer: .external(owning: Set(ownedSessions.map(\.id.ulidString))),
            on: SessionsGraph.endpoint(of: directory, searcher: PagingSearcher(indexed: sessions)))
        let data = try JSONSerialization.data(withJSONObject: try #require(reply.data), options: .sortedKeys)
        return [String(decoding: data, as: UTF8.self)] + reply.codes + reply.messages
    }

    /// The arguments of the searches.
    static let searches = [
        ", session: \"\(hidden[0].id.ulidString)\", first: 1",
        ", session: \"\(hidden[0].id.ulidString)\", first: 1, after: \"1\"",
        ", session: \"\(owned.id.ulidString)\", first: 1",
        ", first: 1", ", first: 1, after: \"1\"", ", folder: \"/work/hidden\", first: 1", "",
    ]

    @Test("an external client gets the answer of a server that does not have the hidden sessions", arguments: searches)
    func aHiddenSessionChangesNothing(_ arguments: String) async throws {
        let withHidden = try await Self.answer(to: arguments, of: Self.hidden + [Self.owned])
        let without = try await Self.answer(to: arguments, of: [Self.owned])

        #expect(withHidden == without)
        #expect(withHidden.count == 1)
    }

    @Test("an external client that can see no session gets the answer of an empty server", arguments: searches)
    func aClientWithNoSessionLearnsNothing(_ arguments: String) async throws {
        let withHidden = try await Self.answer(to: arguments, of: Self.hidden + [Self.owned], owning: [])
        let without = try await Self.answer(to: arguments, of: [], owning: [])

        #expect(withHidden == without)
        #expect(withHidden.count == 1)
    }

    @Test("a search finds the recorded session, the archived session and the child that the client can see")
    func theSearchFindsTheReachableSessions() async throws {
        let sessions = Self.hidden + [Self.owned] + Self.reachable
        let answer = try await Self.answer(to: "", of: sessions).joined()

        for session in Self.reachable {
            #expect(answer.contains(session.id.ulidString), "\(session.title ?? "")")
            let hits = try await Self.answer(to: ", session: \"\(session.id.ulidString)\"", of: sessions).joined()
            #expect(hits.contains(session.id.ulidString), "\(session.title ?? "")")
        }
    }

    @Test("the number of directory reads of a search does not increase with the number of sessions")
    func theReadsDoNotIncrease() async throws {
        var counts: [Int] = []
        for size in [1, 40] {
            let starters = (0..<size).map { _ in Self.recordedSession(startedBy: Self.owned.id) }
            let started = starters.map { Self.recordedSession(startedBy: $0.id) }
            let reads = SessionDirectoryReads()
            let answer = try await Self.answer(
                to: ", first: 100", of: [Self.owned] + starters + started, reads: reads
            ).joined()

            #expect(started.allSatisfy { answer.contains($0.id.ulidString) })
            counts.append(reads.count)
        }

        #expect(counts.first == counts.last, "reads: \(counts)")
    }

    @Test("the first page of a search still gives the sessions of other agents and the session of the client")
    func theSearchStillFindsTheVisibleSessions() async throws {
        let answer = try await Self.answer(to: ", first: 1", of: Self.hidden + [Self.owned]).joined()

        #expect(answer.contains(Self.owned.id.ulidString))
        #expect(answer.contains(PagingSearcher.externalID))
    }
}
