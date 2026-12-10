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
// hand. The steps, in this order:
// 1. the verb of the operation of each field, with its noun, gives the field:
//    the old long name (`listSessions` → `list`, `forkSession` → `fork`,
//    `searchFiles` → `search`);
// 2. each verb of a table, and each of its synonyms, gives the field of that
//    verb: the bare word (`delete` → `trash`) and the word with the noun
//    (`deleteSession` → `trash`); then the tool names of a field name it
//    (`makeDirectory` → `addFolder`, `patch` → `patchFiles`);
// 3. a read field that is not the field of an operation, for example
//    `commit` of `git`, gives the long names of the catalog read of its noun
//    (`getCommit` → `commit`). Such a field has no operation, or only reads
//    under the name of one (`GraphQLFieldMark.isOperationField` is false), so
//    that operation does not name it.
// A wrong name that is a real name, or that an earlier step gave, gets no
// hint. The hints depend only on the static SDL, marks and tables of an
// endpoint, so an endpoint makes them one time and keeps them.

import FoundationModelsExtras
import GraphQL

/// The name hints of one group (``group``) and of the endpoint of its package alone (``package``), from the noun
/// tables of the group.
struct GroupNameHints: Sendable {
    /// The hints of the group, by the key `Query.<wrong name>` or `Mutation.<wrong name>`, with the name of a field
    /// of the group, for example `Mutation.delete` → `trash`. The composer gives them to the correction of a composed
    /// document (`GraphQLCatalogGroup.composedNameHints(of:)`).
    let group: [String: String]

    /// The hints of the endpoint of the package alone, by the key `Query.<wrong name>` or `Mutation.<wrong name>`,
    /// with the name of a root field of the endpoint, for example `Mutation.delete` → `trashSession`. The endpoint
    /// gives them to `API.respond(nameHints:)` and `API.subscribe(nameHints:)`.
    let package: [String: String]

    /// No hint: the start of the hints of a group, and the hints of a group whose SDL does not build.
    private static let none = GroupNameHints(group: [:], package: [:])

    /// Makes hints from their two maps.
    ///
    /// - Parameters:
    ///   - group: The hints of the group.
    ///   - package: The hints of the endpoint of the package.
    private init(group: [String: String], package: [String: String]) {
        self.group = group
        self.package = package
    }

    /// Makes the hints of a group.
    ///
    /// - Parameters:
    ///   - group: The group, with the marks of the endpoint of its package.
    ///   - tables: The other noun tables of the tool of the group, for example the table of `share` of the `sessions`
    ///     tool. The table of the group can be among them: the hints read it one time, first. The default has none.
    ///   - operationVerbs: The verb of the operation that does the work of a verb of a table, by the verb of the
    ///     table, when the two are not the same, for example `remove` → `trash` of the `files` tool. The default has
    ///     none.
    ///   - fieldVerbs: The verbs of the tool that name a field, by the name of the field, when the field does not
    ///     have the verb in its name, for example `addFolder` → `makeDirectory` of the `files` tool. The default has
    ///     none.
    init(
        of group: GraphQLCatalogGroup, tables: [NounAliasTable] = [], operationVerbs: [String: String] = [:],
        fieldVerbs: [String: [String]] = [:]
    ) {
        let schema: GraphQLSchema
        do {
            schema = try buildSchema(source: group.sdl)
        } catch {
            Self.reportFault("the SDL of the group \(group.name) does not build, so the group has no name hint")
            self = .none
            return
        }
        let groupTables = group.noun.map { noun in [noun] + tables.filter { table in table != noun } } ?? tables
        let naming = HintNaming(tables: groupTables, operationVerbs: operationVerbs, fieldVerbs: fieldVerbs)
        var hints = Self.none
        for (root, isQuery) in [(schema.queryType, true), (schema.mutationType, false)] {
            guard let root else {
                continue
            }
            hints = hints.adding(Self.hints(of: group, root: root, isQuery: isQuery, naming: naming))
        }
        self = hints
    }

    /// Gives the hints of the fields of one root type of a group.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - root: The root type of the endpoint of the package, `Query` or `Mutation`.
    ///   - isQuery: `true` for the root type `Query`.
    ///   - naming: The tables and the maps of the verbs of the group.
    /// - Returns: The hints of the root type.
    private static func hints(
        of group: GraphQLCatalogGroup, root: GraphQLObjectType, isQuery: Bool, naming: HintNaming
    ) -> GroupNameHints {
        let packageFields: GraphQLFieldMap
        do {
            packageFields = try root.fields()
        } catch {
            reportFault("the root type \(root.name) of the group \(group.name) has no fields: \(error)")
            return .none
        }
        let fields = HintField.fields(of: group, rootName: root.name, isQuery: isQuery, packageFields: packageFields)
        var groupHints: [String: String] = [:]
        var packageHints: [String: String] = [:]
        for (word, field) in naming.words(of: fields) {
            if !fields.contains(where: { $0.name == word }) {
                groupHints["\(root.name).\(word)"] = groupHints["\(root.name).\(word)"] ?? field.name
            }
            for name in [word, field.name] where packageFields[name] == nil {
                packageHints["\(root.name).\(name)"] = packageHints["\(root.name).\(name)"] ?? field.packageField
            }
        }
        return GroupNameHints(group: groupHints, package: packageHints)
    }

    /// Gives these hints with the hints of another root type. A key of both keeps the hint of these hints.
    ///
    /// - Parameter other: The hints of another root type.
    /// - Returns: The hints of both.
    private func adding(_ other: GroupNameHints) -> GroupNameHints {
        GroupNameHints(
            group: group.merging(other.group) { own, _ in own },
            package: package.merging(other.package) { own, _ in own })
    }

    /// Logs a fault of the static data of a group and stops a debug build: the SDL and the root types of a group are
    /// fixed, so a fault is a fault of the code.
    ///
    /// - Parameter message: The fault.
    private static func reportFault(_ message: String) {
        MultitoolTelemetry.logger.error("\(message)")
        assertionFailure(message)
    }

    /// Gives a group with these hints of the group as its name hints.
    ///
    /// - Parameter catalogGroup: The group.
    /// - Returns: The group, with each other value the same.
    func applied(to catalogGroup: GraphQLCatalogGroup) -> GraphQLCatalogGroup {
        var hinted = catalogGroup
        hinted.nameHints = group
        return hinted
    }
}

// MARK: - The fields

/// One field of a group, as the hints read it.
private struct HintField {
    /// The name of the field in the group, for example `trash`.
    let name: String

    /// The root field of the endpoint of the package, for example `trashSession`.
    let packageField: String

    /// The verb of the operation whose field this is, or `nil` for a field that is not the field of an operation.
    let verb: String?

    /// The noun of the operation whose field this is, in words, for example `mcp server`, or `nil` for a field that
    /// is not the field of an operation.
    let noun: String?

    /// `true` when the field is a standard field of a group with a verb (``standardNames``).
    let isStandard: Bool

    /// `true` when the field is a field of the `<Group>Query` type.
    let isQuery: Bool

    /// `true` when the field gives a list: its type is a list, or it takes the size of a page.
    let givesList: Bool

    /// The names of the standard fields of a group with a verb: each standard query and mutation. `cursor` is not one
    /// of them: it is a read of the cursor, with no verb of the noun.
    private static let standardNames = GraphQLCatalogGroup.Standard.queries + GraphQLCatalogGroup.Standard.mutations

    /// The standard fields whose noun is in the plural, for example `listSessions`.
    private static let pluralStandardNames = [GraphQLCatalogGroup.Standard.list, GraphQLCatalogGroup.Standard.search]

    /// Gives the fields of one root type of a group: the standard fields in the order of the contract, then the other
    /// fields in name order.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - rootName: The name of the root type of the endpoint of the package, `Query` or `Mutation`.
    ///   - isQuery: `true` for the root type `Query`.
    ///   - packageFields: The root fields of the root type of the endpoint of the package.
    /// - Returns: The fields.
    static func fields(
        of group: GraphQLCatalogGroup, rootName: String, isQuery: Bool, packageFields: GraphQLFieldMap
    ) -> [HintField] {
        let standard = isQuery ? group.standardFields.query : group.standardFields.mutation
        let extra = isQuery ? group.extraFields.query : group.extraFields.mutation
        let order = isQuery
            ? GraphQLCatalogGroup.Standard.queries + [GraphQLCatalogGroup.Standard.cursor]
            : GraphQLCatalogGroup.Standard.mutations
        let names = order.filter { name in standard[name] != nil }
            + extra.keys.filter { name in standard[name] == nil }.sorted()
        return names.compactMap { name -> HintField? in
            guard let packageField = standard[name] ?? extra[name] else {
                return nil
            }
            let mark = group.fieldMarks["\(rootName).\(packageField)"]
            let operation = mark?.isOperationField == true ? mark?.operation : nil
            let words = operation?.op.split(separator: " ", maxSplits: 1).map(String.init)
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
    /// field is a standard field that is not the field of an operation and the table is the table of the group.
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
        return Self.pluralStandardNames.contains(name) ? table.plural : table.singular
    }
}

// MARK: - The words

/// The tables and the maps of the verbs of a group, which give the wrong names of its fields.
private struct HintNaming {
    /// The noun tables: the table of the group first.
    let tables: [NounAliasTable]

    /// The verb of the operation of a verb of a table, when the two are not the same.
    let operationVerbs: [String: String]

    /// The verbs of the tool that name a field, by the name of the field.
    let fieldVerbs: [String: [String]]

    /// Gives the wrong names of the fields of one root type, each with its field, in the order of the steps: first the
    /// long name of the operation of each field, then the verbs of the tables and the tool names of each field, then
    /// the long names of each read field that is not the field of an operation. A word that two steps give keeps the
    /// field of the first.
    ///
    /// - Parameter fields: The fields, in order.
    /// - Returns: The words, each with its field, in order.
    func words(of fields: [HintField]) -> [(word: String, field: HintField)] {
        fields.flatMap(operationWords(of:)) + tableWords(of: fields) + fields.flatMap(toolNameWords(of:))
            + fields.flatMap(Self.readWords(of:))
    }

    /// Gives the tool names of one field (``fieldVerbs``), for example `patch` for `patchFiles`.
    ///
    /// - Parameter field: The field.
    /// - Returns: The words.
    private func toolNameWords(of field: HintField) -> [(word: String, field: HintField)] {
        (fieldVerbs[field.name] ?? []).map { word in (word, field) }
    }

    /// Gives the long names of the work of one field: the verb of its operation, or the name of a standard field,
    /// with the noun, for example `listSessions` for `list` and `forkSession` for `fork`.
    ///
    /// - Parameter field: The field.
    /// - Returns: The words.
    private func operationWords(of field: HintField) -> [(word: String, field: HintField)] {
        let work: (verb: String, table: NounAliasTable)
        if let verb = field.verb, let noun = field.noun {
            let table = NounAliasTable.table(ofNoun: noun, among: tables)
            work = (verb, table ?? NounAliasTable(singular: noun, plural: noun))
        } else if field.isStandard, let table = tables.first {
            work = (field.name, table)
        } else {
            return []
        }
        return work.table.fieldAliases(of: field.name, verb: work.verb, nouns: [field.nounName(in: work.table)])
            .map { word in (word, field) }
    }

    /// Gives the words of the verbs of the tables. Each verb of a table names the field of its noun that has the verb
    /// as its name or as a tool name (``fieldVerbs``), else the field whose operation has the verb. The verbs of a
    /// table go in the order of their fields, so a synonym of two verbs names the first field, as its long name of
    /// step 1 does: `find` and `findFiles` both name `search`.
    ///
    /// - Parameter fields: The fields, in order.
    /// - Returns: The words.
    private func tableWords(of fields: [HintField]) -> [(word: String, field: HintField)] {
        tables.enumerated().flatMap { index, table in
            let tableFields = fields.filter { field in field.has(table, isGroupTable: index == 0) }
            let verbFields = table.verbs.keys.sorted().compactMap { verb -> (verb: String, field: Int)? in
                field(of: verb, among: tableFields).map { field in (verb, field) }
            }
            return verbFields.sorted { first, second in first.field < second.field }.flatMap { verb, field in
                verbWords(of: verb, in: table, for: tableFields[field])
            }
        }
    }

    /// Gives the field that a verb of a table names.
    ///
    /// - Parameters:
    ///   - verb: The verb of the table.
    ///   - fields: The fields of the noun of the table, in order.
    /// - Returns: The index of the field in `fields`, or `nil` when no field does the work of the verb.
    private func field(of verb: String, among fields: [HintField]) -> Int? {
        let operationVerb = operationVerbs[verb] ?? verb
        return fields.firstIndex { field in field.name == verb || fieldVerbs[field.name]?.contains(verb) == true }
            ?? fields.firstIndex { field in field.verb == operationVerb }
    }

    /// Gives the words of one verb of a table for its field: the verb, each synonym of the verb, each tool name of
    /// the field, and each of the verb and its synonyms with the noun of the field, for example `delete` and
    /// `deleteSession` for `trash`. A verb with its own noun in it, for example `removeDirectory`, gets no second
    /// noun: only its bare words.
    ///
    /// - Parameters:
    ///   - verb: The verb of the table.
    ///   - table: The table.
    ///   - field: The field of the verb.
    /// - Returns: The words.
    private func verbWords(
        of verb: String, in table: NounAliasTable, for field: HintField
    ) -> [(word: String, field: HintField)] {
        let bare = [verb] + (table.verbs[verb] ?? []) + (fieldVerbs[field.name] ?? [])
        let nouns = [field.nounName(in: table)]
        let long = Self.holdsNoun(verb) ? [] : table.fieldAliases(of: field.name, verb: verb, nouns: nouns)
        return (bare + long).map { word in (word, field) }
    }

    /// Tells if a verb of a table holds a noun of its own: a verb of more than one word, for example
    /// `removeDirectory`. A verb of the tables is one word, for example `delete`, or a verb and its noun.
    ///
    /// - Parameter verb: The verb of the table.
    /// - Returns: `true` for a verb with a noun in it.
    private static func holdsNoun(_ verb: String) -> Bool {
        verb != verb.lowercased()
    }

    /// Gives the long names of a read field of the query type that is not the field of an operation, for example
    /// `commit` of `git`: the catalog read of its name as a noun, `show` for one item and `list` for a list, with each synonym of the verb,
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
