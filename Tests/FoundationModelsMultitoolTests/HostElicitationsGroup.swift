import FoundationModelsExtras
import GraphQL

@testable import FoundationModelsMultitool

/// The group `elicitations` of a fake host, for the cases of `MultiTool.Builder.withGraphQLGroup(_:)`: a group that no tool
/// of this package gives, with the standard fields of the noun `elicitation`, the extra mutation `answer`, and the
/// standard feed `elicitationsChanged`.
///
/// The host gives the group scope `.server`: the elicitations of all sessions are one list, and the link to a session is
/// the plain field `sessionId`.
struct HostElicitationsEndpoint: GraphQLEndpoint {
    /// The SDL of the package: the standard types of the noun `elicitation` (`ElicitationPage`,
    /// `EmptyTrashElicitationsInput`), the item with its plain `sessionId`, and the feed.
    static let sdl = """
        type Query {
          elicitations(first: Int = 10, after: String): ElicitationPage!
          elicitation(id: ID!): Elicitation
          cursor: String!
        }

        type Mutation {
          answer(input: AnswerElicitationInput!): Elicitation!
          emptyTrash(input: EmptyTrashElicitationsInput!): EmptyTrashElicitationsPayload!
        }

        type Subscription {
          changes(after: String): ElicitationChange!
        }

        type Elicitation {
          id: ID!
          sessionId: ID!
          state: String!
        }

        type ElicitationPage {
          items: [Elicitation!]!
          nextCursor: String
        }

        type ElicitationChange {
          cursor: String!
          id: ID!
          event: String!
        }

        input AnswerElicitationInput {
          id: ID!
          action: String!
        }

        input EmptyTrashElicitationsInput {
          olderThanDays: Int
        }

        type EmptyTrashElicitationsPayload {
          count: Int!
        }
        """

    /// The response of the list query: one open elicitation of the session `s1`.
    static let listResponse =
        #"{"data":{"list":{"items":[{"id":"e1","sessionId":"s1","state":"open"}],"nextCursor":null}}}"#

    /// The response of the mutation `answer`.
    static let answerResponse = #"{"data":{"answer":{"id":"e1","state":"answered"}}}"#

    /// The one event of the feed.
    static let openedEvent = #"{"data":{"elicitationsChanged":{"cursor":"1","id":"e1","event":"opened"}}}"#

    /// The name of the group.
    static let groupName = "elicitations"

    /// The name of the package.
    let name = HostElicitationsEndpoint.groupName

    /// The version of the schema.
    var version = "1"

    /// The scope of the endpoint: server-wide.
    let scope = GraphQLEndpointScope.server

    /// The schema in SDL.
    let schema = sdl

    /// The name hints of the package: none.
    let nameHints: [String: String] = [:]

    /// The documents that the endpoint ran, in the order of the runs.
    let documents = RecordedTexts()

    /// The sessions that the host closure of the group got, in the order of its calls.
    let sessions = RecordedSessions()

    /// The `elicitations` group over a new endpoint: `list`, `show` and `cursor`; `emptyTrash`; the extra mutation
    /// `answer`; and the feed `elicitationsChanged`.
    ///
    /// - Parameters:
    ///   - sdl: The SDL of the package. The default is ``sdl``.
    ///   - scope: The scope of the group. The default is server-wide.
    ///   - version: The version of the endpoint. The default is `1`.
    /// - Returns: The group, and the endpoint that records its runs.
    static func group(
        sdl: String = HostElicitationsEndpoint.sdl, scope: GraphQLEndpointScope = .server, version: String = "1"
    ) -> (group: GraphQLCatalogGroup, endpoint: HostElicitationsEndpoint) {
        var endpoint = HostElicitationsEndpoint()
        endpoint.version = version
        let recorded = endpoint
        let group = GraphQLCatalogGroup(
            name: groupName, scope: scope, sdl: sdl,
            standardFields: GraphQLCatalogGroup.Fields(
                query: [
                    GraphQLCatalogGroup.Standard.list: "elicitations", GraphQLCatalogGroup.Standard.show: "elicitation",
                    GraphQLCatalogGroup.Standard.cursor: "cursor",
                ],
                mutation: [GraphQLCatalogGroup.Standard.emptyTrash: "emptyTrash"]),
            extraFields: GraphQLCatalogGroup.Fields(mutation: ["answer": "answer"]),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: groupName),
            descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: groupName),
            endpoint: { session in
                recorded.sessions.append(session)
                return recorded
            })
        return (group, recorded)
    }

    /// Records the document, and gives the response of the query or the mutation.
    func execute(
        query: String, variables _: [String: Map], operationName _: String?, viewer _: GraphQLViewer?
    ) async throws -> String {
        documents.append(query)
        return query.hasPrefix("mutation") ? Self.answerResponse : Self.listResponse
    }

    /// Records the document, and gives the one event of the feed.
    func subscribe(
        query: String, variables _: [String: Map], operationName _: String?, viewer _: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        documents.append(query)
        return AsyncThrowingStream { continuation in
            continuation.yield(Self.openedEvent)
            continuation.finish()
        }
    }
}

/// The sessions that a test closure got, behind a lock. `nil` is a call with no session.
final class RecordedSessions: Sendable {
    /// The sessions, in the order of the records. Each element is the session of one call.
    private let sessions = RecordedTexts()

    /// The marker that stands for a call with no session in ``sessions``.
    private static let noSession = "<none>"

    /// The sessions now: the id of a session, or `nil` for a call with no session.
    var current: [String?] {
        sessions.current.map { text in text == Self.noSession ? nil : text }
    }

    /// Records the session of one call.
    ///
    /// - Parameter session: The session id, or `nil`.
    func append(_ session: String?) {
        sessions.append(session ?? Self.noSession)
    }
}
