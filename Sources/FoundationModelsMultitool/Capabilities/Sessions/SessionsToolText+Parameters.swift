// The texts of the parameters that several operations of the `sessions` tool
// have.
//
// The schema of the tool has one property for each name. A parameter with one
// text has only that text. A parameter with different texts has each text with
// the names of its operations, which costs tokens in each session. So an
// operation has its own text only when its behavior is different.

import FoundationModelsExtras

extension SessionsToolText {
    /// The `limit` guide of `list sessions` and `read session`.
    static let itemLimit = """
        Optional. The most items to give: 1 to \(SessionsToolInput.maximumListLimit). The default is \
        \(SessionQuery.defaultLimit).
        """

    /// The `offset` guide of a read of messages.
    static let messageOffset = """
        Optional. The number of the first message to give, from 1. Do not give it with fromTurn or turns.
        """

    /// The `thoughts` guide of a read and of an export.
    static let includedThoughts = "Optional. True to include the thoughts of the agent. The default is false."

    /// The `message` guide of a message to a session, also of the first one.
    static let messageText = "The full text of the message. The receiver sees only this text."

    /// The `title` guide of an operation that can have no title.
    static let optionalTitle = "Optional. The title of the session."

    /// The `tags` guide of `add session` and `edit session`.
    static let fullTagList = """
        Optional. The full list of the tags of the session after the call. An empty list is no tags.
        """

    /// The `folder` guide of an operation that finds sessions.
    static let foundFolder = """
        Optional. The absolute path of the working folder of the sessions, or . for the folder of your session. \
        ~ expands. The default is each folder.
        """

    /// The `source` guide of an operation on one external session or on one
    /// index.
    static let requiredSource = "The source agent: claude-code or codex."

    /// The `source` guide of an operation that finds external sessions.
    static let optionalSource = "Optional. " + requiredSource + " The default is each source."

    /// The `id` guide of an operation on an external session.
    static let externalSessionReference = "The id of the session that `list external sessions` gives."
}
