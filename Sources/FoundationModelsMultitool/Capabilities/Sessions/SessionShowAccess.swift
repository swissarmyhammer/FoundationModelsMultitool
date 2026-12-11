// `SessionShowAccess` — which sessions the answer of a running call can show
// (card ^xybq31d).
//
// The checks of the host run before a call, with the arguments of the call. An
// answer can then be about sessions that no argument names: a reference that
// names more than one session answers with each match. The title and the folder
// of a match are what `show session` gives. So the call asks each check of the
// host about `show session` of that match (`ReadAccess`), and shows them only
// when each check allows it.

import Foundation
import FoundationModelsExtras
import ULID

/// The question about `show session` of one session.
enum SessionShowAccess {
    /// Tells if the running call can show a session as `show session` does.
    ///
    /// - Parameter session: The session.
    /// - Returns: `true` when each check allows it, also when no check sees the
    ///   call.
    static func canShow(_ session: ULID) async -> Bool {
        await ReadAccess.allows(
            ReadAccess.Request(
                path: showPath, toolName: SessionsTool.toolName, operation: showDescriptor,
                endpoint: SessionsGraph.endpointName, field: showField, groupPath: showGroupPath,
                argumentsJSON: ArgumentsObject.json(["id": session.ulidString])))
    }

    /// The path of the verb that shows a session in a snippet.
    private static let showPath = "sessions.show"

    /// The root field of the endpoint that shows a session.
    private static let showField = "session"

    /// The path of that field in the one namespace.
    private static let showGroupPath = "query.sessions.show"

    /// The declaration of `show session`, from the `sessions` tool over an
    /// empty directory, which runs no operation.
    private static let showDescriptor = GraphQLToolFieldMarks.descriptor(
        ShowSession.opString,
        of: GraphQLToolFieldMarks.describingTool {
            try SessionsTool.makeOperationTool(context: SessionsToolContext(directory: InMemorySessionDirectory()))
        })
}
