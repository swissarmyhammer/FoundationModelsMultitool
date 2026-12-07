import FoundationModelsExtras
import Synchronization

@testable import FoundationModelsMultitool

/// The access source of a fake host, which a case changes between two events.
/// It knows only the external client of the tests.
final class ChangingSessionAccess: SessionAccessSource {
    /// The ids of the sessions of the client now.
    private let sessionIDs: Mutex<Set<String>>

    /// The number of the reads of the endpoint.
    private let readCount = Mutex(0)

    /// The number of the reads of the endpoint until now.
    var reads: Int {
        readCount.withLock { $0 }
    }

    /// Makes the source.
    ///
    /// - Parameter sessionIDs: The sessions that the client has first.
    init(_ sessionIDs: Set<String>) {
        self.sessionIDs = Mutex(sessionIDs)
    }

    /// Changes the sessions of the client.
    ///
    /// - Parameter sessionIDs: The sessions that the client has now.
    func set(_ sessionIDs: Set<String>) {
        self.sessionIDs.withLock { $0 = sessionIDs }
    }

    /// The viewer that the client gives at the start of a call now.
    var viewer: GraphQLViewer {
        .external(owning: sessionIDs.withLock { $0 })
    }

    /// The sessions of the external client of the tests, and the empty set for
    /// a different client.
    func sessions(ofClient clientID: String) -> Set<String> {
        readCount.withLock { $0 += 1 }
        return clientID == GraphQLViewer.externalClientId ? sessionIDs.withLock { $0 } : []
    }
}
