// The gate of a call on the composed schema (M3b of the unified namespace;
// Extras SHARED-SURFACES, "The unified namespace", part 5; the half of
// Multitool, sections 4 and 5).
//
// The composer runs a pre-pass before any group runs, all or nothing:
// 1. the folder hook of the host, for every call that has a session;
// 2. the scope of each group selection: `UNKNOWN_GROUP` for a group that the
//    session does not have, and `SESSION_REQUIRED` for a `sessionFolder`
//    group with no session;
// 3. `GraphQLGate.check` on each package document, with the viewer, the
//    checks and the child-run flag of the call, and the group path of each
//    root field of the document.
// Only when no step denies does any group run.

import FoundationModelsExtras

/// What the gate pre-pass of one call on the composed schema reads, besides the viewer and the session of the call.
///
/// The gate has no default: each caller states each of its four parts, also when it is empty, so a host that forgets
/// one does not run a child run as a root run, or a call with no rule check. The pre-pass also runs the rules of the
/// marks of each package: for example, a call with no viewer (a model) cannot select a field that only a person can
/// select.
public struct ComposedGraphQLGate: Sendable {
    /// The checks of each root field of a package document that runs an operation, for example the deny rules.
    public var checks: [any GraphQLFieldCheck]

    /// `true` when the call runs in a child agent run: a field that only the parent can select then gives
    /// `CHILD_RUN`.
    public var isChildRun: Bool

    /// The groups that the session of the call has, or `nil` when the call can select each group of the schema. A
    /// group selection of a group that is not in the set gives `UNKNOWN_GROUP`. A host gives the groups of the
    /// tools that the agent selection of the session keeps, and its own groups.
    public var sessionGroups: Set<String>?

    /// The hook of the host that checks that the viewer can see the folder of the session of the call, or `nil` for
    /// no hook. It runs for every call that has a session.
    public var folderCheck: (any GroupFolderCheck)?

    /// Makes a gate.
    ///
    /// Each parameter has no default: the caller states it.
    ///
    /// - Parameters:
    ///   - checks: The checks of each root field that runs an operation, or `[]` for none.
    ///   - isChildRun: `true` when the call runs in a child agent run.
    ///   - sessionGroups: The groups that the session of the call has, or `nil` for each group.
    ///   - folderCheck: The folder hook of the host, or `nil` for no hook.
    public init(
        checks: [any GraphQLFieldCheck], isChildRun: Bool, sessionGroups: Set<String>?,
        folderCheck: (any GroupFolderCheck)?
    ) {
        self.checks = checks
        self.isChildRun = isChildRun
        self.sessionGroups = sessionGroups
        self.folderCheck = folderCheck
    }

    /// The gate of a composed endpoint that runs no call on its own gate: the endpoint that the doctor composes, and
    /// the endpoint of the `graphql` tool. Each call of the `graphql` tool states its own gate
    /// (``ComposedGraphQLEndpoint/with(session:gate:)``). If a call ran on this gate, it fails closed: the session has
    /// no group, so each group selection gives `UNKNOWN_GROUP`.
    static let refusingEachGroup = ComposedGraphQLGate(
        checks: [], isChildRun: false, sessionGroups: [], folderCheck: nil)
}

/// The hook of a host that checks that the viewer of a call can see the folder of the session of the call, before
/// any rule of that session is read.
public protocol GroupFolderCheck: Sendable {
    /// Checks the folder of the session of a call, for one group of the call.
    ///
    /// The composer calls the hook for every call that has a session, before the scope check, the gate and the root
    /// of `search`. It calls it one time for each group that the call selects or that `search` can search,
    /// whatever the scope of the group, and one time for the endpoint `sah` when the call selects no group. So the
    /// group can be one that the session does not have. The denial of the hook is the whole response, with no text
    /// about the groups or the rules of the session. Give a denial that does not tell that the session exists, for
    /// example `NOT_FOUND`.
    ///
    /// - Parameters:
    ///   - group: The name of a group of the call, for example `files`, or `sah` when the call selects no group.
    ///   - session: The session of the call.
    ///   - viewer: The viewer of the call, or `nil` for the agent of the session itself.
    /// - Returns: The denial, or `nil` when the call can go on.
    func checkFolder(group: String, session: String, viewer: GraphQLViewer?) async -> GraphQLFieldDenial?
}

/// A refusal of the scope of a group by the gate pre-pass of the composed schema. No group of the call runs.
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
