import MCP
import Testing

@testable import FoundationModelsMultitool

/// Tests of `ConnectedTransportRecord` — the weak references of the record
/// (card ^ztp2d25).
///
/// The record holds each instance that connected, with a weak reference. Thus
/// the record keeps no instance alive. An entry whose instance is gone stays
/// only until the next `hasConnected(_:)` or `recordConnect(of:)`, which
/// removes it. Thus the record does not grow without end.
///
/// Each case uses a record of its own, and not the record of the process. At
/// the same time, the other tests connect servers that write the record of
/// the process. Thus its number of entries is not known.
///
/// No case waits for a time. Swift releases an instance when its last strong
/// reference goes, thus the release is done when that assignment returns.
@Suite("ConnectedTransportRecord")
struct ConnectedTransportRecordTests {
    /// The number of entries of a record that holds one live instance.
    private static let oneEntry = 1

    /// The number of entries of a record with no live instance.
    private static let noEntries = 0

    @Test("an instance that is alive stays in the record")
    func anInstanceThatIsAliveStaysInTheRecord() async {
        let record = ConnectedTransportRecord()
        let transport = InMemoryTransport()
        await record.recordConnect(of: transport)

        _ = await record.hasConnected(InMemoryTransport())

        #expect(await record.count == Self.oneEntry)
        withExtendedLifetime(transport) {}
    }

    @Test("an instance that every holder released leaves the record at the next hasConnected")
    func aReleasedInstanceLeavesTheRecordAtTheNextRead() async throws {
        let record = ConnectedTransportRecord()
        var transport: InMemoryTransport? = InMemoryTransport()
        await record.recordConnect(of: try #require(transport))
        transport = nil

        _ = await record.hasConnected(InMemoryTransport())

        #expect(await record.count == Self.noEntries)
    }
}
