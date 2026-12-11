import FoundationModelsExtras
import GraphQL

@testable import FoundationModelsMultitool

/// The SDL texts and the groups of the static composition cases of
/// ``ComposedGraphQLSchemaTests``.
///
/// No package gives a group yet, so each case uses the groups of this file.
/// The static cases read only the SDL of a group, so the endpoint of each
/// group is a stub that runs no document.
enum ComposedGraphQLSchemaFixtures {
    /// The endpoint of each static group: a `GraphQLEndpoint` that only
    /// describes itself. No case runs a document, so each run gives an empty
    /// response.
    struct StubEndpoint: GraphQLEndpoint {
        /// The name of the endpoint.
        let name: String

        /// The version of the schema of the endpoint.
        let version: String

        /// The scope of the endpoint.
        let scope: GraphQLEndpointScope

        /// The schema of the endpoint in SDL.
        let schema = "type Query { ping: String }"

        /// The name hints of the endpoint: none.
        let nameHints: [String: String] = [:]

        /// Gives an empty response: no case runs a document.
        func execute(
            query _: String,
            variables _: [String: Map],
            operationName _: String?,
            viewer _: GraphQLViewer?
        ) async throws -> String {
            "{}"
        }

        /// Gives a stream that ends at once: no case subscribes.
        func subscribe(
            query _: String,
            variables _: [String: Map],
            operationName _: String?,
            viewer _: GraphQLViewer?
        ) async throws -> AsyncThrowingStream<String, Error> {
            AsyncThrowingStream { continuation in continuation.finish() }
        }
    }

    /// The description of the package root field `notes`.
    static let notesFieldDescription = "The notes, page by page."

    /// The description of the `EmptyTrashPayload` type in the `notes` SDL.
    static let notesPayloadDescription = "What an empty of the Trash of notes did."

    /// The SDL of the `notes` package: queries, mutations and two feeds.
    static let notesSDL = """
        type Query {
          \"\"\"\(notesFieldDescription)\"\"\"
          notes(first: Int = 10, after: String): NotePage!
          note(id: ID!): Note
          cursor: String!
        }

        type Mutation {
          addNote(input: AddNoteInput!): Note!
          trashNote(input: TrashNoteInput!): Note
          emptyTrash: EmptyTrashPayload!
        }

        type Subscription {
          changes(after: String): NoteChange!
          pins(after: String): NoteChange!
        }

        type Note {
          id: ID!
          title: String!
        }

        type NotePage {
          items: [Note!]!
          nextCursor: String
        }

        type NoteChange {
          cursor: String!
          id: ID!
        }

        input AddNoteInput {
          title: String!
        }

        input TrashNoteInput {
          id: ID!
        }

        \"\"\"\(notesPayloadDescription)\"\"\"
        type EmptyTrashPayload {
          count: Int!
          ids: [ID!]!
        }
        """

    /// The SDL of the `tags` package. Its `EmptyTrashPayload` is the same as
    /// the one of `notes`, with another description.
    static let tagsSDL = """
        type Query {
          tags(first: Int): [Tag!]!
        }

        type Mutation {
          addTag(name: String!): Tag!
          emptyTrash: EmptyTrashPayload!
        }

        type Tag {
          name: String!
        }

        \"\"\"What an empty of the Trash of tags did.\"\"\"
        type EmptyTrashPayload {
          ids: [ID!]!
          count: Int!
        }
        """

    /// The SDL of a `tags` package whose `EmptyTrashPayload` has another
    /// field than the one of `notes`.
    static let clashingTagsSDL = """
        type Query {
          tags: [String!]!
        }

        type EmptyTrashPayload {
          count: Int!
        }
        """

    /// The SDL of a package with only queries.
    static let readOnlySDL = """
        type Query {
          labels: [String!]!
        }
        """

    /// The SDL of a package with a type of the name of the query type of the
    /// `notes` group.
    static let groupTypeNameSDL = """
        type Query {
          labels: NotesQuery
        }

        type NotesQuery {
          count: Int!
        }
        """

    /// The SDL of a package of the group `notes` with a type of the name of the query type of its own group.
    static let ownGroupTypeNameSDL = """
        type Query {
          labels: NotesQuery
        }

        type NotesQuery {
          count: Int!
        }
        """

    /// The SDL of a package whose query root type is `RootQuery`, and which has another type named `Query`.
    static let remappedRootSDL = """
        schema {
          query: RootQuery
        }

        type RootQuery {
          labels: Query
        }

        type Query {
          count: Int!
        }
        """

    /// The SDL of a package whose type `Label` gets its field `name` from a type extension.
    static let extendedTypeSDL = """
        type Query {
          labels: [Label!]!
        }

        type Label {
          id: ID!
        }

        extend type Label {
          name: String!
        }
        """

    /// The SDL of a package with the type `Label` and no extension of it.
    static let unextendedTypeSDL = """
        type Query {
          marks: [Label!]!
        }

        type Label {
          id: ID!
        }
        """

    /// The SDL of a package whose root field `labels` is in an extension of the query type.
    static let extendedRootSDL = """
        type Query {
          count: Int!
        }

        extend type Query {
          labels: [String!]!
        }
        """

    /// An SDL text that does not build: a field names a type that the text
    /// does not define.
    static let brokenSDL = """
        type Query {
          labels: Label
        }
        """

    /// The `notes` group: `list`, `show` and `cursor`, `add`, `trash` and
    /// `emptyTrash`, and the feeds `notesChanged` and `notesPins`.
    static let notes = group(
        "notes", sdl: notesSDL,
        fields: GraphQLCatalogGroup.Fields(
            query: [
                GraphQLCatalogGroup.Standard.list: "notes", GraphQLCatalogGroup.Standard.show: "note",
                GraphQLCatalogGroup.Standard.cursor: "cursor",
            ],
            mutation: [
                GraphQLCatalogGroup.Standard.add: "addNote", GraphQLCatalogGroup.Standard.trash: "trashNote",
                GraphQLCatalogGroup.Standard.emptyTrash: "emptyTrash",
            ]),
        feeds: GraphQLCatalogGroup.feeds(ofGroup: "notes", extraFeeds: ["pins"]))

    /// The `tags` group: `list`, `add` and `emptyTrash`, and no feed.
    static let tags = group(
        "tags", sdl: tagsSDL,
        fields: GraphQLCatalogGroup.Fields(
            query: [GraphQLCatalogGroup.Standard.list: "tags"],
            mutation: [
                GraphQLCatalogGroup.Standard.add: "addTag", GraphQLCatalogGroup.Standard.emptyTrash: "emptyTrash",
            ]),
        feeds: [:])

    /// A test group over a stub endpoint.
    ///
    /// - Parameters:
    ///   - name: The name of the group.
    ///   - sdl: The static SDL of the package.
    ///   - fields: The standard fields of the group.
    ///   - extraFields: The fields of the group that are not standard.
    ///   - feeds: The feeds of the group.
    /// - Returns: The group.
    static func group(
        _ name: String, sdl: String, fields: GraphQLCatalogGroup.Fields,
        extraFields: GraphQLCatalogGroup.Fields = GraphQLCatalogGroup.Fields(), feeds: [String: String] = [:]
    ) -> GraphQLCatalogGroup {
        let endpoint = StubEndpoint(name: name, version: "1", scope: .server)
        return GraphQLCatalogGroup(
            name: name, scope: .server, sdl: sdl, standardFields: fields, extraFields: extraFields, feeds: feeds,
            fieldMarks: .none, descriptions: descriptions(of: name), endpoint: { _ in endpoint })
    }

    /// The texts of a test group.
    ///
    /// - Parameter name: The name of the group.
    /// - Returns: The texts.
    static func descriptions(of name: String) -> GraphQLCatalogGroup.Descriptions {
        GraphQLCatalogGroup.Descriptions(
            queryType: "The queries of \(name).", mutationType: "The mutations of \(name).",
            field: "The group \(name).")
    }
}
