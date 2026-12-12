// The scope of a call on the composed schema (M3b of the unified namespace;
// Extras SHARED-SURFACES, "The unified namespace", part 5; the half of
// Multitool, sections 4 and 5).
//
// The composer checks the scope of each group selection before any group runs,
// all or nothing: `UNKNOWN_GROUP` for a group that the session does not have,
// and `SESSION_REQUIRED` for a `sessionFolder` group with no session. Only when
// no selection is refused does any group run. A call is not checked field by
// field: a rule of the host sees the whole call as one event of the session
// (`MultiTool.Builder.withInnerCallCheck(_:)`).

import FoundationModelsExtras

/// What the scope check of one call on the composed schema reads, besides the session of the call.
///
/// The gate has no default: each caller states its part, also when it is empty.
public struct ComposedGraphQLGate: Sendable {
    /// The groups that the session of the call has, or `nil` when the call can select each group of the schema. A
    /// group selection of a group that is not in the set gives `UNKNOWN_GROUP`. A host gives the groups of the
    /// tools that the agent selection of the session keeps, and its own groups.
    public var sessionGroups: Set<String>?

    /// Makes a gate.
    ///
    /// - Parameter sessionGroups: The groups that the session of the call has, or `nil` for each group.
    public init(sessionGroups: Set<String>?) {
        self.sessionGroups = sessionGroups
    }

    /// The gate of a composed endpoint that runs no call on its own gate: the endpoint that the doctor composes, and
    /// the endpoint of the `graphql` tool. Each call of the `graphql` tool states its own gate
    /// (``ComposedGraphQLEndpoint/with(session:gate:)``). If a call ran on this gate, it fails closed: the session has
    /// no group, so each group selection gives `UNKNOWN_GROUP`.
    static let refusingEachGroup = ComposedGraphQLGate(sessionGroups: [])
}

/// A refusal of the scope of a group by the scope check of the composed schema. No group of the call runs.
public enum ComposedGraphQLRefusal: CodedError, Hashable {
    /// The code of ``unknownGroup(group:sessionGroups:)``.
    public static let unknownGroupCode = "UNKNOWN_GROUP"

    /// The code of ``sessionRequired(groupPath:)``.
    public static let sessionRequiredCode = "SESSION_REQUIRED"

    /// The call selects a group that the session does not have. `sessionGroups` are the groups of the session.
    case unknownGroup(group: String, sessionGroups: Set<String>)

    /// The call selects a `sessionFolder` group and has no session. `groupPath` is the path of the group
    /// selection, for example `query.files`.
    case sessionRequired(groupPath: String)

    /// The code of the refusal.
    public var code: String {
        switch self {
        case .unknownGroup: Self.unknownGroupCode
        case .sessionRequired: Self.sessionRequiredCode
        }
    }

    /// What is wrong, and what the caller can do.
    public var message: String {
        switch self {
        case .unknownGroup(let group, let sessionGroups):
            "The session has no group \(group). "
                + (sessionGroups.isEmpty
                    ? "The session has no group."
                    : "The groups of the session are: " + sessionGroups.sorted().joined(separator: ", ") + ".")
        case .sessionRequired(let groupPath):
            "\(groupPath) reads the folder of a session. Send the call with a session."
        }
    }
}
