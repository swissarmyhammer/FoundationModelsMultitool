// The refusals of the composition of the one GraphQL schema from the static
// SDL of the catalog groups (M3 of the unified namespace; Extras
// SHARED-SURFACES, "The unified namespace", part 5; the half of Multitool,
// section 2).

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
        case .typeClash(let type, let groups):
            "The GraphQL catalog groups \(groups.joined(separator: " and ")) give two different definitions of "
                + "the type \(type). Give the type one definition, or give each definition its own name."
        case .reservedTypeName(let type, let group):
            "The static SDL of the GraphQL catalog group \(group) has a type named \(type), and the composed schema "
                + "keeps that name for itself. Give the type another name."
        case .invalidComposedSchema(let reason):
            "The composed SDL of the GraphQL catalog groups does not build a schema: \(reason)"
        }
    }
}
