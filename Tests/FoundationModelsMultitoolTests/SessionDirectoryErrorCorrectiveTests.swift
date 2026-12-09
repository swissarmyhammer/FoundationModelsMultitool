// `SessionDirectoryErrorCorrectiveTests` — the corrective text and the code
// that the `sessions` tool and graph give for each error of the session
// directory that the fork (^xpaa2h9) and the import of a session brought.

import Foundation
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// The corrective and the code of the Trash, fork and import errors of the
/// session directory.
@Suite("SessionDirectoryErrorCorrectiveTests")
struct SessionDirectoryErrorCorrectiveTests {

    /// A fixed session id.
    private static let sessionID = ULID()

    /// A session in the Trash names the session and says that it is in the
    /// Trash.
    @Test func aTrashedSessionNamesTheSession() {
        let text = SessionsToolText.corrective(for: .trashedSession(Self.sessionID))

        #expect(text.contains(Self.sessionID.ulidString), "text was: \(text)")
        #expect(text.contains("in the Trash"), "text was: \(text)")
    }

    /// A cut out of range says that the cut is not in the history.
    @Test func aForkCutOutOfRangeSaysTheCutIsNotInTheHistory() {
        let text = SessionsToolText.corrective(for: .forkCutOutOfRange(.historyPosition(99)))

        #expect(text.contains("history"), "text was: \(text)")
    }

    /// A directory that cannot fork says so.
    @Test func aForkUnsupportedSaysTheServerCannotFork() {
        let text = SessionsToolText.corrective(for: .forkUnsupported)

        #expect(text.contains("cannot fork"), "text was: \(text)")
    }

    /// A directory that cannot import says so.
    @Test func anImportUnsupportedSaysTheServerCannotImport() {
        let text = SessionsToolText.corrective(for: .importUnsupported)

        #expect(text.contains("cannot import"), "text was: \(text)")
    }

    /// A directory that cannot import has the code of its refusal.
    @Test func anImportUnsupportedHasItsCode() {
        #expect(SessionsGraphResolver.refusalKind(of: .importUnsupported)?.rawValue == "IMPORT_UNSUPPORTED")
    }

    /// Each error of the Trash has the code of its refusal.
    @Test func eachTrashErrorHasItsCode() {
        #expect(SessionsGraphResolver.refusalKind(of: .trashedSession(Self.sessionID))?.rawValue == "TRASHED_SESSION")
        #expect(SessionsGraphResolver.refusalKind(of: .notInTrash(Self.sessionID))?.rawValue == "NOT_IN_TRASH")
    }

    /// Each new error has the code of its refusal.
    @Test func eachForkErrorHasItsCode() {
        #expect(
            SessionsGraphResolver.refusalKind(of: .forkCutOutOfRange(.lastCompletedTurn))?.rawValue
                == "FORK_CUT_OUT_OF_RANGE")
        #expect(SessionsGraphResolver.refusalKind(of: .forkUnsupported)?.rawValue == "FORK_UNSUPPORTED")
    }

    /// A mark of a message that the session did not get names the id, and
    /// is the `NOT_FOUND` of the toolkit in the endpoint.
    @Test func anUnknownMessageNamesTheIDAndIsNotFound() {
        let id = MailID()

        let text = SessionsToolText.corrective(for: .unknownMessage(id))

        #expect(text.contains(id.description), "text was: \(text)")
        #expect(SessionsGraphResolver.refusalKind(of: .unknownMessage(id)) == nil)
    }

    /// The forwarding fixture gives a mark to its backing directory, which
    /// refuses an id that names no message to the session.
    @Test func theForwardingDirectoryForwardsAMark() async throws {
        let backing = InMemorySessionDirectory()
        let session = SessionsToolFixtures.summary()
        backing.register(session)
        let id = MailID()

        await #expect(throws: SessionDirectoryError.unknownMessage(id)) {
            try await ForwardingSessionDirectory(backing: backing).markRead(.message(id), of: session.id)
        }
    }
}
