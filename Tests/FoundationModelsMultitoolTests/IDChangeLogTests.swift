import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The change log of the `files` and the `mcpServers` endpoints: Extras
/// `KeyedChangeLog`, whose keys are the ids of a change (card ^442p8ys).
@Suite("IDChangeLog")
struct IDChangeLogTests {
    /// The events that a client gets after a cursor: the kept changes, in the
    /// order of the appends.
    ///
    /// - Parameters:
    ///   - log: The log.
    ///   - cursor: The cursor to resume after.
    ///   - count: The count of the kept changes to read.
    /// - Returns: The events.
    /// - Throws: The error of the stream.
    private static func events(of log: IDChangeLog, after cursor: String, count: Int) async throws -> [ChangedIDs] {
        var iterator = await log.changes(after: cursor, for: .trusted).makeAsyncIterator()
        var events: [ChangedIDs] = []
        for _ in 0..<count {
            events.append(try #require(try await iterator.next()).event)
        }
        return events
    }

    @Test("a change stays while it is the newest change of one of its ids")
    func aChangeStaysForItsNewestID() async throws {
        let log = IDChangeLog()
        let cursor = try await log.cursor(for: .trusted)
        let both = ChangedIDs(added: ["a", "b"])
        let onlyA = ChangedIDs(changed: ["a"])
        await log.append(both)
        await log.append(onlyA)

        #expect(try await Self.events(of: log, after: cursor, count: 2) == [both, onlyA])
    }

    @Test("a change goes away when each of its ids has a newer change")
    func aChangeGoesWithItsLastID() async throws {
        let log = IDChangeLog()
        let cursor = try await log.cursor(for: .trusted)
        let onlyA = ChangedIDs(changed: ["a"])
        let onlyB = ChangedIDs(changed: ["b"])
        await log.append(ChangedIDs(added: ["a", "b"]))
        await log.append(onlyA)
        await log.append(onlyB)

        #expect(try await Self.events(of: log, after: cursor, count: 2) == [onlyA, onlyB])
    }

    @Test("a change with no id stores nothing: the cursor stays")
    func aChangeWithNoIDStoresNothing() async throws {
        let log = IDChangeLog()
        let cursor = try await log.cursor(for: .trusted)

        await log.append(ChangedIDs())

        #expect(try await log.cursor(for: .trusted) == cursor)
    }

    @Test("an id that a change adds and removes counts one time")
    func anIDTwiceInOneChangeCountsOneTime() async throws {
        let log = IDChangeLog()
        let cursor = try await log.cursor(for: .trusted)
        let addedAndRemoved = ChangedIDs(added: ["a"], removed: ["a"])
        let later = ChangedIDs(changed: ["a"])
        await log.append(addedAndRemoved)
        await log.append(later)

        #expect(try await Self.events(of: log, after: cursor, count: 1) == [later])
    }
}
