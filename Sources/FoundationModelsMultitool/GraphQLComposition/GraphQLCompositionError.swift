// The refusals of the composition of the one GraphQL schema from the static
// SDL of the catalog groups (M3 of the unified namespace; Extras
// SHARED-SURFACES, "The unified namespace", part 5; the half of Multitool,
// section 2).

import FoundationModelsExtras

/// Why the composition of the one schema from the static SDL of the groups
/// failed.
///
/// The composition runs with no session and no model, so a host and the
/// doctor of a host get the same refusal for the same groups.
public enum GraphQLCompositionError: Error, Sendable, Equatable, CustomStringConvertible {
    /// Two groups have one name. The composed `Query` and `Mutation` have one
    /// field for each group, so two groups of one name cannot both be there.
    case duplicateGroup(name: String)

    /// The static SDL of a group does not parse, or does not build a
    /// schema. The reason is the text of the error of the GraphQL engine.
    case invalidGroupSchema(group: String, reason: String)

    /// A field or a feed of a group names a root field that the static SDL
    /// of its package does not have. `packageField` is the coordinate that
    /// the group names, for example `Query.searchNotes`.
    case missingPackageField(group: String, field: String, packageField: String)

    /// Two package root fields of a group have one name in the group: a standard field and an extra field of one
    /// name in one root type name two different package root fields. `fields` are the coordinates of the two package
    /// root fields, in the order of the text, for example `Query.note` and `Query.notes`. A standard field and an
    /// extra field of one name and one package root field are one field, and are not refused.
    case duplicateGroupField(group: String, name: String, fields: [String])

    /// Two definitions of one type name are different. The groups are the
    /// group of each definition, in the order of their names. A type of a
    /// package with the name of the query type or the mutation type of a
    /// group also clashes, and then the groups are that package and that
    /// group. Equal definitions merge; their descriptions are not compared.
    case typeClash(type: String, groups: [String])

    /// A package type has a name that the composed schema keeps for itself: `Query`, `Mutation` or `Subscription`
    /// for a type that is not a root type of the package, or the query type or the mutation type of the group of
    /// the package, for example `NotesQuery` in the group `notes`.
    case reservedTypeName(type: String, group: String)

    /// The composed SDL does not build a schema, for example because the
    /// name of a group is not a GraphQL name. The reason is the text of the
    /// error of the GraphQL engine.
    case invalidComposedSchema(reason: String)

    /// The name of a group, or the version of the endpoint of its package, holds a text that
    /// `GraphQLCatalogGroup.isValidVersionPart(_:)` refuses: a `:` or a `,`. The version of the one endpoint joins
    /// each group as `<name>:<version>` with `,`, so that version would read in two ways. `text` is the name or the
    /// version.
    case invalidVersionPart(group: String, text: String)

    /// A group has the name of a root field of the composed `Query` that is not a group field, for example `search`
    /// (``ComposedUnifiedSearch/fieldName``). The root field and the group cannot both have that name.
    case reservedRootFieldName(group: String)

    /// The package of a group gives a type with the name of a shared type of a root field that is not a group field,
    /// and with another definition: for example a `SearchRow` that is not the `SearchRow` of the root field `search`
    /// (``ComposedUnifiedSearch``). Each package must give the shared definition.
    case sharedTypeClash(type: String, group: String, rootField: String)

    /// The text of the refusal, for a log or a doctor row.
    public var description: String {
        switch self {
        case .duplicateGroup(let name):
            "Two GraphQL catalog groups have the name \(name). Each group must have its own name."
        case .invalidGroupSchema(let group, let reason):
            "The static SDL of the GraphQL catalog group \(group) does not build a schema: \(reason)"
        case .missingPackageField(let group, let field, let packageField):
            "The field \(field) of the GraphQL catalog group \(group) names \(packageField), and the static SDL of "
                + "the group does not have it."
        case .duplicateGroupField(let group, let name, let fields):
            "The GraphQL catalog group \(group) gives the field \(name) to \(fields.joined(separator: " and ")). "
                + "Give each package field its own name in the group."
        case .typeClash(let type, let groups):
            "The GraphQL catalog groups \(groups.joined(separator: " and ")) give two different definitions of "
                + "the type \(type). Give the type one definition, or give each definition its own name."
        case .reservedTypeName(let type, let group):
            "The static SDL of the GraphQL catalog group \(group) has a type named \(type), and the composed schema "
                + "keeps that name for itself. Give the type another name."
        case .invalidComposedSchema(let reason):
            "The composed SDL of the GraphQL catalog groups does not build a schema: \(reason)"
        case .invalidVersionPart(let group, let text):
            "The GraphQL catalog group \(group) has the name or the version \(text), which holds "
                + "\"\(GraphQLCatalogGroup.versionNameSeparator)\" or "
                + "\"\(GraphQLCatalogGroup.versionGroupSeparator)\". The version of the one endpoint joins each "
                + "group as <name>:<version> with commas, so a group name or version must not hold these characters."
        case .reservedRootFieldName(let group):
            "The GraphQL catalog group \(group) has the name of a root field of the endpoint "
                + "\(ComposedGraphQLEndpoint.oneEndpointName) that is not a group. Give the group another name."
        case .sharedTypeClash(let type, let group, let rootField):
            "The GraphQL catalog group \(group) gives a definition of the type \(type) that is not the shared "
                + "definition of the root field \(rootField). Give the shared definition, or give the type another "
                + "name."
        }
    }
}
