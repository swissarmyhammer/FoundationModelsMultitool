import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the composition of the one schema from the static SDL of the
/// groups (M3 of the unified namespace): the root fields of the groups, the
/// group types, the feeds, the merge of equal types, and the refusals.
///
/// The composition runs with no session and no model, so each case reads
/// only the SDL of its groups.
@Suite("ComposedGraphQLSchemaTests")
struct ComposedGraphQLSchemaTests {
    /// The fixtures of this suite.
    typealias Fixtures = ComposedGraphQLSchemaFixtures

    // MARK: - Helpers

    /// Gives one field of an object type of a composed schema as text:
    /// `name(argument: Type = default): Type`.
    ///
    /// - Parameters:
    ///   - field: The name of the field.
    ///   - type: The name of the object type.
    ///   - composed: The composed schema.
    /// - Returns: The text of the field.
    /// - Throws: When the schema has no such object type or field.
    private static func signature(
        of field: String, in type: String, of composed: ComposedGraphQLSchema
    ) throws -> String {
        let object = try #require(composed.schema.getType(name: type) as? GraphQLObjectType)
        let definition = try #require(try object.fields()[field])
        let arguments = definition.args.map { name, argument in
            "\(name): \(argument.type)" + (argument.defaultValue.map { " = \($0)" } ?? "")
        }
        let argumentText = arguments.isEmpty ? "" : "(\(arguments.joined(separator: ", ")))"
        return "\(field)\(argumentText): \(definition.type)"
    }

    /// Gives the names of the fields of an object type of a composed schema.
    ///
    /// - Parameters:
    ///   - type: The name of the object type.
    ///   - composed: The composed schema.
    /// - Returns: The names, in the order of the type.
    /// - Throws: When the schema has no such object type.
    private static func fieldNames(of type: String, in composed: ComposedGraphQLSchema) throws -> [String] {
        let object = try #require(composed.schema.getType(name: type) as? GraphQLObjectType)
        return Array(try object.fields().keys)
    }

    /// Gives the error that the composition of some groups throws.
    ///
    /// - Parameter groups: The groups.
    /// - Returns: The error.
    /// - Throws: When the composition throws no `GraphQLCompositionError`.
    private static func compositionError(of groups: [GraphQLCatalogGroup]) throws -> GraphQLCompositionError {
        let error = #expect(throws: GraphQLCompositionError.self) { try ComposedGraphQLSchema(groups: groups) }
        return try #require(error)
    }

    /// The schema of the `notes` and `tags` groups.
    ///
    /// - Returns: The composed schema.
    /// - Throws: When the composition fails.
    private static func notesAndTags() throws -> ComposedGraphQLSchema {
        try ComposedGraphQLSchema(groups: [Fixtures.tags, Fixtures.notes])
    }

    // MARK: - The roots

    @Test("the root Query has one field for each group, in the order of the names")
    func rootQueryHasOneFieldForEachGroup() throws {
        #expect(
            try Self.fieldNames(of: "Query", in: Self.notesAndTags()).filter { name in
                name != ComposedUnifiedSearch.fieldName
            } == ["notes", "tags"])
    }

    @Test("the root field of a group in Query gives its query type, and can be null")
    func rootQueryFieldGivesTheGroupQueryType() throws {
        #expect(try Self.signature(of: "notes", in: "Query", of: Self.notesAndTags()) == "notes: NotesQuery")
    }

    @Test("the root field of a group in Mutation gives its mutation type, and can be null")
    func rootMutationFieldGivesTheGroupMutationType() throws {
        #expect(try Self.signature(of: "tags", in: "Mutation", of: Self.notesAndTags()) == "tags: TagsMutation")
    }

    @Test("a group with no mutation field has no field in Mutation")
    func groupWithNoMutationHasNoMutationField() throws {
        let readOnly = Fixtures.group(
            "labels", sdl: Fixtures.readOnlySDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]))
        let composed = try ComposedGraphQLSchema(groups: [Fixtures.notes, readOnly])

        #expect(try Self.fieldNames(of: "Mutation", in: composed) == ["notes"])
    }

    @Test("the root field of a group has the description of the group")
    func rootFieldHasTheGroupDescription() throws {
        let query = try #require(try Self.notesAndTags().schema.queryType)

        #expect(try query.fields()["notes"]?.description == "The group notes.")
    }

    // MARK: - The group types

    @Test("the query type of a group has each standard and extra field, in the order of the names")
    func groupQueryTypeHasEachField() throws {
        let notes = Fixtures.group(
            "notes", sdl: Fixtures.notesSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "notes"]),
            extraFields: GraphQLCatalogGroup.Fields(query: ["one": "note"]))
        let composed = try ComposedGraphQLSchema(groups: [notes])

        #expect(try Self.fieldNames(of: "NotesQuery", in: composed) == ["list", "one"])
    }

    @Test("a group field has the arguments, the default values and the type of its package field")
    func groupFieldCopiesThePackageArguments() throws {
        #expect(
            try Self.signature(of: "list", in: "NotesQuery", of: Self.notesAndTags())
                == "list(first: Int = 10, after: String): NotePage!")
    }

    @Test("a group mutation field has the input and the type of its package field")
    func groupMutationFieldCopiesThePackageInput() throws {
        #expect(
            try Self.signature(of: "trash", in: "NotesMutation", of: Self.notesAndTags())
                == "trash(input: TrashNoteInput!): Note")
    }

    @Test("a group field has the description of its package field")
    func groupFieldHasThePackageDescription() throws {
        let type = try #require(try Self.notesAndTags().schema.getType(name: "NotesQuery") as? GraphQLObjectType)

        #expect(try type.fields()["list"]?.description == Fixtures.notesFieldDescription)
    }

    @Test("the query type of a group has the description of the group")
    func groupQueryTypeHasTheGroupDescription() throws {
        let type = try #require(try Self.notesAndTags().schema.getType(name: "NotesQuery") as? GraphQLObjectType)

        #expect(type.description == "The queries of notes.")
    }

    // MARK: - The feeds

    @Test("the standard feed of a group is the root field <group>Changed with the arguments of the package feed")
    func standardFeedIsGroupChanged() throws {
        #expect(
            try Self.signature(of: "notesChanged", in: "Subscription", of: Self.notesAndTags())
                == "notesChanged(after: String): NoteChange!")
    }

    @Test("an extra feed of a group is the root field <group><Feed>")
    func extraFeedIsGroupFeed() throws {
        #expect(try Self.fieldNames(of: "Subscription", in: Self.notesAndTags()) == ["notesChanged", "notesPins"])
    }

    // MARK: - The types of the packages

    @Test("two equal definitions of one type merge, with the description of the first group")
    func equalTypesMerge() throws {
        let payload = try #require(
            try Self.notesAndTags().schema.getType(name: "EmptyTrashPayload") as? GraphQLObjectType)

        #expect(payload.description == Fixtures.notesPayloadDescription)
    }

    @Test("two different definitions of one type are refused with typeClash, naming the type and the two groups")
    func differentTypesClash() throws {
        let tags = Fixtures.group(
            "tags", sdl: Fixtures.clashingTagsSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "tags"]))

        #expect(
            try Self.compositionError(of: [Fixtures.notes, tags])
                == .typeClash(type: "EmptyTrashPayload", groups: ["notes", "tags"]))
    }

    @Test("a package type with the name of a group type is refused with typeClash")
    func packageTypeWithAGroupTypeNameClashes() throws {
        let labels = Fixtures.group(
            "labels", sdl: Fixtures.groupTypeNameSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]))

        #expect(
            try Self.compositionError(of: [Fixtures.notes, labels])
                == .typeClash(type: "NotesQuery", groups: ["labels", "notes"]))
    }

    @Test("a package type with the name of the type of its own group is refused with reservedTypeName")
    func packageTypeWithItsOwnGroupTypeNameIsReserved() throws {
        let notes = Fixtures.group(
            "notes", sdl: Fixtures.ownGroupTypeNameSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]))

        #expect(
            try Self.compositionError(of: [notes]) == .reservedTypeName(type: "NotesQuery", group: "notes"))
    }

    @Test("a package type that is not a root type and has the name Query is refused with reservedTypeName")
    func packageTypeWithARootNameIsReserved() throws {
        let labels = Fixtures.group(
            "labels", sdl: Fixtures.remappedRootSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]))

        #expect(try Self.compositionError(of: [labels]) == .reservedTypeName(type: "Query", group: "labels"))
    }

    // MARK: - Type extensions

    @Test("a field that only a type extension of a package gives is in the composed type")
    func fieldOfATypeExtensionIsComposed() throws {
        let labels = Fixtures.group(
            "labels", sdl: Fixtures.extendedTypeSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]))

        #expect(try Self.fieldNames(of: "Label", in: ComposedGraphQLSchema(groups: [labels])) == ["id", "name"])
    }

    @Test("a type with an extension and the same type without it are refused with typeClash")
    func typeWithAnExtensionClashesWithTheTypeWithout() throws {
        let labels = Fixtures.group(
            "labels", sdl: Fixtures.extendedTypeSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]))
        let marks = Fixtures.group(
            "marks", sdl: Fixtures.unextendedTypeSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "marks"]))

        #expect(
            try Self.compositionError(of: [labels, marks]) == .typeClash(type: "Label", groups: ["labels", "marks"]))
    }

    @Test("a group field whose package root field is in an extension of the root type is composed")
    func groupFieldInARootTypeExtensionIsComposed() throws {
        let labels = Fixtures.group(
            "labels", sdl: Fixtures.extendedRootSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]))

        #expect(
            try Self.signature(of: "list", in: "LabelsQuery", of: ComposedGraphQLSchema(groups: [labels]))
                == "list: [String!]!")
    }

    // MARK: - The refusals

    @Test("a group SDL that does not build is refused with invalidGroupSchema, naming the group")
    func groupSDLThatDoesNotBuildIsRefused() throws {
        let broken = Fixtures.group(
            "labels", sdl: Fixtures.brokenSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]))

        let error = try Self.compositionError(of: [broken])
        var namesTheGroup = false
        if case .invalidGroupSchema(group: "labels", reason: _) = error {
            namesTheGroup = true
        }

        #expect(namesTheGroup)
    }

    @Test("a group field whose package field the SDL does not have is refused with missingPackageField")
    func groupFieldWithNoPackageFieldIsRefused() throws {
        let notes = Fixtures.group(
            "notes", sdl: Fixtures.notesSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.search: "searchNotes"]))

        #expect(
            try Self.compositionError(of: [notes])
                == .missingPackageField(group: "notes", field: "search", packageField: "Query.searchNotes"))
    }

    @Test("a feed whose package subscription the SDL does not have is refused with missingPackageField")
    func feedWithNoPackageSubscriptionIsRefused() throws {
        let tags = Fixtures.group(
            "tags", sdl: Fixtures.tagsSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "tags"]),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: "tags"))

        #expect(
            try Self.compositionError(of: [tags])
                == .missingPackageField(group: "tags", field: "tagsChanged", packageField: "Subscription.changes"))
    }

    @Test("a standard field and an extra field of one name with two package fields are refused with duplicateGroupField")
    func twoPackageFieldsOfOneGroupFieldAreRefused() throws {
        let notes = Fixtures.group(
            "notes", sdl: Fixtures.notesSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "notes"]),
            extraFields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "note"]))

        #expect(
            try Self.compositionError(of: [notes])
                == .duplicateGroupField(group: "notes", name: "list", fields: ["Query.note", "Query.notes"]))
    }

    @Test("a standard field and an extra field of one name with one package field are one group field")
    func onePackageFieldOfOneGroupFieldIsOneField() throws {
        let notes = Fixtures.group(
            "notes", sdl: Fixtures.notesSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "notes"]),
            extraFields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "notes"]))

        #expect(try Self.fieldNames(of: "NotesQuery", in: ComposedGraphQLSchema(groups: [notes])) == ["list"])
    }

    @Test("two groups of one name are refused with duplicateGroup")
    func twoGroupsOfOneNameAreRefused() throws {
        #expect(try Self.compositionError(of: [Fixtures.notes, Fixtures.notes]) == .duplicateGroup(name: "notes"))
    }

    @Test("the SDL of the composed schema builds again")
    func composedSDLBuildsAgain() throws {
        let sdl = try Self.notesAndTags().sdl

        #expect(throws: Never.self) { try buildSchema(source: sdl) }
    }
}
