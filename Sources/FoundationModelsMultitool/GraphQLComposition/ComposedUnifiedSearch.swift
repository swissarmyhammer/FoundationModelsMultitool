// The unified search of the composed schema: the root field
// `search(query:first:nouns:after:folder:trashed:)` of `sah` (the
// coordinator, DECISIONS 2026-12-08 11:08; Extras SHARED-SURFACES, "The
// unified search").
//
// - The root field is in the composed `Query` of each host, also with no
//   search group. Its types (`UnifiedSearchResult`, `UnifiedSearchSection`,
//   `UnifiedSearchRow`) have the fields of the shared types of Extras
//   (`GraphQLUnifiedSearch`), and a row also has its hits
//   (`UnifiedSearchHits.swift`). The shared types merge with the same types
//   of each package.
// - A search group is a group with a noun table and a standard `search`
//   field whose page has the rows of the unified search: `rows`,
//   `nextCursor`, `total` and `unknownKeys`.
// - `folder` and `trashed` go to each search group whose search field takes
//   an argument of that name and type. Each other group does not read them,
//   so one call serves each noun.
// - The sections come in the order of the names of the groups. No API sets
//   the order, and the order of the hits does not change it.
// - No group can have the name of a root field of `sah` that is not a group
//   field, so the composer refuses a group named `search`.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL

/// The root field `search` of the composed schema: its names, its SDL and its codes.
public enum ComposedUnifiedSearch {
    /// The name of the root field: the name of the standard search field of a group.
    public static let fieldName = GraphQLCatalogGroup.Standard.search

    /// The code of the section of a noun that the caller names in `nouns` and that no search group has.
    public static let unknownNounCode = "UNKNOWN_NOUN"

    /// The names of the root fields of the composed schema that are not group fields. A group cannot have one of
    /// these names (``GraphQLCompositionError/reservedRootFieldName(group:)``).
    static let reservedRootFieldNames: Set<String> = [fieldName]

    /// The argument of the query text, of the root field and of the search field of each group.
    static let queryArgument = "query"

    /// The argument of the singular nouns of the root field.
    static let nounsArgument = "nouns"

    /// The argument of the folder of the tab of the client, of the root field and of the search field of a group
    /// that takes it.
    static let folderArgument = "folder"

    /// The argument that also searches the Trash, of the root field and of the search field of a group that takes
    /// it.
    static let trashedArgument = "trashed"

    /// The type of each variable of the search document of a group, by the name of the variable and of its argument:
    /// the types of the arguments of the root field. A group joins the search only when its search field takes each
    /// one.
    static let variableTypes = [
        queryArgument: queryType, GraphQLPage.firstArgument: firstType, GraphQLPage.afterArgument: afterType,
    ]

    /// The type of each variable that the search document of a group has only when the search field of the group
    /// takes an argument of that name and type. A group joins the search with or without them.
    static let optionalVariableTypes = [folderArgument: folderType, trashedArgument: trashedType]

    /// The type of the argument `query`: a text that each call gives.
    static let queryType = "String!"

    /// The type of the argument `first`: a number that a call can leave out.
    static let firstType = "Int"

    /// The type of the argument `after`: a cursor that a call can leave out.
    static let afterType = "String"

    /// The type of the argument `folder`: a path that a call can leave out.
    static let folderType = "String"

    /// The type of the argument `trashed`: a flag that a call can leave out.
    static let trashedType = "Boolean"

    /// The value of the argument `trashed` when a call leaves it out: the search does not cover the Trash.
    static let trashedDefault = false

    /// The name of the type of the root field: `UnifiedSearchResult`, the `SearchResult` of
    /// ``GraphQLUnifiedSearch`` whose rows have their hits (``rootTypeNames``).
    static let resultTypeName = "UnifiedSearchResult"

    /// The name of the row type of ``GraphQLUnifiedSearch``: `SearchRow`.
    static let rowTypeName = "SearchRow"

    /// The text of the root field. It states the contract of the order of the sections.
    static let fieldText =
        "The unified search: one section for each noun, with the rows of the standard search of its group. The "
        + "sections come in the order of the names of the groups. This order is fixed: the hits and the nouns "
        + "argument do not change it. The rows of a section come in the order of the search of its noun. Each "
        + "section has its own nextCursor, total and error. A noun with no row and no error has no section. The "
        + "error of one noun goes in its section, and the other sections stay. A row has the id of its item, and "
        + "the hits inside the item: for a session, the messages that match, each with the entryId to scroll to. "
        + "INVALID_QUERY for a query that does "
        + "not parse or that asks for the Trash, INVALID_PAGE_SIZE for a first below 1, and INVALID_CURSOR for an "
        + "after with not exactly one noun in nouns: each one time, and then no group runs."

    /// The text of the argument `query`.
    static let queryText =
        "The query, in the one query syntax. Each group searches with the same query. The Trash is a list, not a "
        + "search: to also search the items in the Trash, give trashed true."

    /// The text of the argument `first`.
    static let firstText = "The most rows of each section. The default is \(ListPaging.defaultSize)."

    /// The text of the argument `nouns`.
    static let nounsText =
        "The singular nouns to search, for example file. Null: each noun that the session has. A noun that no group "
        + "has, or that the session does not have, gives its section with an error."

    /// The text of the argument `after`.
    static let afterText =
        "The nextCursor of one section, to get the next rows of its noun. Send it with exactly one noun in nouns: "
        + "the noun of that section."

    /// The text of the argument `folder`.
    static let folderText =
        "The absolute path of the folder of your tab. For a noun whose search takes a folder, for example session, "
        + "each item of this folder comes before the items of the other folders, over all the pages, and folder:. in "
        + "the query names it. It is not a filter. A cursor is only for the folder of its first page. ~ expands. The "
        + "other nouns do not read it."

    /// The text of the argument `trashed`.
    static let trashedText =
        "True to also search the items in the Trash, for a noun whose search takes trashed, for example session. "
        + "The default is false. The other nouns do not read it."

    /// The SDL text of the root field in the composed `Query`.
    static var fieldDefinitionText: String {
        let arguments = [
            (queryText, "\(queryArgument): \(queryType)"),
            (firstText, "\(GraphQLPage.firstArgument): \(firstType) = \(ListPaging.defaultSize)"),
            (nounsText, "\(nounsArgument): [String!]"),
            (afterText, "\(GraphQLPage.afterArgument): \(afterType)"),
            (folderText, "\(folderArgument): \(folderType)"),
            (trashedText, "\(trashedArgument): \(trashedType) = \(trashedDefault)"),
        ].map { text, argument in ComposedGraphQLSDL.quoted(text) + " " + argument }
        return ComposedGraphQLSDL.quoted(fieldText) + "\n" + fieldName + "("
            + arguments.joined(separator: ", ") + "): " + resultTypeName + "!"
    }

    /// Gives the type definitions of ``GraphQLUnifiedSearch``, which the composed schema merges with the same types
    /// of each package.
    ///
    /// - Returns: The definitions, in the order of their SDL.
    /// - Throws: ``GraphQLCompositionError/invalidComposedSchema(reason:)`` when the SDL of Extras does not parse.
    static func typeDefinitions() throws(GraphQLCompositionError) -> [any TypeDefinition] {
        do {
            return try GraphQL.parse(source: GraphQLUnifiedSearch.typeDefinitions()).definitions
                .compactMap { definition in definition as? any TypeDefinition }
        } catch {
            throw .invalidComposedSchema(reason: GraphQLCompositionError.reason(of: error))
        }
    }
}

// MARK: - The search groups

/// One group that the unified search searches.
struct UnifiedSearchGroup: Sendable, Hashable {
    /// The name of the group, for example `files`.
    let name: String

    /// The singular noun of the group, for example `file`: the noun of its section, and the word of the `nouns`
    /// argument.
    let noun: String

    /// The scope of the group.
    let scope: GraphQLEndpointScope

    /// The names of the arguments of ``ComposedUnifiedSearch/optionalVariableTypes`` that the search field of the
    /// group takes, with the type of the variable.
    let optionalArguments: Set<String>

    /// `true` when the search page of the group gives the hits of each row (``UnifiedSearchHits/pageField``).
    let givesHits: Bool

    /// Makes the search group of a package, or gives `nil` when the unified search does not search it. The unified
    /// search searches a group that has a noun table and a standard `search` field, when the field:
    /// - takes each variable of the section document (``ComposedUnifiedSearch/variableTypes``) in an argument of a
    ///   type that the variable can go into;
    /// - has no other argument that needs a value;
    /// - gives a page whose fields `rows`, `nextCursor`, `total` and `unknownKeys` have the types of the search page
    ///   of Extras (``UnifiedSearchCatalog/pageFieldTypes``).
    ///
    /// So each call of a search group can validate, and its page can decode. The group also gets each argument of
    /// ``ComposedUnifiedSearch/optionalVariableTypes`` that its field takes, and gives hits when its page has
    /// ``UnifiedSearchHits/pageField`` with its type.
    ///
    /// - Parameters:
    ///   - package: The package of the group.
    ///   - pageFieldTypes: The type of each page field that the unified search reads, as SDL, by the field name.
    init?(package: GroupPackageSchema, pageFieldTypes: [String: String]) {
        let group = package.group
        guard let noun = group.noun,
            let packageField = group.standardFields.query[GraphQLCatalogGroup.Standard.search],
            let field = try? package.rootField(
                named: packageField, of: .query, forGroupField: ComposedUnifiedSearch.fieldName),
            Self.takesTheVariables(field.arguments),
            let page = package.objectTypeDefinition(named: Self.namedType(of: GraphQL.print(ast: field.type))),
            Self.hasThePageFields(page, types: pageFieldTypes)
        else {
            return nil
        }
        self.name = group.name
        self.noun = noun.singular
        self.scope = group.scope
        let argumentTypes = Self.types(of: field.arguments)
        optionalArguments = Set(
            ComposedUnifiedSearch.optionalVariableTypes.filter { name, type in argumentTypes[name] == type }.keys)
        let hitsField = UnifiedSearchHits.pageField
        givesHits = Self.hasThePageFields(page, types: [hitsField.name: hitsField.type])
    }

    /// Gives the type of each argument of a field, as SDL, by the name of the argument.
    ///
    /// - Parameter arguments: The argument definitions of the field.
    /// - Returns: The types.
    private static func types(of arguments: [InputValueDefinition]) -> [String: String] {
        Dictionary(
            arguments.map { argument in (argument.name.value, GraphQL.print(ast: argument.type)) }
        ) { first, _ in first }
    }

    /// Tells if the arguments of a search field take each variable of the section document, and need no other value.
    ///
    /// - Parameter arguments: The argument definitions of the field.
    /// - Returns: `true` when each variable goes into its argument, and each other argument can be left out.
    private static func takesTheVariables(_ arguments: [InputValueDefinition]) -> Bool {
        let types = types(of: arguments)
        let takesEachVariable = ComposedUnifiedSearch.variableTypes.allSatisfy { name, variableType in
            types[name].map { type in type == variableType || variableType == type + nonNullMark } ?? false
        }
        let needsNoOtherValue = arguments.allSatisfy { argument in
            ComposedUnifiedSearch.variableTypes[argument.name.value] != nil || argument.defaultValue != nil
                || !GraphQL.print(ast: argument.type).hasSuffix(nonNullMark)
        }
        return takesEachVariable && needsNoOtherValue
    }

    /// Tells if a page type has each page field that the unified search reads, with its type.
    ///
    /// - Parameters:
    ///   - page: The definition of the page type.
    ///   - types: The type of each page field, as SDL, by the name of the field.
    /// - Returns: `true` when each field is there with its type.
    private static func hasThePageFields(_ page: ObjectTypeDefinition, types: [String: String]) -> Bool {
        let fields = Dictionary(
            page.fields.map { field in (field.name.value, GraphQL.print(ast: field.type)) }
        ) { first, _ in first }
        return types.allSatisfy { name, type in fields[name] == type }
    }

    /// The mark of a non-null type in SDL.
    static let nonNullMark = "!"

    /// The marks of a list type and of a non-null type in SDL, around a named type.
    private static let wrappingMarks: Set<Character> = ["[", "]", Character(nonNullMark)]

    /// Gives the named type of a type in SDL, for example `ThingSearchPage` of `ThingSearchPage!`.
    ///
    /// - Parameter type: The type, as SDL.
    /// - Returns: The named type.
    static func namedType(of type: String) -> String {
        type.filter { character in !wrappingMarks.contains(character) }
    }

    /// Tells if a call with no `nouns` searches this group: the session has the group, and a `sessionFolder` group
    /// has a session.
    ///
    /// - Parameters:
    ///   - session: The session of the call, or `nil`.
    ///   - sessionGroups: The groups of the session, or `nil` for each group.
    /// - Returns: `true` when the session has the group.
    func isInSession(_ session: String?, sessionGroups: Set<String>?) -> Bool {
        (sessionGroups?.contains(name) ?? true) && (scope != .sessionFolder || session != nil)
    }
}

/// What the composed schema knows of the unified search: its groups and the fields of a row.
struct UnifiedSearchCatalog: Sendable {
    /// The item type of the reference search page of Extras, whose field types ``pageFieldTypes`` reads.
    private static let referenceItemType = "Item"

    /// The search groups, in the order of their names.
    let groups: [UnifiedSearchGroup]

    /// The fields of `SearchRow`, which the search document of each group selects.
    let rowFields: [String]

    /// Makes the catalog of some packages.
    ///
    /// - Parameters:
    ///   - packages: The packages, in the order of the names of their groups.
    ///   - searchTypes: The type definitions of ``GraphQLUnifiedSearch``
    ///     (``ComposedUnifiedSearch/typeDefinitions()``).
    /// - Throws: ``GraphQLCompositionError/invalidComposedSchema(reason:)`` when the types of Extras have no
    ///   `SearchRow` with a field, or when the search page of Extras does not parse.
    init(packages: [GroupPackageSchema], searchTypes: [any TypeDefinition]) throws(GraphQLCompositionError) {
        let row = searchTypes.compactMap { type in type as? ObjectTypeDefinition }
            .first { type in type.name.value == ComposedUnifiedSearch.rowTypeName }
        guard let row, !row.fields.isEmpty else {
            throw .invalidComposedSchema(
                reason: "The shared types of the unified search have no \(ComposedUnifiedSearch.rowTypeName) "
                    + "with a field.")
        }
        let pageFieldTypes = try Self.pageFieldTypes()
        groups = packages.compactMap { package in
            UnifiedSearchGroup(package: package, pageFieldTypes: pageFieldTypes)
        }
        rowFields = row.fields.map(\.name.value)
    }

    /// Gives the type of each page field that the unified search reads, from the search page of Extras
    /// (`GraphQLPage.searchTypeDefinition(itemType:)`).
    ///
    /// - Returns: The type of `rows`, `nextCursor`, `total` and `unknownKeys`, as SDL, by the name of the field.
    /// - Throws: ``GraphQLCompositionError/invalidComposedSchema(reason:)`` when the SDL of Extras does not parse, or
    ///   when its search page has no field of one of the four names.
    static func pageFieldTypes() throws(GraphQLCompositionError) -> [String: String] {
        let names: Set = [
            GraphQLPage.rowsField, GraphQLPage.nextCursorField, GraphQLPage.totalField, GraphQLPage.unknownKeysField,
        ]
        let page: ObjectTypeDefinition?
        do {
            page = try GraphQL.parse(source: GraphQLPage.searchTypeDefinition(itemType: referenceItemType))
                .definitions
                .compactMap { definition in definition as? ObjectTypeDefinition }.first
        } catch {
            throw .invalidComposedSchema(reason: GraphQLCompositionError.reason(of: error))
        }
        let types = Dictionary(
            (page?.fields ?? []).filter { field in names.contains(field.name.value) }
                .map { field in (field.name.value, GraphQL.print(ast: field.type)) }
        ) { first, _ in first }
        guard Set(types.keys) == names else {
            throw .invalidComposedSchema(
                reason: "The search page of Extras has no field "
                    + names.subtracting(types.keys).sorted().joined(separator: ", ") + ".")
        }
        return types
    }
}

// MARK: - A request

/// One selection of the root field `search` in a call: its response key and its arguments.
struct UnifiedSearchRequest: Sendable {
    /// The response key of the selection, for example `search`.
    let responseKey: String

    /// The query text.
    let query: String

    /// The most rows of each section.
    let first: Int

    /// The singular nouns to search, or `nil` for each noun that the session has.
    let nouns: [String]?

    /// The cursor of one section, or `nil` for the first rows.
    let after: String?

    /// The folder of the tab of the client, or `nil` for none.
    let folder: String?

    /// `true` to also search the items in the Trash.
    let trashed: Bool

    /// Reads a request from the arguments that the engine gives the root field.
    ///
    /// - Parameters:
    ///   - responseKey: The response key of the selection.
    ///   - arguments: The arguments, with the defaults of `first` and of `trashed` when the caller leaves them
    ///     out.
    init(responseKey: String, arguments: Map) {
        self.responseKey = responseKey
        query = arguments[ComposedUnifiedSearch.queryArgument].string ?? ""
        first = arguments[GraphQLPage.firstArgument].int ?? ListPaging.defaultSize
        nouns = arguments[ComposedUnifiedSearch.nounsArgument].array?.compactMap(\.string)
        after = arguments[GraphQLPage.afterArgument].string
        folder = arguments[ComposedUnifiedSearch.folderArgument].string
        trashed = arguments[ComposedUnifiedSearch.trashedArgument].bool ?? ComposedUnifiedSearch.trashedDefault
    }

    /// Gives the variables of the search document of one group: the query and the page, and the folder and the
    /// trashed flag when the search field of the group takes them.
    ///
    /// - Parameter group: The group.
    /// - Returns: The variables, by their names.
    func variables(for group: UnifiedSearchGroup) -> [String: Map] {
        var variables: [String: Map] = [
            ComposedUnifiedSearch.queryArgument: .string(query), GraphQLPage.firstArgument: .number(Number(first)),
        ]
        variables[GraphQLPage.afterArgument] = after.map(Map.string)
        if group.optionalArguments.contains(ComposedUnifiedSearch.folderArgument) {
            variables[ComposedUnifiedSearch.folderArgument] = folder.map(Map.string)
        }
        if group.optionalArguments.contains(ComposedUnifiedSearch.trashedArgument) {
            variables[ComposedUnifiedSearch.trashedArgument] = .bool(trashed)
        }
        return variables
    }

    /// Checks the arguments that do not need a group, one time for the call.
    ///
    /// - Returns: The parsed query.
    /// - Throws: ``UnifiedSearchRefusal`` for a `first` below 1, for an `after` with not exactly one noun in
    ///   `nouns`, and for a query that does not parse.
    func checked() throws(UnifiedSearchRefusal) -> FoundationModelsMetadataRegistry.SearchQuery {
        guard first >= 1 else {
            throw .page(.pageSizeBelowOne)
        }
        if after != nil, Set(nouns ?? []).count != 1 {
            throw .cursorNeedsOneNoun
        }
        do {
            return try FoundationModelsMetadataRegistry.SearchQuery(parsing: query, timeZone: .current)
        } catch {
            throw .query(error)
        }
    }

    /// Gives the groups that the request searches, and each noun that it names and that no group has.
    ///
    /// - Parameters:
    ///   - groups: The search groups, in the order of their names.
    ///   - session: The session of the call, or `nil`.
    ///   - sessionGroups: The groups of the session, or `nil` for each group.
    /// - Returns: The groups, in the order of their names, and the unknown nouns, sorted.
    func targets(
        in groups: [UnifiedSearchGroup], session: String?, sessionGroups: Set<String>?
    ) -> (groups: [UnifiedSearchGroup], unknownNouns: [String]) {
        guard let nouns else {
            return (groups.filter { group in group.isInSession(session, sessionGroups: sessionGroups) }, [])
        }
        let named = Set(nouns)
        return (
            groups.filter { group in named.contains(group.noun) },
            named.subtracting(groups.map(\.noun)).sorted()
        )
    }
}

// MARK: - The refusals of the root

/// A refusal of the root field `search` for the whole call: no group runs, and the response has one error.
enum UnifiedSearchRefusal: CodedError {
    /// The page size is below 1.
    case page(PageError)

    /// An `after` with not exactly one noun in `nouns`.
    case cursorNeedsOneNoun

    /// The query does not parse.
    case query(SearchQueryError)

    /// The query asks for the Trash. `groups` are the names of the groups that the call searches.
    case trash(groups: [String])

    /// The code of the refusal: `INVALID_PAGE_SIZE`, `INVALID_CURSOR` or `INVALID_QUERY`.
    var code: String {
        switch self {
        case .page(let error): error.code
        case .cursorNeedsOneNoun: PageError.invalidCursor.code
        case .query(let error): error.code
        case .trash: SearchQueryError.code
        }
    }

    /// The text for a person.
    var message: String {
        switch self {
        case .page(let error): error.message
        case .cursorNeedsOneNoun: "More results come from one kind of item at a time."
        case .query(let error): error.message
        case .trash: Trash.searchMessage
        }
    }

    /// The text for a model: how to correct the call.
    var correction: String? {
        switch self {
        case .page(let error):
            error.correction
        case .cursorNeedsOneNoun:
            "Send after with exactly one noun in nouns: the noun of the section that gave the cursor."
        case .query(let error):
            error.correction
        case .trash(let groups):
            groups.isEmpty
                ? nil : groups.map { group in Trash.searchCorrective(group: group) }.joined(separator: " ")
        }
    }

    /// The place of the problem in a query that does not parse, and no key for each other refusal.
    var extensionFields: [String: Map] {
        guard case .query(let error) = self else {
            return [:]
        }
        return error.extensionFields
    }
}

// MARK: - A value of the composer

/// A value that the composer makes itself, for example the result of the unified search. No package document gave
/// it, so it has no response key: the engine reads each field of it by the NAME of the field
/// (``ComposedGraphQLResolvers/responseKeyResolve``), and so each alias of the document works.
struct FieldNamedValue: Sendable {
    /// The fields of the value, by their names.
    let fields: Map

    /// Makes the value of an encodable Swift value, with the coding keys of the value as the names of the fields.
    ///
    /// - Parameter value: The value, for example a ``UnifiedSearchResult``.
    /// - Throws: An error of the JSON encoder or decoder.
    init(encoding value: some Encodable) throws {
        fields = try Map.decodingJSON(JSONEncoder().encode(value))
    }

    /// Makes the value of some fields.
    ///
    /// - Parameter fields: The fields, by their names.
    init(fields: Map) {
        self.fields = fields
    }
}
