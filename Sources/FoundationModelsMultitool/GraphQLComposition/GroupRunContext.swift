// The context of one run of a document on the composed schema (M3 of the
// unified namespace): the viewer and the session of the call, and what the
// package documents of the run gave back besides their data.
//
// A call runs the document two times (M3b). The planning run writes the
// package document of each group selection and runs no package. The gate
// pre-pass checks those documents. Only then does the delegating run send the
// checked documents to their packages.

import FoundationModelsExtras
import GraphQL
import Synchronization

/// The context of one run of a document on the composed schema.
///
/// Make a new context for each run, so that the errors and the extensions of
/// one call do not go into the response of a different call.
final class GroupRunContext: Sendable {
    /// What the resolver of the root field of a group does in a run.
    enum Phase: Sendable {
        /// The resolver writes the package document of its group selection, keeps it as a plan, and runs no
        /// package.
        case planning

        /// The resolver sends the checked package document of its group selection, by the response key of the
        /// group.
        case delegating([String: GroupDelegation])
    }


    /// What the package documents of one group selection gave back besides their data.
    struct Collected: Sendable {
        /// The errors, with their paths in the composed response.
        var errors: [GraphQLError] = []

        /// The warnings, each message after the name of its group.
        var warnings: [ResponseWarning] = []

        /// The notices for the person, each in the path of its selection (``GroupSelectionPlan/noticePath``).
        var notices: [PersonNotice] = []

        /// The other keys of the `extensions` of the packages, by the response key of the group selection, for
        /// `extensions.groups.<response key>.<key>`.
        var extensions: [(responseKey: String, keys: [String: Map])] = []
    }

    /// The owner of the groups of the schema that runs. The resolvers of the root fields of the groups read the
    /// groups from it: the composed schemas of equal groups share one schema, so the schema holds no owner.
    let owner: ComposedGraphQLOwner

    /// The client that makes the call, or `nil` for the agent of the session itself.
    let viewer: GraphQLViewer?

    /// The session of the call, or `nil` when the call has no session. The endpoint resolver of each group gets it.
    let session: String?

    /// The alias of the `__typename` that each package document of the run asks under an interface or a union
    /// type: a name that no response key of the composed document has.
    let typenameAlias: String

    /// What the resolver of the root field of a group does in this run.
    let phase: Phase

    /// The plan of each group selection of a planning run, by the response key of the group.
    private let plans = Mutex<[String: GroupSelectionPlan]>([:])

    /// What each group selection gave back, by the response key of the group. The root query fields run at the same
    /// time, so a lock guards the table.
    private let collected: Mutex<[String: Collected]>

    /// The request of each selection of the root field `search` of a planning run, by its response key.
    private let searchRequests = Mutex<[String: UnifiedSearchRequest]>([:])

    /// The result of each selection of the root field `search` of a delegating run, by its response key.
    private let searchResults: [String: FoundationModelsExtras.SearchResult]

    /// Makes the context of one call.
    ///
    /// - Parameters:
    ///   - owner: The owner of the groups of the schema that runs.
    ///   - viewer: The client that makes the call, or `nil`.
    ///   - session: The session of the call, or `nil`.
    ///   - typenameAlias: The alias of the `__typename` that the package documents ask.
    ///   - phase: What the resolver of the root field of a group does in this run.
    ///   - searches: The outcome of each selection of the root field `search`, by its response key, for a delegating
    ///     run. The run gives each result, and the response gets the warnings, the notices and the other `extensions`
    ///     keys of each one under its response key. The default has none.
    init(
        owner: ComposedGraphQLOwner, viewer: GraphQLViewer?, session: String?, typenameAlias: String, phase: Phase,
        searches: [String: UnifiedSearchOutcome] = [:]
    ) {
        self.owner = owner
        self.viewer = viewer
        self.session = session
        self.typenameAlias = typenameAlias
        self.phase = phase
        searchResults = searches.mapValues(\.result)
        collected = Mutex(
            Dictionary(
                uniqueKeysWithValues: searches.map { key, outcome in
                    (
                        key,
                        Collected(
                            warnings: outcome.warnings, notices: outcome.notices,
                            extensions: [(key, outcome.extensions)])
                    )
                }))
    }

    /// Keeps the request of one selection of the root field `search` of a planning run.
    ///
    /// - Parameter request: The request.
    func keep(_ request: UnifiedSearchRequest) {
        searchRequests.withLock { requests in requests[request.responseKey] = request }
    }

    /// Gives the request of each selection of the root field `search` of a planning run, in the order of the
    /// response keys.
    ///
    /// - Parameter keys: The response keys of the composed data, in the order of the document.
    /// - Returns: The requests, in that order.
    func searchRequests(inOrderOf keys: [String]) -> [UnifiedSearchRequest] {
        let table = searchRequests.withLock { requests in requests }
        return keys.compactMap { key in table[key] }
    }

    /// Gives the result of one selection of the root field `search` of a delegating run.
    ///
    /// - Parameter key: The response key of the selection.
    /// - Returns: The result, or `nil` when the fan-out did not run the selection.
    func searchResult(underKey key: String) -> FoundationModelsExtras.SearchResult? {
        searchResults[key]
    }

    /// Keeps the plan of one group selection of a planning run.
    ///
    /// - Parameter plan: The plan.
    func keep(_ plan: GroupSelectionPlan) {
        plans.withLock { plans in plans[plan.responseKey] = plan }
    }

    /// Gives the plan of each group selection of a planning run, in the order of the response keys of the groups.
    ///
    /// - Parameter keys: The response keys of the composed data, in the order of the document.
    /// - Returns: The plans, in that order.
    func plans(inOrderOf keys: [String]) -> [GroupSelectionPlan] {
        let table = plans.withLock { plans in plans }
        return keys.compactMap { key in table[key] }
    }

    /// Keeps the errors, the warnings, the notices and the other `extensions` keys of one package response, under the
    /// response key of its group.
    ///
    /// - Parameters:
    ///   - response: The package response.
    ///   - key: The response key of the group in the composed document, for example `mine`.
    ///   - group: The name of the group, for example `notes`.
    ///   - noticePath: The path of the notices of the selection (``GroupSelectionPlan/noticePath``), for example
    ///     `mutation.notes.trash`.
    func collect(_ response: PackageResponse, underGroupKey key: String, ofGroup group: String, noticePath: String) {
        collected.withLock { collected in
            collected[key, default: Collected()].errors += response.errors(under: [key])
            collected[key, default: Collected()].warnings += response.warnings(inGroup: group)
            collected[key, default: Collected()].notices += response.notices(inPath: noticePath)
            collected[key, default: Collected()].extensions.append((key, response.extensions))
        }
    }

    /// Gives what each group selection gave back, in the order of the response keys of the groups.
    ///
    /// - Parameter keys: The response keys of the composed data, in the order of the document. A group whose key is
    ///   not there, for example because the data is `null`, comes after them, in the order of the keys.
    /// - Returns: The errors, the warnings, the notices and the other `extensions` keys of each group, in that order.
    func collected(inOrderOf keys: [String]) -> Collected {
        let table = collected.withLock { collected in collected }
        let order = keys.filter { key in table[key] != nil } + table.keys.filter { key in !keys.contains(key) }.sorted()
        let groups = order.compactMap { key in table[key] }
        return Collected(
            errors: groups.flatMap(\.errors), warnings: groups.flatMap(\.warnings), notices: groups.flatMap(\.notices),
            extensions: groups.flatMap(\.extensions))
    }
}

/// The plan of one group selection or of one feed: its group, and the package document that the composer wrote
/// for it.
struct GroupSelectionPlan: Sendable {
    /// The response key of the group selection or of the feed in the composed document, for example `mine`.
    let responseKey: String

    /// The group.
    let group: GraphQLCatalogGroup

    /// The operation of the composed document: a query, a mutation, or a subscription for a feed.
    let operation: OperationType

    /// The path of the group selection, for example `mutation.notes`, or of the feed, for example
    /// `subscription.notesChanged`.
    let groupPath: String

    /// The package document, or `nil` when the selection asks nothing of the package, for example only
    /// `__typename`.
    let document: PackageDocument?

    /// The path of each root field of the package document in the one namespace, by its response key, for example
    /// `mutation.notes.trash`.
    let fieldPaths: [String: String]

    /// The path of the notices for the person of the selection (D78 (c)): the path of its field, for example
    /// `mutation.notes.trash`, when the selection has exactly one field of the group (also with two aliases of that
    /// field), and else the path of the group, for example `mutation.notes`. A response of a package does not tell
    /// which field noted a notice, so a selection with two fields gives the path of the group.
    var noticePath: String {
        let paths = Set(fieldPaths.values)
        guard paths.count == 1, let fieldPath = paths.first else {
            return groupPath
        }
        return fieldPath
    }

    /// Makes the plan of one group selection: the path of each root field is the path of the group, then the field
    /// of the group.
    ///
    /// - Parameters:
    ///   - responseKey: The response key of the group in the composed document.
    ///   - group: The group.
    ///   - operation: The operation of the composed document.
    ///   - document: The package document, or `nil` when the selection asks nothing of the package.
    init(responseKey: String, group: GraphQLCatalogGroup, operation: OperationType, document: PackageDocument?) {
        let groupPath = operation.rawValue + "." + group.name
        self.responseKey = responseKey
        self.group = group
        self.operation = operation
        self.groupPath = groupPath
        self.document = document
        fieldPaths = document?.groupFields.mapValues { field in groupPath + "." + field } ?? [:]
    }

    /// Makes the plan of one feed: a feed is a root field of `Subscription`, so its one root field has the path
    /// `subscription.<feed>`.
    ///
    /// - Parameters:
    ///   - responseKey: The response key of the feed in the composed document.
    ///   - feed: The name of the root field of the feed, for example `notesChanged`.
    ///   - group: The group of the feed.
    ///   - document: The package subscription document.
    init(
        feedUnderKey responseKey: String, named feed: String, of group: GraphQLCatalogGroup, document: PackageDocument
    ) {
        let groupPath = OperationType.subscription.rawValue + "." + feed
        self.responseKey = responseKey
        self.group = group
        operation = .subscription
        self.groupPath = groupPath
        self.document = document
        fieldPaths = [responseKey: groupPath]
    }
}

/// What the delegating run does for one checked group selection.
enum GroupDelegation: Sendable {
    /// The selection asks nothing of the package: its data is an empty object.
    case empty

    /// The selection sends its package document to the endpoint of its package. The notice path of the selection
    /// (``GroupSelectionPlan/noticePath``) goes on each notice of the response of a query or a mutation. A feed keeps
    /// no notice, so it does not read the path.
    case package(PackageDocument, any GraphQLEndpoint, noticePath: String)
}
