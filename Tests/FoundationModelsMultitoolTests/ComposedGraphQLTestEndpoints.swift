import FoundationModelsExtras
import Graphiti
import GraphQL
import Synchronization
import ULID

@testable import FoundationModelsMultitool

// The small Graphiti endpoints of the delegation cases of
// `ComposedGraphQLDelegationTests`: a `notes` package and a `tags` package,
// and the probe that records what each package saw. No package gives a group
// yet, so each case uses the groups of this file.

// MARK: - The probe

/// What the test packages of one case saw: each document and its variables,
/// each viewer, each write in its order, each session of an endpoint
/// resolver, and each completion token and session of the tool context in a
/// resolver.
final class CompositionProbe: Sendable {
    /// One document that a package endpoint ran.
    struct Run: Sendable {
        /// The name of the package.
        let package: String

        /// The document.
        let document: String

        /// The values of its variables.
        let variables: [String: Map]

        /// The viewer of the call.
        let viewer: GraphQLViewer?
    }

    /// The records, behind a lock: the resolvers of one document run in
    /// child tasks.
    private let records = Mutex(Records())

    /// The records of the probe.
    struct Records: Sendable {
        /// Each document that a package ran, in the order of the runs.
        var runs: [Run] = []

        /// Each write, as `<package>.<verb> <value>`, in the order of the writes.
        var writes: [String] = []

        /// The session of each call of an endpoint resolver of a group.
        var sessions: [String?] = []

        /// The completion token of `ToolContext.current` in each resolver that reads it.
        var completionTokens: [String?] = []

        /// The session of `ToolContext.current` in each resolver that reads it.
        var contextSessions: [ULID?] = []
    }

    /// The records now.
    var current: Records {
        records.withLock { records in records }
    }

    /// Records one change of the records.
    ///
    /// - Parameter change: The change.
    func record(_ change: (inout Records) -> Void) {
        records.withLock { records in change(&records) }
    }
}

// MARK: - The values of the packages

/// The interface of the `notes` package: a value with an id.
protocol CompositionNode: Sendable {
    /// The id of the value.
    var nodeID: String { get }
}

/// A note of the `notes` package.
struct CompositionNote: Codable, Sendable, CompositionNode {
    /// The id of the note.
    let id: String

    /// The title of the note.
    let title: String

    /// The kind of the note, a value of an enum type.
    var kind = CompositionNoteKind.plain

    /// The free data of the note, a value of the `JSON` scalar.
    var meta: Map = .null

    /// The time when the note was made, a value of the `DateTime` scalar.
    var created = DateTime(millisecondsSince1970: 0)

    /// The id of the note, for the `Node` interface.
    var nodeID: String { id }
}

/// The kind of a note.
enum CompositionNoteKind: String, Codable, CaseIterable, Sendable {
    /// A note of plain text.
    case plain = "PLAIN"

    /// A note with a list.
    case checklist = "CHECKLIST"
}

/// A folder of the `notes` package: a second type of the `Node` interface.
struct CompositionFolder: Codable, Sendable, CompositionNode {
    /// The id of the folder.
    let id: String

    /// The name of the folder.
    let name: String

    /// The id of the folder, for the `Node` interface.
    var nodeID: String { id }
}

/// A page of notes.
struct CompositionNotePage: Codable, Sendable {
    /// The notes of the page.
    let items: [CompositionNote]
}

/// One event of a feed of the `notes` package.
struct CompositionNoteChange: Codable, Sendable {
    /// The cursor of the event.
    let cursor: String

    /// The id of the note that changed.
    let id: String
}

/// A tag of the `tags` package.
struct CompositionTag: Codable, Sendable {
    /// The name of the tag.
    let name: String
}

/// The arguments `first` of a list.
struct CompositionFirstArguments: Codable, Sendable {
    /// The number of the items to give, or `nil` for each item.
    let first: Int?
}

/// The argument `id`.
struct CompositionIDArguments: Codable, Sendable {
    /// The id.
    let id: String
}

/// The argument `after` of a feed.
struct CompositionAfterArguments: Codable, Sendable {
    /// The cursor to start after, or `nil`.
    let after: String?
}

/// The input of `addNote`.
struct CompositionAddNoteInput: Codable, Sendable {
    /// The title of the new note.
    let title: String
}

/// The input of `addTag`.
struct CompositionAddTagInput: Codable, Sendable {
    /// The name of the new tag.
    let name: String
}

/// The input of `trashNote` and of `pinNote`.
struct CompositionNoteIDInput: Codable, Sendable {
    /// The id of the note.
    let id: String
}

/// The one argument `input` of a mutation.
struct CompositionInputArguments<Input: Codable & Sendable>: Codable, Sendable {
    /// The input.
    let input: Input
}

/// The context of one call of a test package.
struct CompositionContext: GraphQLRunContext {
    /// The key of the transaction of a call in `extensions`.
    static let transactionKey = "txn"

    /// The warnings of the call.
    let warnings = ResponseWarnings()

    /// The transaction of the call in `extensions.txn`, or `nil` for no `txn` key.
    let transaction: String?

    /// The client of the call, or `nil` for the agent.
    let viewer: GraphQLViewer?

    /// Gives `txn` when the call has a transaction.
    ///
    /// - Returns: The keys of `extensions`.
    func responseExtensions() async -> [String: Map] {
        transaction.map { transaction in [Self.transactionKey: .string(transaction)] } ?? [:]
    }
}

// MARK: - The notes package

/// The resolver of the `notes` package.
struct CompositionNotesResolver: Sendable {
    /// The notes of the package.
    static let notes = [
        CompositionNote(
            id: "n1", title: "One", kind: .checklist, meta: [1, nil],
            created: DateTime(millisecondsSince1970: createdMilliseconds)),
        CompositionNote(id: "n2", title: "Two"),
    ]

    /// The folders of the package.
    static let folders = [CompositionFolder(id: "f1", name: "Docs")]

    /// The time when the note `n1` was made, in milliseconds since 1970: 2026-12-08T00:00:00.000Z.
    static let createdMilliseconds: Int64 = 1_796_688_000_000

    /// The events of each feed of the package.
    static let events = [CompositionNoteChange(cursor: "1", id: "n1"), CompositionNoteChange(cursor: "2", id: "n2")]

    /// The noun of a note in the text of a notice for the person.
    static let noticeNoun = "note"

    /// The message of the warning of `pinNote`.
    static let pinWarning = "The note is pinned already."

    /// The code of the warning of `pinNote`.
    static let pinWarningCode = "ALREADY_PINNED"

    /// The cursor that `cursor` gives.
    static let cursor = "2"

    /// The probe of the case.
    let probe: CompositionProbe

    /// Resolves `Query.notes`: the first notes, and the completion token and the session of the tool context.
    func notes(context _: CompositionContext, arguments: CompositionFirstArguments) -> CompositionNotePage {
        probe.record { records in
            records.completionTokens.append(ToolContext.current?.completionToken)
            records.contextSessions.append(ToolContext.current?.sessionID)
        }
        return CompositionNotePage(items: Array(Self.notes.prefix(arguments.first ?? Self.notes.count)))
    }

    /// Resolves `Query.note`.
    func note(context _: CompositionContext, arguments: CompositionIDArguments) throws -> CompositionNote {
        try Self.note(withID: arguments.id)
    }

    /// Resolves `Query.node`: the note as a value of the `Node` interface.
    func node(context _: CompositionContext, arguments: CompositionIDArguments) throws -> (any CompositionNode)? {
        if let folder = Self.folders.first(where: { folder in folder.id == arguments.id }) {
            return folder
        }
        return try Self.note(withID: arguments.id)
    }

    /// Resolves `Query.cursor`.
    func cursor(context _: CompositionContext, arguments _: Graphiti.NoArguments) -> String {
        Self.cursor
    }

    /// Resolves `Mutation.addNote`, and records the write.
    func addNote(
        context _: CompositionContext, arguments: CompositionInputArguments<CompositionAddNoteInput>
    ) -> CompositionNote {
        probe.record { records in
            records.writes.append("notes.add \(arguments.input.title)")
            records.completionTokens.append(ToolContext.current?.completionToken)
        }
        return CompositionNote(id: "new-\(arguments.input.title)", title: arguments.input.title)
    }

    /// Resolves `Mutation.trashNote`, and notes the change for the person when the agent made it.
    func trashNote(
        context: CompositionContext, arguments: CompositionInputArguments<CompositionNoteIDInput>
    ) throws -> CompositionNote? {
        let note = try Self.note(withID: arguments.input.id)
        ResolverNotices.noteModelChange(
            viewer: context.viewer,
            PersonNotice(noun: Self.noticeNoun, itemID: note.id, itemName: note.title, kind: .movedToTrash))
        return note
    }

    /// Resolves `Mutation.pinNote`, with a warning.
    func pinNote(
        context: CompositionContext, arguments: CompositionInputArguments<CompositionNoteIDInput>
    ) async throws -> CompositionNote {
        await context.warnings.add(Self.pinWarning, code: Self.pinWarningCode)
        return try Self.note(withID: arguments.input.id)
    }

    /// Resolves the feeds `changes` and `pins`: the events of the package, then the end.
    func changes(
        context _: CompositionContext, arguments _: CompositionAfterArguments
    ) -> AsyncThrowingStream<CompositionNoteChange, Error> {
        AsyncThrowingStream { continuation in
            for event in Self.events {
                continuation.yield(event)
            }
            continuation.finish()
        }
    }

    /// Gives the note of an id.
    ///
    /// - Parameter id: The id.
    /// - Returns: The note.
    /// - Throws: `NOT_FOUND` when no note has the id.
    private static func note(withID id: String) throws -> CompositionNote {
        guard let note = notes.first(where: { note in note.id == id }) else {
            throw GraphQLToolkitError.notFound(kind: "note", id: id)
        }
        return note
    }
}

/// The Graphiti engine of the `notes` package.
struct CompositionNotesAPI: API {
    /// The schema, built once.
    static let builtSchema = Result { try makeSchema() }

    /// The root resolver.
    let resolver: CompositionNotesResolver

    /// The schema.
    let schema: Schema<CompositionNotesResolver, CompositionContext>

    /// Builds the schema of the package.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<CompositionNotesResolver, CompositionContext> {
        try SchemaBuilder(CompositionNotesResolver.self, CompositionContext.self)
            .addToolkitScalars()
            .add {
                Interface(CompositionNode.self, as: "Node") {
                    Field("id", at: \.nodeID)
                }
                Enum(CompositionNoteKind.self, as: "NoteKind") {
                    Value(.plain)
                    Value(.checklist)
                }
                Type(CompositionNote.self, as: "Note", interfaces: [CompositionNode.self]) {
                    Field("id", at: \.id)
                    Field("title", at: \.title)
                    Field("kind", at: \.kind)
                    Field("meta", at: \.meta)
                    Field("created", at: \.created)
                }
                Type(CompositionFolder.self, as: "Folder", interfaces: [CompositionNode.self]) {
                    Field("id", at: \.id)
                    Field("name", at: \.name)
                }
                Type(CompositionNotePage.self, as: "NotePage") {
                    Field("items", at: \.items)
                }
                Type(CompositionNoteChange.self, as: "NoteChange") {
                    Field("cursor", at: \.cursor)
                    Field("id", at: \.id)
                }
                Input(CompositionAddNoteInput.self, as: "AddNoteInput") {
                    InputField("title", at: \.title)
                }
                Input(CompositionNoteIDInput.self, as: "NoteIDInput") {
                    InputField("id", at: \.id)
                }
            }
            .addQuery {
                Field("notes", at: CompositionNotesResolver.notes) {
                    Argument("first", at: \.first)
                }
                .description("The first notes.")
                Field("note", at: CompositionNotesResolver.note) {
                    Argument("id", at: \.id)
                }
                Field("node", at: CompositionNotesResolver.node) {
                    Argument("id", at: \.id)
                }
                Field("cursor", at: CompositionNotesResolver.cursor)
            }
            .addMutation {
                Field("addNote", at: CompositionNotesResolver.addNote) {
                    Argument("input", at: \.input)
                }
                Field("trashNote", at: CompositionNotesResolver.trashNote) {
                    Argument("input", at: \.input)
                }
                Field("pinNote", at: CompositionNotesResolver.pinNote) {
                    Argument("input", at: \.input)
                }
            }
            .addSubscription {
                feed("changes")
                feed("pins")
            }
            .build()
    }

    /// A feed of the package over ``CompositionNotesResolver/changes(context:arguments:)``.
    ///
    /// - Parameter name: The name of the feed.
    /// - Returns: The feed.
    private static func feed(
        _ name: String
    ) -> SubscriptionField<
        CompositionNoteChange, CompositionNotesResolver, CompositionContext, CompositionNoteChange,
        CompositionAfterArguments, AsyncThrowingStream<CompositionNoteChange, Error>
    > {
        SubscriptionField(
            name,
            at: { (event: CompositionNoteChange) in
                { (_: CompositionContext, _: CompositionAfterArguments) async throws -> CompositionNoteChange in event }
            },
            atSub: CompositionNotesResolver.changes
        ) {
            Argument("after", at: \.after)
        }
    }
}

// MARK: - The tags package

/// The resolver of the `tags` package.
struct CompositionTagsResolver: Sendable {
    /// The tags of the package.
    static let tags = [CompositionTag(name: "red"), CompositionTag(name: "blue")]

    /// The probe of the case.
    let probe: CompositionProbe

    /// Resolves `Query.tags`.
    func tags(context _: CompositionContext, arguments: CompositionFirstArguments) -> [CompositionTag] {
        Array(Self.tags.prefix(arguments.first ?? Self.tags.count))
    }

    /// Resolves `Mutation.addTag`, and records the write.
    func addTag(
        context _: CompositionContext, arguments: CompositionInputArguments<CompositionAddTagInput>
    ) -> CompositionTag {
        probe.record { records in records.writes.append("tags.add \(arguments.input.name)") }
        return CompositionTag(name: arguments.input.name)
    }
}

/// The Graphiti engine of the `tags` package.
struct CompositionTagsAPI: API {
    /// The schema, built once.
    static let builtSchema = Result { try makeSchema() }

    /// The root resolver.
    let resolver: CompositionTagsResolver

    /// The schema.
    let schema: Schema<CompositionTagsResolver, CompositionContext>

    /// Builds the schema of the package.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<CompositionTagsResolver, CompositionContext> {
        try SchemaBuilder(CompositionTagsResolver.self, CompositionContext.self)
            .add {
                Type(CompositionTag.self, as: "Tag") {
                    Field("name", at: \.name)
                }
                Input(CompositionAddTagInput.self, as: "AddTagInput") {
                    InputField("name", at: \.name)
                }
            }
            .addQuery {
                Field("tags", at: CompositionTagsResolver.tags) {
                    Argument("first", at: \.first)
                }
            }
            .addMutation {
                Field("addTag", at: CompositionTagsResolver.addTag) {
                    Argument("input", at: \.input)
                }
            }
            .build()
    }
}

// MARK: - The endpoints

/// A test package endpoint over a Graphiti engine: it records each document
/// that it runs in the probe.
struct CompositionEndpoint<Engine: API & Sendable>: GraphQLEndpoint where Engine.ContextType == CompositionContext {
    /// The name of the package.
    let name: String

    /// The version of the schema.
    let version = "1"

    /// The scope of the endpoint.
    let scope = GraphQLEndpointScope.server

    /// The engine of the package.
    let engine: Engine

    /// The probe of the case.
    let probe: CompositionProbe

    /// The transaction of each call in `extensions.txn`, or `nil` for none.
    var transaction: String?

    /// The marks of the root fields of the package, which the gate reads.
    var fieldMarks = GraphQLFieldMarks.none

    /// The name hints of the package: none. The engine gets `[:]` too.
    let nameHints: [String: String] = [:]

    /// `true` when the endpoint gives its schema that runs the documents (``executableSchema``).
    var givesExecutableSchema = false

    /// The schema in SDL.
    var schema: String {
        engine.sdl
    }

    /// The schema that runs the documents, or `nil` for an endpoint with only the SDL.
    var executableSchema: GraphQLSchema? {
        givesExecutableSchema ? engine.schema.schema : nil
    }

    /// Runs one document, and records it.
    func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        probe.record { records in
            records.runs.append(Run(package: name, document: query, variables: variables, viewer: viewer))
        }
        return try await engine.respond(
            to: query, variables: variables, operationName: operationName, nameHints: [:],
            context: CompositionContext(transaction: transaction, viewer: viewer))
    }

    /// Starts one subscription, and records it.
    func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        probe.record { records in
            records.runs.append(Run(package: name, document: query, variables: variables, viewer: viewer))
        }
        return try await engine.subscribe(
            to: query, variables: variables, operationName: operationName, nameHints: [:],
            context: CompositionContext(transaction: transaction, viewer: viewer))
    }

    /// One run of the probe.
    typealias Run = CompositionProbe.Run
}

/// The groups of the delegation cases, over the test packages of one probe.
enum CompositionGroups {
    /// The `notes` group: `list`, `show`, `cursor` and the extra `node`; `add`, `trash` and the extra `pin`; the
    /// feeds `notesChanged` and `notesPins`.
    ///
    /// - Parameters:
    ///   - probe: The probe of the case.
    ///   - transaction: The transaction of each call of the package in `extensions.txn`, or `nil` for none.
    ///   - fieldMarks: The marks of the root fields of the package. The default is ``CompositionMarks/notes``: the
    ///     gate refuses a mutation with no operation mark (`UNMARKED_MUTATION`).
    ///   - declaresPin: `true` when the group declares `pin` as an extra field with its verb and its noun
    ///     (`GraphQLCatalogGroup.ExtraField`), and `false` when the hand map of extra fields holds it. The default is
    ///     `false`.
    /// - Returns: The group.
    /// - Throws: An error of the schema builder of the package.
    static func notes(
        probe: CompositionProbe, transaction: String? = nil, fieldMarks: GraphQLFieldMarks = CompositionMarks.notes,
        declaresPin: Bool = false
    ) throws -> GraphQLCatalogGroup {
        let endpoint = CompositionEndpoint(
            name: "notes",
            engine: CompositionNotesAPI(
                resolver: CompositionNotesResolver(probe: probe), schema: try CompositionNotesAPI.builtSchema.get()),
            probe: probe, transaction: transaction, fieldMarks: fieldMarks)
        return group(
            "notes", over: endpoint, probe: probe,
            fields: GraphQLCatalogGroup.Fields(
                query: [
                    GraphQLCatalogGroup.Standard.list: "notes", GraphQLCatalogGroup.Standard.show: "note",
                    GraphQLCatalogGroup.Standard.cursor: "cursor",
                ],
                mutation: [GraphQLCatalogGroup.Standard.add: "addNote", GraphQLCatalogGroup.Standard.trash: "trashNote"]
            ),
            extraFields: GraphQLCatalogGroup.Fields(
                query: ["node": "node"], mutation: declaresPin ? [:] : [pinField: pinPackageField]),
            declaredExtraFields: declaresPin
                ? [.init(root: .mutation, packageField: pinPackageField, verb: pinField, noun: "note")] : [],
            nameHints: [deleteHintKey: GraphQLCatalogGroup.Standard.trash],
            feeds: GraphQLCatalogGroup.feeds(ofGroup: "notes", extraFeeds: ["pins"]))
    }

    /// The name of the extra field `pin` of the `notes` group.
    static let pinField = "pin"

    /// The wrong name `delete` of a mutation of the `notes` group: the group gives the name hint `trash` for it.
    static let deleteField = "delete"

    /// The key of the name hint of ``deleteField``: a mutation of the group (`GraphQLCatalogGroup.nameHints`).
    static let deleteHintKey = "Mutation.\(deleteField)"

    /// The root field of the package of the extra field `pin` of the `notes` group.
    static let pinPackageField = "pinNote"

    /// The `tags` group: `list` and `add`, and no feed.
    ///
    /// - Parameter probe: The probe of the case.
    /// - Returns: The group.
    /// - Throws: An error of the schema builder of the package.
    static func tags(probe: CompositionProbe) throws -> GraphQLCatalogGroup {
        let endpoint = CompositionEndpoint(
            name: "tags",
            engine: CompositionTagsAPI(
                resolver: CompositionTagsResolver(probe: probe), schema: try CompositionTagsAPI.builtSchema.get()),
            probe: probe, transaction: nil, fieldMarks: CompositionMarks.tags)
        return group(
            "tags", over: endpoint, probe: probe,
            fields: GraphQLCatalogGroup.Fields(
                query: [GraphQLCatalogGroup.Standard.list: "tags"],
                mutation: [GraphQLCatalogGroup.Standard.add: "addTag"]),
            feeds: [:])
    }

    /// A group over a test endpoint, whose endpoint resolver records each session.
    ///
    /// - Parameters:
    ///   - name: The name of the group.
    ///   - endpoint: The endpoint of the package.
    ///   - probe: The probe of the case.
    ///   - fields: The standard fields.
    ///   - extraFields: The extra fields of the hand map.
    ///   - declaredExtraFields: The extra fields with their verbs and their nouns. The default has none.
    ///   - nameHints: The name hints of the group. The default has none.
    ///   - feeds: The feeds.
    /// - Returns: The group.
    private static func group(
        _ name: String, over endpoint: any GraphQLEndpoint, probe: CompositionProbe,
        fields: GraphQLCatalogGroup.Fields, extraFields: GraphQLCatalogGroup.Fields = GraphQLCatalogGroup.Fields(),
        declaredExtraFields: [GraphQLCatalogGroup.ExtraField] = [], nameHints: [String: String] = [:],
        feeds: [String: String]
    ) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: name, scope: .server, sdl: endpoint.schema, standardFields: fields, extraFields: extraFields,
            declaredExtraFields: declaredExtraFields, nameHints: nameHints, feeds: feeds, fieldMarks: .none,
            descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: name),
            endpoint: { session in
                probe.record { records in records.sessions.append(session) }
                return endpoint
            })
    }
}

// MARK: - A package with its own root type name

/// A package endpoint whose SDL names its query root type `RootQuery`. It records each document, gives the same
/// response for each one, and gives the events of ``events`` for each subscription.
struct RootNamedEndpoint: GraphQLEndpoint {
    /// The SDL of the package.
    static let sdl = """
        schema {
          query: RootQuery
          subscription: Subscription
        }

        type RootQuery {
          labels: [String!]!
        }

        type Subscription {
          changes: String!
        }
        """

    /// The response of the feed by default: one event with a transaction and a warning in `extensions`.
    static let eventWithExtensions =
        #"{"data":{"labelsChanged":"red"},"extensions":{"txn":"t1","warnings":[{"message":"Late.","code":"LATE"}]}}"#

    /// The name of the package.
    let name = "labels"

    /// The version of the schema.
    let version = "1"

    /// The scope of the endpoint.
    let scope = GraphQLEndpointScope.server

    /// The schema in SDL.
    let schema = sdl

    /// The name hints of the package: none.
    let nameHints: [String: String] = [:]

    /// The documents that the endpoint ran, in the order of the runs.
    let documents = RecordedTexts()

    /// The response of each query or mutation.
    var response = #"{"data":{"list":["red"]}}"#

    /// Gives the events of each subscription. The default gives ``eventWithExtensions``, then the end.
    var events: @Sendable () -> AsyncThrowingStream<String, Error> = {
        AsyncThrowingStream { continuation in
            continuation.yield(eventWithExtensions)
            continuation.finish()
        }
    }

    /// The `labels` group over this endpoint: `list`, and the feed `labelsChanged`.
    var group: GraphQLCatalogGroup {
        let endpoint = self
        return ComposedGraphQLSchemaFixtures.group(
            "labels", sdl: Self.sdl,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: "labels")
        ).with(endpoint: { _ in endpoint })
    }

    /// Records the document, and gives ``response``.
    func execute(
        query: String, variables _: [String: Map], operationName _: String?, viewer _: GraphQLViewer?
    ) async throws -> String {
        documents.append(query)
        return response
    }

    /// Records the document, and gives the events of ``events``.
    func subscribe(
        query: String, variables _: [String: Map], operationName _: String?, viewer _: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        documents.append(query)
        return events()
    }
}

/// The fault that a test feed ends with.
struct CompositionFeedFault: Error, Equatable {}

/// The coded error that a test feed ends with, as a `ChangeLog` ends a feed with `RESYNC_REQUIRED`.
struct CompositionFeedCodedFault: CodedError {
    /// The code of the error.
    let code = "FEED_ENDED"

    /// The message of the error.
    let message = "The feed ended. Subscribe again."
}

/// Some texts that a test endpoint records, behind a lock.
final class RecordedTexts: Sendable {
    /// The texts, in the order of the records.
    private let texts = Mutex<[String]>([])

    /// The texts now.
    var current: [String] {
        texts.withLock { texts in texts }
    }

    /// Records one text.
    ///
    /// - Parameter text: The text.
    func append(_ text: String) {
        texts.withLock { texts in texts.append(text) }
    }
}

// MARK: - The marks of the packages

/// The marks of the mutations of the test packages. The gate refuses a mutation with no operation mark
/// (`UNMARKED_MUTATION`), so each mutation of a package runs one test operation.
enum CompositionMarks {
    /// The name of the tool of the `notes` package.
    static let notesTool = "notes"

    /// The name of the tool of the `tags` package.
    static let tagsTool = "tags"

    /// Gives the operation `<verb> <noun>` of a test package, a change.
    ///
    /// - Parameters:
    ///   - verb: The verb.
    ///   - noun: The noun.
    ///   - tool: The name of the tool: the name of the package, for example `notes`.
    /// - Returns: The operation.
    static func operation(_ verb: String, _ noun: String, tool: String) -> GraphQLFieldOperation {
        GraphQLFieldOperation(
            tool: tool,
            descriptor: OperationDescriptor(
                verb: verb, noun: noun, opString: "\(verb) \(noun)", description: "\(verb) a \(noun).", parameters: [],
                facts: [.change]))
    }

    /// The operation `add note` of `Mutation.addNote`.
    static let addNote = operation("add", "note", tool: notesTool)

    /// The operation `trash note` of `Mutation.trashNote`.
    static let trashNote = operation("trash", "note", tool: notesTool)

    /// The operation `pin note` of `Mutation.pinNote`.
    static let pinNote = operation("pin", "note", tool: notesTool)

    /// The read operation `watch note` of the feed `Subscription.changes` of the `notes` package, for the cases
    /// that give the feed an operation.
    static let watchNotes = GraphQLFieldOperation(
        tool: notesTool,
        descriptor: OperationDescriptor(
            verb: "watch", noun: "note", opString: "watch note", description: "Watch the notes.", parameters: [],
            isReadOnly: true))

    /// The marks of the `notes` package: each mutation runs its operation.
    static let notes = GraphQLFieldMarks([
        "Mutation.addNote": GraphQLFieldMark(operations: [addNote], parentOnly: false, personOnly: false),
        "Mutation.trashNote": GraphQLFieldMark(operations: [trashNote], parentOnly: false, personOnly: false),
        "Mutation.pinNote": GraphQLFieldMark(operations: [pinNote], parentOnly: false, personOnly: false),
    ])

    /// The marks of the `tags` package: `addTag` runs `add tag`.
    static let tags = GraphQLFieldMarks([
        "Mutation.addTag": GraphQLFieldMark(
            operations: [operation("add", "tag", tool: tagsTool)], parentOnly: false, personOnly: false)
    ])
}

// MARK: - The gate of a root run

extension ComposedGraphQLGate {
    /// The gate of a test call in a root run with no rule of a host: no check, not a child run, each group of the
    /// schema, and no folder hook. The gate has no default, so a test states this one by its name.
    static let rootRunWithNoHostRule = ComposedGraphQLGate(
        checks: [], isChildRun: false, sessionGroups: nil, folderCheck: nil)

    /// The gate of a test call in a child run with no rule of a host: no check, each group of the schema, and no
    /// folder hook.
    static let childRunWithNoHostRule = ComposedGraphQLGate(
        checks: [], isChildRun: true, sessionGroups: nil, folderCheck: nil)

    /// Gives the gate of a test call in a root run with some checks: each group of the schema, and no folder hook.
    ///
    /// - Parameter checks: The checks of the gate.
    /// - Returns: The gate.
    static func rootRun(checks: [any GraphQLFieldCheck]) -> ComposedGraphQLGate {
        ComposedGraphQLGate(checks: checks, isChildRun: false, sessionGroups: nil, folderCheck: nil)
    }

    /// Gives the gate of a test call in a root run of a session with some groups: no check, and no folder hook.
    ///
    /// - Parameter sessionGroups: The groups of the session.
    /// - Returns: The gate.
    static func rootRun(sessionGroups: Set<String>) -> ComposedGraphQLGate {
        ComposedGraphQLGate(checks: [], isChildRun: false, sessionGroups: sessionGroups, folderCheck: nil)
    }

    /// Gives the gate of a test call in a root run with a folder hook: no check, and each group of the schema.
    ///
    /// - Parameter folderCheck: The folder hook.
    /// - Returns: The gate.
    static func rootRun(folderCheck: any GroupFolderCheck) -> ComposedGraphQLGate {
        ComposedGraphQLGate(checks: [], isChildRun: false, sessionGroups: nil, folderCheck: folderCheck)
    }
}
