// The name hints of a group of this package and of the endpoint of its
// package (Extras `docs/SHARED-SURFACES.md`, "GraphQL is strict"; card
// 01M9ECYW3Q35KG21SRFCZC4H6X).
//
// A GraphQL document is strict: a wrong name fails validation, and its
// correction names the near real names. A name hint adds the real name for a
// wrong name that is too far by spelling, for example `delete` for `trash`. A
// hint never rewrites a name: the wrong name still fails.
//
// The hints come from the noun tables of the group, and no list is written by
// hand:
// 1. each verb of a table, and each of its synonyms, gives the field of that
//    verb: the bare word (`delete` → `trash`) and the word with the noun
//    (`deleteSession` → `trash`);
// 2. the verb of the operation of each field, with its noun, gives the field:
//    the old long name (`listSessions` → `list`, `forkSession` → `fork`);
// 3. a read field with no operation, for example `commit` of `git`, gives
//    the long names of the catalog read of its noun (`getCommit` → `commit`).
// A wrong name that is a real name, or that an earlier step gave, gets no
// hint.

import FoundationModelsExtras
import GraphQL

/// The name hints of one group (``group``) and of the endpoint of its package alone (``package``), from the noun
/// tables of the group.
struct GroupNameHints {
    /// The group, with its hints in `nameHints`. The composer gives them to the correction of a composed document.
    let hintedGroup: GraphQLCatalogGroup

    /// The hints of the group, by the key `Query.<wrong name>` or `Mutation.<wrong name>`, with the name of a field
    /// of the group, for example `Mutation.delete` → `trash`.
    var group: [String: String] {
        hintedGroup.nameHints
    }

    /// The hints of the endpoint of the package alone, by the key `Query.<wrong name>` or `Mutation.<wrong name>`,
    /// with the name of a root field of the endpoint, for example `Mutation.delete` → `trashSession`. The endpoint
    /// gives them to `API.respond(nameHints:)`.
    let package: [String: String]

    /// Makes the hints of a group.
    ///
    /// - Parameters:
    ///   - group: The group, with the marks of the endpoint of its package.
    ///   - tables: The noun tables of the tool of the group after the noun table of the group, for example the table
    ///     of `share` of the `sessions` tool. The default has none.
    ///   - operationVerbs: The verb of the operation that does the work of a verb of a table, by the verb of the
    ///     table, when the two are not the same, for example `remove` → `trash` of the `files` tool. The default has
    ///     none.
    init(of group: GraphQLCatalogGroup, tables: [NounAliasTable] = [], operationVerbs: [String: String] = [:]) {
        let schema = try? buildSchema(source: group.sdl)
        let allTables = (group.noun.map { noun in [noun] } ?? []) + tables
        var groupHints: [String: String] = [:]
        var packageHints: [String: String] = [:]
        let roots = [(schema?.queryType, true), (schema?.mutationType, false)]
        for case (let root?, let isQuery) in roots {
            let fields = HintField.fields(of: group, root: root, isQuery: isQuery)
            let packageNames = Set((try? root.fields().keys).map(Array.init) ?? [])
            let words = HintWords(fields: fields, tables: allTables, operationVerbs: operationVerbs)
            for (word, field) in words.all {
                if !fields.contains(where: { $0.name == word }) {
                    groupHints["\(root.name).\(word)"] = groupHints["\(root.name).\(word)"] ?? field.name
                }
                for name in [word, field.name] where !packageNames.contains(name) {
                    packageHints["\(root.name).\(name)"] = packageHints["\(root.name).\(name)"] ?? field.packageField
                }
            }
        }
        var hinted = group
        hinted.nameHints = groupHints
        hintedGroup = hinted
        package = packageHints
    }
}

// MARK: - The fields

/// One field of a group, as the hints read it.
private struct HintField {
    /// The name of the field in the group, for example `trash`.
    let name: String

    /// The root field of the endpoint of the package, for example `trashSession`.
    let packageField: String

    /// The verb of the operation of the mark of the field, or `nil` for a field with no operation.
    let verb: String?

    /// The noun of the operation of the mark of the field, or `nil` for a field with no operation.
    let noun: String?

    /// `true` when the field is a standard field of a group (``GraphQLCatalogGroup/Standard``).
    let isStandard: Bool

    /// `true` when the field is a field of the `<Group>Query` type.
    let isQuery: Bool

    /// `true` when the field gives a list: its type is a list, or it takes the size of a page.
    let givesList: Bool

    /// The names of the standard fields of a group with a verb: each standard query and mutation. `cursor` is not one
    /// of them: it is a read of the cursor, with no verb of the noun.
    private static let standardNames = GraphQLCatalogGroup.Standard.queries + GraphQLCatalogGroup.Standard.mutations

    /// Gives the fields of one root type of a group: the standard fields in the order of the contract, then the other
    /// fields in name order.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - root: The root type of the endpoint of the package, `Query` or `Mutation`.
    ///   - isQuery: `true` for the root type `Query`.
    /// - Returns: The fields.
    static func fields(of group: GraphQLCatalogGroup, root: GraphQLObjectType, isQuery: Bool) -> [HintField] {
        let standard = isQuery ? group.standardFields.query : group.standardFields.mutation
        let extra = isQuery ? group.extraFields.query : group.extraFields.mutation
        let order = isQuery
            ? GraphQLCatalogGroup.Standard.queries + [GraphQLCatalogGroup.Standard.cursor]
            : GraphQLCatalogGroup.Standard.mutations
        let names = order.filter { name in standard[name] != nil }
            + extra.keys.filter { name in standard[name] == nil }.sorted()
        let packageFields = (try? root.fields()) ?? [:]
        return names.compactMap { name -> HintField? in
            guard let packageField = standard[name] ?? extra[name] else {
                return nil
            }
            let words = group.fieldMarks["\(root.name).\(packageField)"]?.operation?.op
                .split(separator: " ", maxSplits: 1).map(String.init)
            return HintField(
                name: name, packageField: packageField, verb: words?.first, noun: words?.dropFirst().first,
                isStandard: standardNames.contains(name), isQuery: isQuery,
                givesList: packageFields[packageField].map(givesList) ?? false)
        }
    }

    /// Tells if a field gives a list: its type is a list, or it takes the size of a page.
    ///
    /// - Parameter field: The field of the schema.
    /// - Returns: `true` for a list.
    private static func givesList(_ field: GraphQLField) -> Bool {
        let type = (field.type as? GraphQLNonNull)?.ofType ?? field.type
        return type is GraphQLList || field.args[GraphQLPage.firstArgument] != nil
    }

    /// Tells if the field is a field of the noun of a table: the noun of its operation is a noun of the table, or the
    /// field is a standard field with no operation and the table is the table of the group.
    ///
    /// - Parameters:
    ///   - table: The table.
    ///   - isGroupTable: `true` for the table of the group.
    /// - Returns: `true` for a field of the noun.
    func has(_ table: NounAliasTable, isGroupTable: Bool) -> Bool {
        guard let noun else {
            return isStandard && isGroupTable
        }
        return table.allNouns.contains { name in NameMatcher.hasSameWordsInEitherNumber(name, as: noun) }
    }

    /// Gives the noun of the field for a long name: the noun of its operation as the operation writes it, in words and
    /// in its number (for example `mcp server`), else the noun of a table, in the plural for a standard `list` and
    /// `search` and in the singular for each other field.
    ///
    /// - Parameter table: The table of the noun.
    /// - Returns: The noun.
    func nounName(in table: NounAliasTable) -> String {
        if let noun {
            return noun
        }
        let isPlural = [GraphQLCatalogGroup.Standard.list, GraphQLCatalogGroup.Standard.search].contains(name)
        return isPlural ? table.plural : table.singular
    }
}

// MARK: - The words

/// The wrong names that give the fields of one root type, each with its field, in the order of the steps: first the
/// verbs of the tables, then the long name of the operation of each field, then the long names of each read field
/// with no operation. A word that two steps give keeps the field of the first.
private struct HintWords {
    /// The words, each with its field, in order.
    let all: [(word: String, field: HintField)]

    /// Makes the words of the fields of one root type.
    ///
    /// - Parameters:
    ///   - fields: The fields, in order.
    ///   - tables: The noun tables: the table of the group first.
    ///   - operationVerbs: The verb of the operation of a verb of a table, when the two are not the same.
    init(fields: [HintField], tables: [NounAliasTable], operationVerbs: [String: String]) {
        all = Self.tableWords(fields: fields, tables: tables, operationVerbs: operationVerbs)
            + fields.flatMap { field in Self.operationWords(of: field, tables: tables) }
            + fields.flatMap(Self.readWords(of:))
    }

    /// Gives the words of the verbs of the tables. Each verb of a table gives the field of its noun with the verb as
    /// its name, else the field whose operation has the verb: the verb, each synonym of the verb, and each of them
    /// with the noun, for example `delete` and `deleteSession` for `trash`.
    ///
    /// - Parameters:
    ///   - fields: The fields, in order.
    ///   - tables: The noun tables: the table of the group first.
    ///   - operationVerbs: The verb of the operation of a verb of a table, when the two are not the same.
    /// - Returns: The words.
    private static func tableWords(
        fields: [HintField], tables: [NounAliasTable], operationVerbs: [String: String]
    ) -> [(word: String, field: HintField)] {
        tables.enumerated().flatMap { index, table in
            let tableFields = fields.filter { field in field.has(table, isGroupTable: index == 0) }
            return table.verbs.keys.filter(isOneWord).sorted().flatMap { verb -> [(word: String, field: HintField)] in
                let operationVerb = operationVerbs[verb] ?? verb
                guard
                    let field = tableFields.first(where: { field in field.name == verb })
                        ?? tableFields.first(where: { field in field.verb == operationVerb })
                else {
                    return []
                }
                let synonyms = table.verbs[verb] ?? []
                var oneWordTable = table
                oneWordTable.verbs[verb] = synonyms.filter(isOneWord)
                let words = [verb] + synonyms
                    + oneWordTable.fieldAliases(of: field.name, verb: verb, nouns: [field.nounName(in: table)])
                return words.map { word in (word, field) }
            }
        }
    }

    /// Tells if a verb of a table is one word, for example `delete`, and not a verb with a noun in it, for example
    /// `removeDirectory`. A verb with a noun in it names no field of a table noun, and it takes no noun of its own.
    ///
    /// - Parameter verb: The verb.
    /// - Returns: `true` for one word.
    private static func isOneWord(_ verb: String) -> Bool {
        verb == verb.lowercased()
    }

    /// Gives the long names of the work of one field: the verb of its operation, or the name of a standard field,
    /// with the noun, for example `listSessions` for `list` and `forkSession` for `fork`.
    ///
    /// - Parameters:
    ///   - field: The field.
    ///   - tables: The noun tables: the table of the group first.
    /// - Returns: The words.
    private static func operationWords(
        of field: HintField, tables: [NounAliasTable]
    ) -> [(word: String, field: HintField)] {
        let work: (verb: String, table: NounAliasTable)?
        if let verb = field.verb, let noun = field.noun {
            let table = NounAliasTable.table(ofNoun: noun, among: tables)
            work = (verb, table ?? NounAliasTable(singular: noun, plural: noun))
        } else if field.isStandard, let table = tables.first {
            work = (field.name, table)
        } else {
            work = nil
        }
        guard let work else {
            return []
        }
        return work.table.fieldAliases(of: field.name, verb: work.verb, nouns: [field.nounName(in: work.table)])
            .map { word in (word, field) }
    }

    /// Gives the long names of a read field of the query type with no operation, for example `commit` of `git`: the
    /// catalog read of its name as a noun, `show` for one item and `list` for a list, with each synonym of the verb,
    /// for example `getCommit` and `showCommit`.
    ///
    /// - Parameter field: The field.
    /// - Returns: The words, or none for another field.
    private static func readWords(of field: HintField) -> [(word: String, field: HintField)] {
        guard field.isQuery, field.verb == nil, !field.isStandard else {
            return []
        }
        let verb = field.givesList ? GraphQLCatalogGroup.Standard.list : GraphQLCatalogGroup.Standard.show
        return NounAliasTable.makeCatalog(singular: field.name, plural: field.name)
            .fieldAliases(of: field.name, verb: verb, nouns: [field.name])
            .map { word in (word, field) }
    }
}
