// The text of the `show share`, `add share`, `edit share` and `remove share`
// operations of the `sessions` tool: their answers and their correctives
// (D208 (k)).
//
// The answer gives the link and the state of the share, never the content:
// the tool never reads the snapshot of a share.

import Foundation
import ULID

extension SessionsToolText {
    /// The name of the UI command that shares a session, which the
    /// corrective of a server that cannot share names.
    static let shareUICommand = "Share Session…"

    /// The corrective of a share operation on a server whose host gives no
    /// sharer.
    static let noSharer = """
        This server cannot share a session: its host gives no session sharer. Nothing was shared. The user can \
        share a session with the command \(shareUICommand) of the Session menu.
        """

    /// The answer of `show share`, `add share` and `edit share`: what the
    /// call did, and the link and the state of the share.
    ///
    /// The call can ask that anyone with the link can open the share. If the share stays private,
    /// the answer tells why. A share of the session exists and keeps its access. The answer
    /// compares the request with the result, and adds no field.
    ///
    /// - Parameters:
    ///   - share: The share.
    ///   - id: The shared session.
    ///   - change: What the call did to the share.
    ///   - askedAnyoneWithLink: The access that the call asked for, or `nil` when it asked for none.
    /// - Returns: The answer, which has no content of the session.
    static func shareAnswer(
        _ share: SessionShare, of id: ULID, change: SessionShareChange, askedAnyoneWithLink: Bool? = nil
    ) -> String {
        let answer = "\(changeSentence(change, of: id)) \(shareState(share))"
        guard askedAnyoneWithLink == true, !share.anyoneWithLink else {
            return answer
        }
        return "\(answer) \(stayedPrivate)"
    }

    /// The sentence of a share that stays private when a call asked that anyone with the link can
    /// open it. A share of the session exists, and its access does not change (TestudoApp 77e3a438).
    static let stayedPrivate = """
        This session already has a private share that only invited people can open, so its access \
        did not change. To let anyone with the link open it, remove the share and add it again, or \
        change it with the command \(shareUICommand) of the Session menu. Do not repeat this call.
        """

    /// The answer of `remove share`.
    ///
    /// - Parameter id: The session.
    /// - Returns: The answer.
    static func sharingStopped(_ id: ULID) -> String {
        """
        Stopped the share of session \(id.ulidString). Its link opens nothing now. Copies that people saved stay.
        """
    }

    /// The corrective of `show share`, `edit share` and `remove share` on a
    /// session that has no share.
    ///
    /// - Parameter id: The session.
    /// - Returns: The corrective, which names `add share`.
    static func notShared(_ id: ULID) -> String {
        """
        Session \(id.ulidString) has no share. Nothing changed. To share it, use \(AddShare.opString).
        """
    }

    /// The corrective of `add share` on a session that has a share: the
    /// link and the state of that share.
    ///
    /// - Parameters:
    ///   - share: The share that the session has.
    ///   - id: The session.
    /// - Returns: The corrective, which names `edit share`.
    static func shareExists(_ share: SessionShare, of id: ULID) -> String {
        """
        Session \(id.ulidString) has a share already. Nothing changed. To change its options or to take a new \
        snapshot, use \(EditShare.opString). \(shareState(share))
        """
    }

    /// The corrective of a sharer that failed at one step.
    ///
    /// Only a failed new share tells not to share again: the sharer can fail
    /// after it made the link, and a second call then makes a second link that
    /// no operation can stop. A read, an update and a stop make no link, so
    /// they can be tried again.
    ///
    /// - Parameters:
    ///   - id: The session.
    ///   - step: What the failed call of the sharer did.
    ///   - error: The error of the sharer.
    /// - Returns: The corrective, which names the error and what to do next.
    static func shareFailed(_ id: ULID, step: SessionSharerStep, error: any Error) -> String {
        switch step {
        case .read:
            singleLine(
                "The read of the share of session \(id) failed: \(error: error). Nothing changed. Try the call again.")
        case .share:
            singleLine(
                """
                The share of session \(id) failed: \(error: error). Do not call \(own: AddShare.opString) again: \
                the link can exist, and a second call can make a second link. Ask the user to look at the share with \
                the command \(own: shareUICommand) of the Session menu.
                """)
        case .update:
            singleLine(
                """
                The update of the share of session \(id) failed: \(error: error). The link did not change, and the \
                shared copy can be old. Try \(own: EditShare.opString) again.
                """)
        case .stop:
            singleLine(
                """
                The stop of the share of session \(id) failed: \(error: error). The link can still open the session. \
                Try \(own: RemoveShare.opString) again, or ask the user to stop the share with the command \
                \(own: shareUICommand) of the Session menu.
                """)
        }
    }

    /// The first sentence of a share answer: what the call did.
    ///
    /// - Parameters:
    ///   - change: What the call did to the share.
    ///   - id: The session.
    /// - Returns: The sentence.
    private static func changeSentence(_ change: SessionShareChange, of id: ULID) -> String {
        switch change {
        case .shown:
            "The share of session \(id.ulidString)."
        case .new:
            "Shared session \(id.ulidString)."
        case .updated:
            "Updated the share of session \(id.ulidString)."
        }
    }

    /// The link and the state of a share.
    ///
    /// - Parameter share: The share.
    /// - Returns: One sentence for each fact of the state.
    static func shareState(_ share: SessionShare) -> String {
        let access = share.anyoneWithLink ? "anyone with the link" : "only the invited people"
        return singleLine(
            """
            Link: \(word: share.url.absoluteString). Who can open it: \(own: access). \
            Thoughts: \(own: inShare(share.options.includeThoughts)). \
            Tool output: \(own: inShare(share.options.includeToolOutput)). \
            Updated: \(share.updatedAt).
            """)
    }

    /// The words that tell whether a part of the session is in the share.
    ///
    /// - Parameter isIncluded: True when the part is in the share.
    /// - Returns: The words.
    private static func inShare(_ isIncluded: Bool) -> String {
        isIncluded ? "in the share" : "not in the share"
    }
}

/// What one call of the sharer does. A failed call gives the corrective of
/// its step (``SessionsToolText/shareFailed(_:step:error:)``).
enum SessionSharerStep: CaseIterable, Sendable {
    /// A read of the share that a session has.
    case read

    /// A new share, which makes a new link.
    case share

    /// An update of the shared copy, with the same link.
    case update

    /// A stop of the share, which removes the link.
    case stop
}
