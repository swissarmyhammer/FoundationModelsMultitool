import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the run of a document on the composed schema (M3 of the
/// unified namespace): the delegation of each group selection to ONE package
/// document, the variables, the fragments, the order of the writes, the error
/// paths, the merged extensions, the feeds, the strict names with their
/// corrections, and the introspection of the composed schema.
///
/// No package gives a group yet, so each case runs over the small Graphiti
/// packages of `ComposedGraphQLTestEndpoints.swift`.
@Suite("ComposedGraphQLDelegationTests")
struct ComposedGraphQLDelegationTests {
    /// The decoded response of a run.
    struct Response: Decodable {
        /// The `data` of the response.
        let data: Map?

        /// The `errors` of the response. The `IndexPath` of the GraphQL module does not decode a path, so each error
        /// is a map.
        let errors: [Map]?

        /// The `extensions` of the response.
        let extensions: Map?
    }

    /// The probe of the case.
    let probe = CompositionProbe()

    /// The composed schema of the `notes` and `tags` groups over ``probe``.
    let composed: ComposedGraphQLSchema

    /// Makes the composed schema of the case.
    ///
    /// - Throws: When a package schema or the composition fails.
    init() throws {
        composed = try ComposedGraphQLSchema(
            groups: [CompositionGroups.notes(probe: probe), CompositionGroups.tags(probe: probe)])
    }

    // MARK: - Helpers

    /// Runs a document on the composed schema, and gives the JSON text with sorted keys.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of its variables.
    ///   - viewer: The viewer of the call.
    ///   - session: The session of the call.
    /// - Returns: The response JSON text.
    /// - Throws: A fault of the run.
    private func run(
        _ query: String, variables: [String: Map] = [:], operationName: String? = nil, viewer: GraphQLViewer? = nil,
        session: String? = nil
    ) async throws -> String {
        try await asRootModel(viewer: viewer) {
            try await composed.execute(
                query: query, variables: variables, operationName: operationName, viewer: viewer, session: session,
                gate: .rootRunWithNoHostRule, formattedWith: .sortedKeys)
        }
    }

    /// Runs a document on the composed schema, and gives the decoded response.
    ///
    /// - Parameter query: The document.
    /// - Returns: The response.
    /// - Throws: A fault of the run, or a response that does not decode.
    private func response(_ query: String, operationName: String? = nil) async throws -> Response {
        try JSONDecoder().decode(Response.self, from: Data(try await run(query, operationName: operationName).utf8))
    }

    /// Gives the first response of a subscription on the composed schema.
    ///
    /// - Parameter query: The subscription document.
    /// - Returns: The response JSON text with sorted keys.
    /// - Throws: A fault of the run, or a stream with no response.
    private func firstEvent(of query: String) async throws -> String {
        let stream = try await composed.subscribe(
            query: query, viewer: nil, session: nil, gate: .rootRunWithNoHostRule, formattedWith: .sortedKeys)
        var iterator = stream.makeAsyncIterator()
        return try #require(try await iterator.next())
    }

    /// The documents that the packages ran, in the order of the runs.
    private var documents: [String] {
        probe.current.runs.map(\.document)
    }

    // MARK: - Delegation

    @Test("a group selection gives the data of the package field")
    func groupSelectionGivesThePackageData() async throws {
        #expect(
            try await run("{ notes { list(first: 1) { items { id title } } } }")
                == #"{"data":{"notes":{"list":{"items":[{"id":"n1","title":"One"}]}}}}"#)
    }

    @Test("a group selection becomes ONE package document with the package field under the name of the group field")
    func groupSelectionBecomesOnePackageDocument() async throws {
        _ = try await run("{ notes { list(first: 1) { items { id } } cursor } }")

        #expect(documents == ["query { list: notes(first: 1) { items { id } } cursor: cursor }"])
    }

    @Test("an alias of a group field stays the key of its data")
    func aliasOfAGroupFieldStays() async throws {
        #expect(
            try await run("{ notes { top: list(first: 1) { items { id } } } }")
                == #"{"data":{"notes":{"top":{"items":[{"id":"n1"}]}}}}"#)
    }

    @Test("an alias of a group stays the key of its data")
    func aliasOfAGroupStays() async throws {
        #expect(try await run("{ mine: notes { cursor } }") == #"{"data":{"mine":{"cursor":"2"}}}"#)
    }

    // MARK: - Repeated fields with no alias

    @Test("two unaliased fields of one name with distinct arguments each give their data, the second under an alias")
    func repeatedUnaliasedFieldsGetAliases() async throws {
        let query = #"{ notes { show(id: "n1") { id } show(id: "n2") { id } } }"#
        let response = try await response(query)

        #expect(response.errors == nil)
        #expect(
            try await run(query).hasPrefix(#"{"data":{"notes":{"show":{"id":"n1"},"show_2":{"id":"n2"}}}"#))
        #expect(response.extensions?["warnings", 0, "code"] == .string(RepeatedFieldAliasing.warningCode))
        let message = response.extensions?["warnings", 0, "message"].string ?? ""
        #expect(message.contains(#"show_2: show(id: "n2")"#))
        #expect(message.contains("a: show("))
    }

    @Test("three unaliased fields of one name each give their data, and the fields with one set of arguments merge")
    func threeRepeatedUnaliasedFieldsGetAliases() async throws {
        let output = try await run(
            #"{ notes { show(id: "n1") { id } show(id: "n2") { title } show(id: "n1") { title } } }"#)

        #expect(output.hasPrefix(#"{"data":{"notes":{"show":{"id":"n1","title":"One"},"show_2":{"title":"Two"}}}"#))
    }

    @Test("an unaliased field repeated inside a field of a group gets an alias too")
    func repeatedFieldUnderAFieldGetsAnAlias() async throws {
        let output = try await run(
            #"{ notes { list(first: 1) { items { id } } list(first: 2) { items { id } } } }"#)

        #expect(
            output.hasPrefix(
                #"{"data":{"notes":{"list":{"items":[{"id":"n1"}]},"list_2":{"items":[{"id":"n1"},{"id":"n2"}]}}}"#))
    }

    @Test("an alias for a repeated field skips a response key that the selection set has")
    func repeatedFieldAliasSkipsATakenKey() async throws {
        let output = try await run(#"{ notes { show_2: cursor show(id: "n1") { id } show(id: "n2") { id } } }"#)

        #expect(output.hasPrefix(#"{"data":{"notes":{"show":{"id":"n1"},"show_2":"2","show_3":{"id":"n2"}}}"#))
    }

    @Test("two unaliased fields of one name with the same arguments merge, with no alias and no warning")
    func repeatedFieldsWithTheSameArgumentsMerge() async throws {
        #expect(
            try await run(#"{ notes { show(id: "n1") { id } show(id: "n1") { title } } }"#)
                == #"{"data":{"notes":{"show":{"id":"n1","title":"One"}}}}"#)
    }

    // MARK: - An object field with no selection

    @Test("a field of an object type with no selection gets the fields of its type that give a value, and a warning")
    func objectFieldWithNoSelectionGetsItsLeafFields() async throws {
        let response = try await response(#"{ notes { show(id: "n1") } }"#)

        #expect(response.errors == nil)
        #expect(response.data?["notes"]["show"]["id"] == "n1")
        #expect(response.data?["notes"]["show"]["title"] == "One")
        #expect(response.extensions?["warnings", 0, "code"] == .string(MissingSelections.warningCode))
        let message = response.extensions?["warnings", 0, "message"].string ?? ""
        #expect(message.contains("notes.show"), "message: \(message)")
        #expect(message.contains("title"), "message: \(message)")
    }

    @Test("a list of an object type with no selection, under a field with a selection, gets the fields of its type")
    func objectListWithNoSelectionGetsItsLeafFields() async throws {
        let response = try await response("{ notes { list(first: 1) { items } } }")

        #expect(response.errors == nil)
        #expect(response.data?["notes"]["list"]["items"][0]["title"] == "One")
    }

    @Test("the selection goes after the arguments and the directives of the field, also with a ) in a comment")
    func selectionGoesAfterArgumentsAndDirectives() async throws {
        let response = try await response(
            #"{ notes { show(id: "n1", # a ) in a comment\#n) @include(if: true) cursor } }"#)

        #expect(response.errors == nil, "errors: \(String(describing: response.errors))")
        #expect(response.data?["notes"]["show"]["title"] == "One")
        #expect(response.extensions?["warnings"].array?.count == 1)
    }

    @Test("a document with each object field selected gets no added selection and no warning")
    func selectedObjectFieldsGetNoWarning() async throws {
        let response = try await response(#"{ notes { show(id: "n2") { id } } }"#)

        #expect(response.data?["notes"]["show"].dictionary?.keys.contains("title") == false)
        #expect(response.extensions?.dictionary?["warnings"] == nil)
    }

    // MARK: - Query fields in a mutation

    @Test("a mutation that selects only query fields of a group runs as a query, with a warning")
    func mutationOfQueryFieldsRunsAsAQuery() async throws {
        let response = try await response(#"mutation { notes { show(id: "n1") { title } cursor } }"#)

        #expect(response.errors == nil)
        #expect(response.data?["notes"]["show"]["title"] == "One")
        #expect(response.extensions?["warnings", 0, "code"] == .string(QueryFieldsInMutation.warningCode))
        let message = response.extensions?["warnings", 0, "message"].string ?? ""
        #expect(message.contains("notes.show"), "message: \(message)")
        #expect(documents.allSatisfy { document in document.hasPrefix("query") }, "documents: \(documents)")
    }

    @Test("a mutation that mixes mutation fields and query fields is refused with a correction that names a query")
    func mutationMixingQueryFieldsIsRefused() async throws {
        let response = try await response(
            #"mutation { notes { show(id: "n1") { title } pin(input: {id: "n1"}) { id } } }"#)

        #expect(response.data == nil)
        let error = response.errors?.first
        #expect(error?["extensions", "code"] == .string(GraphQLToolkitError.graphQLValidationFailed(detail: "").code))
        let message = error?["message"].string ?? ""
        #expect(message.contains("notes.show"), "message: \(message)")
        #expect(message.contains("query {"), "message: \(message)")
        #expect(documents.isEmpty, "documents: \(documents)")
    }

    @Test("a mutation of mutation fields gets no query rewrite and no warning about it")
    func mutationOfMutationFieldsIsUnchanged() async throws {
        let response = try await response(#"mutation { notes { pin(input: {id: "n1"}) { id } } }"#)

        let codes = response.extensions?["warnings"].array?.compactMap { warning in warning["code"].string } ?? []
        #expect(!codes.contains(QueryFieldsInMutation.warningCode))
        #expect(response.data?["notes"]["pin"]["id"] == "n1")
    }

    // MARK: - Item fields on a page

    @Test("item fields selected on a page go into items, with a warning")
    func itemFieldsOnAPageGoIntoItems() async throws {
        let response = try await response("{ notes { list(first: 1) { title kind } } }")

        #expect(response.errors == nil)
        #expect(response.data?["notes"]["list"]["items"][0]["title"] == "One")
        #expect(response.extensions?["warnings", 0, "code"] == .string(PageItems.warningCode))
        let message = response.extensions?["warnings", 0, "message"].string ?? ""
        #expect(message.contains("notes.list"), "message: \(message)")
        #expect(message.contains("items { title kind }"), "message: \(message)")
    }

    @Test("a selection on a page with a field of the page itself is not moved")
    func pageFieldsStay() async throws {
        let response = try await response("{ notes { list(first: 1) { items { id } } } }")

        #expect(response.extensions?.dictionary?["warnings"] == nil)
        #expect(response.data?["notes"]["list"]["items"][0]["id"] == "n1")
    }

    // MARK: - Page-size arguments by another name

    @Test("a page-size argument by another name runs as the page-size argument of the field, with a warning",
        arguments: ["limit", "top", "max", "count", "pageSize", "n", "size", "take"])
    func pageSizeSynonymRuns(name: String) async throws {
        let output = try await run("{ notes { list(\(name): 1) { items { id } } } }")

        #expect(output.hasPrefix(#"{"data":{"notes":{"list":{"items":[{"id":"n1"}]}}}"#), "output: \(output)")
        #expect(output.contains(PageSizeArgument.warningCode), "output: \(output)")
    }

    @Test("a page-size synonym that the call also gives as the page-size argument stays an error")
    func pageSizeSynonymWithTheArgumentStaysAnError() async throws {
        let response = try await response("{ notes { list(first: 1, limit: 2) { items { id } } } }")

        #expect(response.errors?.isEmpty == false)
    }

    @Test("last stays an error on a field that pages only from the start")
    func lastStaysAnError() async throws {
        let response = try await response("{ notes { list(last: 1) { items { id } } } }")

        #expect(response.errors?.isEmpty == false)
    }

    // MARK: - Path and items in another place, an empty selection (default24b django__django-14855)

    @Test("an id by another name runs as the id argument of the field, with a warning",
        arguments: ["path", "file", "ref"])
    func idSynonymRuns(name: String) async throws {
        let output = try await run("{ notes { show(\(name): \"n1\") { title } } }")

        #expect(output.hasPrefix(#"{"data":{"notes":{"show":{"title":"One"}}}"#), "output: \(output)")
        #expect(output.contains(IDArgument.warningCode), "output: \(output)")
    }

    @Test("items selected on a type that has one page field go into that page field, with a warning")
    func itemsGoIntoThePageField() async throws {
        let output = try await run("{ notes { items { id } } }")

        #expect(output.contains(#""notes":{"list":{"items":[{"id":"n1"}"#), "output: \(output)")
        #expect(output.contains(PageFieldItems.warningCode), "output: \(output)")
    }

    @Test("an empty selection is removed and the field gets its fields, with a warning")
    func emptySelectionIsFilled() async throws {
        let output = try await run("{ notes { list(first: 1) { items { } } } }")

        #expect(output.contains(#""id":"n1""#), "output: \(output)")
        #expect(output.contains(UnclosedBrackets.emptySelectionWarningCode), "output: \(output)")
    }

    @Test("an empty input object stays as it is")
    func emptyInputObjectStays() async throws {
        let response = try await response("mutation { notes { add(input: {}) { id } } }")

        #expect(response.errors?.isEmpty == false)
        #expect(response.extensions?["warnings"] == nil)
    }

    // MARK: - Search arguments and operation names (default24b django__django-14915, django__django-14997)

    @Test("an operation name that names no operation of a document of one operation is left out, with a warning",
        arguments: ["query Notes { notes { list(first: 1) { items { id } } } }", "{ notes { list(first: 1) { items { id } } } }"])
    func mismatchedOperationNameIsIgnored(query: String) async throws {
        let output = try await run(query, operationName: "Other")

        #expect(output.hasPrefix(#"{"data":{"notes":{"list":{"items":[{"id":"n1"}]}}}"#), "output: \(output)")
        #expect(output.contains(ComposedGraphQLSchema.operationNameIgnoredWarningCode), "output: \(output)")
    }

    @Test("an operation name that names no operation of a document of two operations stays an error")
    func mismatchedOperationNameOfTwoStaysAnError() async throws {
        let response = try await response(
            "query A { notes { cursor } } query B { notes { cursor } }", operationName: "Other")

        #expect(response.errors?.isEmpty == false)
    }

    // MARK: - Enum values and ID variables

    @Test("an enum value in a quoted string or in another case runs as the value of the enum, with a warning",
        arguments: [#""checklist""#, "checklist", "Checklist", #""CHECKLIST""#])
    func enumValueInAnotherFormMatches(value: String) async throws {
        let response = try await response(
            "mutation { notes { add(input: { title: \"x\", kind: \(value) }) { kind } } }")

        #expect(response.errors == nil, "errors: \(String(describing: response.errors))")
        #expect(response.data?["notes"]["add"]["kind"] == "CHECKLIST")
        #expect(response.extensions?["warnings", 0, "code"] == .string(EnumValueMatch.warningCode))
    }

    @Test("an enum value that matches no value of the enum stays an error")
    func unknownEnumValueStaysAnError() async throws {
        let response = try await response(#"mutation { notes { add(input: { title: "x", kind: "bullet" }) { kind } } }"#)

        #expect(response.errors?.isEmpty == false)
    }

    @Test("an ID variable in a String position runs as a String variable, with a warning, as String in ID does")
    func idVariableInAStringPositionRuns() async throws {
        let output = try await run(
            #"query ($id: ID!) { notes { show(id: $id) { title } } }"#, variables: ["id": "n1"])

        #expect(output.hasPrefix(#"{"data":{"notes":{"show":{"title":"One"}}}"#), "output: \(output)")
        #expect(output.contains(VariableIDType.warningCode), "output: \(output)")
    }

    @Test("two groups of one document each run one package document")
    func twoGroupsRunTwoDocuments() async throws {
        _ = try await run("{ notes { cursor } tags { list { name } } }")

        #expect(probe.current.runs.map(\.package).sorted() == ["notes", "tags"])
    }

    @Test("a group selection with only __typename runs no package document")
    func typenameOnlyRunsNoPackageDocument() async throws {
        _ = try await run("{ notes { __typename } }")

        #expect(documents.isEmpty)
    }

    @Test("__typename of a group gives the group type")
    func typenameOfAGroupGivesTheGroupType() async throws {
        #expect(try await run("{ notes { __typename } }") == #"{"data":{"notes":{"__typename":"NotesQuery"}}}"#)
    }

    @Test("a value of an interface type of a package resolves to its object type")
    func interfaceValueResolves() async throws {
        #expect(
            try await run(#"{ notes { node(id: "n2") { id ... on Note { title } } } }"#)
                == #"{"data":{"notes":{"node":{"id":"n2","title":"Two"}}}}"#)
    }

    @Test("a value of an interface type with two object types resolves to the object type of the package")
    func interfaceValueOfTheSecondTypeResolves() async throws {
        #expect(
            try await run(#"{ notes { node(id: "f1") { id ... on Note { title } ... on Folder { name } } } }"#)
                == #"{"data":{"notes":{"node":{"id":"f1","name":"Docs"}}}}"#)
    }

    @Test("a JSON list with null, an enum value and a DateTime value go through the run")
    func scalarAndEnumValuesGoThroughTheRun() async throws {
        #expect(
            try await run(#"{ notes { show(id: "n1") { meta kind created } } }"#)
                == #"{"data":{"notes":{"show":{"created":"2026-12-08T00:00:00.000Z","kind":"CHECKLIST","#
                + #""meta":[1,null]}}}}"#)
    }

    @Test("an alias __typename of another field under an interface type does not clash with the asked type")
    func typenameAliasUnderAnInterfaceDoesNotClash() async throws {
        #expect(
            try await run(#"{ notes { node(id: "n2") { __typename: id ... on Note { title } } } }"#)
                == #"{"data":{"notes":{"node":{"__typename":"n2","title":"Two"}}}}"#)
    }

    // MARK: - Literals

    /// Gives the root fields of the one package document of a run, and the value of the argument `id` of each.
    ///
    /// - Returns: The value of `id` of each root field of the package document.
    /// - Throws: When the package ran no document, or a document that does not parse.
    private func idArgumentsOfThePackageDocument() throws -> [String?] {
        let document = try parse(source: try #require(documents.first))
        let operation = try #require(document.definitions.first as? OperationDefinition)
        return operation.selectionSet.selections.map { selection in
            ((selection as? Field)?.arguments.first?.value as? StringValue)?.value
        }
    }

    @Test("a string literal with quotes and braces reaches the package as one field with the same value")
    func hostileStringLiteralIsOneArgument() async throws {
        _ = try await run(#"{ notes { show(id: "a\" } evil: delete(id: \"1\") { ok } x: list(filter: \"") { id } } }"#)

        #expect(try idArgumentsOfThePackageDocument() == [#"a" } evil: delete(id: "1") { ok } x: list(filter: ""#])
    }

    @Test("a block string with an escaped triple quote and a backslash reaches the package with the same value")
    func blockStringIsOneArgument() async throws {
        _ = try await run(#"{ notes { show(id: """a \""" b \ c""") { id } } }"#)

        #expect(try idArgumentsOfThePackageDocument() == [#"a """ b \ c"#])
    }

    // MARK: - Variables

    @Test("a package document declares only the variables that it reads")
    func packageDocumentDeclaresOnlyItsVariables() async throws {
        _ = try await run(
            "query ($n: Int, $m: Int) { notes { list(first: $n) { items { id } } } tags { list(first: $m) { name } } }",
            variables: ["n": 1, "m": 2])

        #expect(probe.current.runs.first { run in run.package == "notes" }?.variables == ["n": 1])
    }

    @Test("a variable of a package document keeps its definition")
    func variableKeepsItsDefinition() async throws {
        _ = try await run("query ($n: Int = 1) { notes { list(first: $n) { items { id } } } }")

        #expect(documents == ["query ($n: Int = 1) { list: notes(first: $n) { items { id } } }"])
    }

    // MARK: - Fragments

    @Test("a fragment on the group type moves onto the package root type")
    func fragmentOnTheGroupTypeMoves() async throws {
        _ = try await run("{ notes { ...Top } } fragment Top on NotesQuery { list(first: 1) { items { id } } }")

        #expect(
            documents == ["query { ...Top } fragment Top on Query { list: notes(first: 1) { items { id } } }"])
    }

    @Test("a fragment on the group type moves onto the root type that the package SDL names")
    func fragmentMovesOntoThePackageRootTypeName() async throws {
        let endpoint = RootNamedEndpoint()
        let labels = endpoint.group
        _ = try await ComposedGraphQLSchema(groups: [labels]).execute(
            query: "{ labels { ...All } } fragment All on LabelsQuery { list }", viewer: nil, session: nil,
            gate: .rootRunWithNoHostRule)

        #expect(endpoint.documents.current == ["query { ...All } fragment All on RootQuery { list: labels }"])
    }

    @Test("a fragment on the group type gives the data of its fields")
    func fragmentOnTheGroupTypeGivesData() async throws {
        #expect(
            try await run("{ notes { ...Top } } fragment Top on NotesQuery { list(first: 1) { items { id } } }")
                == #"{"data":{"notes":{"list":{"items":[{"id":"n1"}]}}}}"#)
    }

    @Test("an inline fragment on the group type gives the data of its fields")
    func inlineFragmentOnTheGroupTypeGivesData() async throws {
        #expect(
            try await run("{ notes { ... on NotesQuery { cursor } } }") == #"{"data":{"notes":{"cursor":"2"}}}"#)
    }

    @Test("a fragment on a package type goes into the package document as it is")
    func fragmentOnAPackageTypeIsCopied() async throws {
        #expect(
            try await run("{ notes { list(first: 1) { items { ...Title } } } } fragment Title on Note { title }")
                == #"{"data":{"notes":{"list":{"items":[{"title":"One"}]}}}}"#)
    }

    // MARK: - Mutations

    @Test("the writes of a mutation run in the order of the document, across groups")
    func writesRunInTheOrderOfTheDocument() async throws {
        _ = try await run(
            #"""
            mutation {
              notes { a: add(input: {title: "a"}) { id } b: add(input: {title: "b"}) { id } }
              tags { add(input: {name: "c"}) { name } }
              more: notes { add(input: {title: "d"}) { id } }
            }
            """#)

        #expect(probe.current.writes == ["notes.add a", "notes.add b", "tags.add c", "notes.add d"])
    }

    @Test("a mutation group selection becomes ONE package mutation document")
    func mutationBecomesOnePackageDocument() async throws {
        _ = try await run(#"mutation { notes { add(input: {title: "a"}) { id } } }"#)

        #expect(documents == [#"mutation { add: addNote(input: { title: "a" }) { id } }"#])
    }

    // MARK: - Errors

    @Test("the path of a package error moves under the group")
    func errorPathMovesUnderTheGroup() async throws {
        let errors = try await response(#"mutation { notes { trash(input: {id: "gone"}) { id } } }"#).errors

        #expect(errors?.map { error in error["path"] } == [["notes", "trash"]])
    }

    @Test("the path of a package error keeps the aliases of the group and of the field")
    func errorPathKeepsTheAliases() async throws {
        let errors = try await response(#"mutation { mine: notes { gone: trash(input: {id: "x"}) { id } } }"#).errors

        #expect(errors?.map { error in error["path"] } == [["mine", "gone"]])
    }

    @Test("a package error keeps its extensions.code")
    func errorKeepsItsCode() async throws {
        let errors = try await response(#"{ notes { show(id: "gone") { id } } }"#).errors

        #expect(errors?.map { error in error["extensions", "code"] } == ["NOT_FOUND"])
    }

    @Test("a package error at a field that is not null gives the group null and the one package error")
    func errorAtANonNullFieldGivesOneError() async throws {
        let response = try await response(#"{ notes { show(id: "gone") { id } cursor } }"#)
        let errors: [Map] = response.errors?.map { error in [error["path"], error["extensions", "code"]] } ?? []
        let expected: [Map] = [["notes": nil], [["notes", "show"], "NOT_FOUND"]]

        #expect([response.data ?? .undefined] + errors == expected)
    }

    @Test("a package response with data and an error gives both, the error under the group")
    func dataAndErrorTogether() async throws {
        let response = try await response(#"{ notes { cursor node(id: "gone") { id } } }"#)
        let paths: [Map] = response.errors?.map { error in error["path"] } ?? []
        // The root fields of a query run at the same time, so the keys of `data` can come in any order.
        let notes = response.data?["notes"] ?? .undefined
        let expected: [Map] = ["2", nil, ["notes", "node"]]

        #expect([notes["cursor"], notes["node"]] + paths == expected)
    }

    @Test("a package error with no path gets the path of its group")
    func errorWithNoPathGetsTheGroupPath() async throws {
        var endpoint = RootNamedEndpoint()
        endpoint.response = #"{"errors":[{"message":"Boom.","extensions":{"code":"BOOM"}}]}"#

        #expect(
            try await ComposedGraphQLSchema(groups: [endpoint.group]).execute(
                query: "{ labels { list } }", viewer: nil, session: nil, gate: .rootRunWithNoHostRule,
                formattedWith: .sortedKeys)
                == #"{"data":{"labels":null},"#
                + #""errors":[{"extensions":{"code":"BOOM"},"message":"Boom.","path":["labels"]}]}"#)
    }

    @Test("a group that fails in a mutation is null, and the data of another group stays")
    func failedGroupKeepsTheDataOfAnotherGroup() async throws {
        let response = try await response(
            #"mutation { tags { add(input: {name: "c"}) { name } } notes { pin(input: {id: "gone"}) { id } } }"#)

        let data = response.data ?? .undefined
        let expected: [Map] = [["add": ["name": "c"]], nil]

        #expect([data["tags"], data["notes"]] == expected)
    }

    // MARK: - Extensions

    @Test("the warnings of a package go into the composed response")
    func packageWarningsAreMerged() async throws {
        let extensions = try await response(#"mutation { notes { pin(input: {id: "n1"}) { id } } }"#).extensions

        #expect(extensions?["warnings", 0, "code"] == .string(CompositionNotesResolver.pinWarningCode))
    }

    @Test("the composed response has no extensions.rewrites")
    func composedResponseHasNoRewrites() async throws {
        let extensions = try await response(#"mutation { notes { pin(input: {id: "n1"}) { id } } }"#).extensions

        #expect(extensions?.dictionary?["rewrites"] == nil)
    }

    @Test("a package warning starts with the group in the composed response")
    func packageWarningNamesTheGroup() async throws {
        let extensions = try await response(#"mutation { notes { pin(input: {id: "n1"}) { id } } }"#).extensions

        #expect(
            extensions?["warnings", 0, "message"]
                == .string("In the group `notes`: \(CompositionNotesResolver.pinWarning)"))
    }

    @Test("another extensions key of two selections of one group keeps both, under each response key")
    func otherPackageExtensionIsKeyedByTheResponseKey() async throws {
        let transactions = try ComposedGraphQLSchema(groups: [CompositionGroups.notes(probe: probe, transaction: "t1")])

        #expect(
            try await transactions.execute(
                query: "{ a: notes { cursor } b: notes { cursor } }", viewer: nil, session: nil,
                gate: .rootRunWithNoHostRule,
                formattedWith: .sortedKeys)
                == #"{"data":{"a":{"cursor":"2"},"b":{"cursor":"2"}},"#
                + #""extensions":{"groups":{"a":{"txn":"t1"},"b":{"txn":"t1"}}}}"#)
    }

    @Test("another extensions key of a package goes under extensions.groups.<group>")
    func otherPackageExtensionGoesUnderTheGroup() async throws {
        let transactions = try ComposedGraphQLSchema(
            groups: [CompositionGroups.notes(probe: probe, transaction: "t1"), CompositionGroups.tags(probe: probe)])

        #expect(
            try await transactions.execute(
                query: "{ notes { cursor } tags { list(first: 1) { name } } }", viewer: nil, session: nil,
                gate: .rootRunWithNoHostRule,
                formattedWith: .sortedKeys)
                == #"{"data":{"notes":{"cursor":"2"},"tags":{"list":[{"name":"red"}]}},"#
                + #""extensions":{"groups":{"notes":{"txn":"t1"}}}}"#)
    }

    @Test("another extensions key of a package feed goes under extensions.groups.<group>")
    func otherPackageFeedExtensionGoesUnderTheGroup() async throws {
        let endpoint = RootNamedEndpoint()
        let labels = endpoint.group
        var events = try await ComposedGraphQLSchema(groups: [labels]).subscribe(
            query: "subscription { labelsChanged }", viewer: nil, session: nil, gate: .rootRunWithNoHostRule,
            formattedWith: .sortedKeys
        ).makeAsyncIterator()

        #expect(
            try await events.next()
                == #"{"data":{"labelsChanged":"red"},"extensions":{"groups":{"labelsChanged":{"txn":"t1"}},"#
                + #""warnings":[{"code":"LATE","message":"In the group `labels`: Late."}]}}"#)
    }

    @Test("a feed document with a variable that it does not read fails validation")
    func feedWithAnUnreadVariableFailsValidation() async throws {
        var events = try await ComposedGraphQLSchema(groups: [RootNamedEndpoint().group]).subscribe(
            query: "subscription ($unread: Int) { labelsChanged }", viewer: nil, session: nil,
            gate: .rootRunWithNoHostRule
        ).makeAsyncIterator()
        let event = try JSONDecoder().decode(Response.self, from: Data(try #require(try await events.next()).utf8))

        #expect(event.errors?.first?["extensions", "code"] == .string(GraphQLReply.validationFailedCode))
    }

    @Test("a near-miss name of a feed is refused with a correction that names the feed")
    func nearMissFeedNameIsRefused() async throws {
        var events = try await ComposedGraphQLSchema(groups: [RootNamedEndpoint().group]).subscribe(
            query: "subscription { labelChanged }", viewer: nil, session: nil, gate: .rootRunWithNoHostRule
        ).makeAsyncIterator()
        let event = try JSONDecoder().decode(Response.self, from: Data(try #require(try await events.next()).utf8))
        let realNames = GraphQLReply.names(in: event.errors?.first?["extensions", "correction"].string ?? "")

        #expect(realNames.contains("labelsChanged"), "names: \(realNames)")
    }

    // MARK: - Feeds

    @Test("<group>Changed delegates to the package feed changes")
    func groupChangedDelegatesToChanges() async throws {
        #expect(
            try await firstEvent(of: #"subscription { notesChanged(after: "0") { cursor id } }"#)
                == #"{"data":{"notesChanged":{"cursor":"1","id":"n1"}}}"#)
    }

    @Test("<group>Changed runs the package feed under the name of the composed field")
    func groupChangedRunsThePackageFeed() async throws {
        _ = try await firstEvent(of: #"subscription { notesChanged(after: "0") { cursor } }"#)

        #expect(documents == [#"subscription { notesChanged: changes(after: "0") { cursor } }"#])
    }

    @Test("a subscription with two feeds is refused, and no package feed starts")
    func twoFeedsAreRefused() async throws {
        let event = try await firstEvent(of: "subscription { notesChanged { cursor } notesPins { id } }")

        #expect(event.contains("GRAPHQL_VALIDATION_FAILED") && documents.isEmpty)
    }

    @Test("a feed that @skip leaves out does not count, so the one other feed runs")
    func skippedFeedDoesNotCount() async throws {
        _ = try await firstEvent(of: "subscription { notesChanged { cursor } notesPins @skip(if: true) { id } }")

        #expect(documents == ["subscription { notesChanged: changes { cursor } }"])
    }

    @Test("a subscription of only __typename is refused")
    func typenameOnlySubscriptionIsRefused() async throws {
        #expect(try await firstEvent(of: "subscription { __typename }").contains("GRAPHQL_VALIDATION_FAILED"))
    }

    @Test("the cancel of a composed feed ends the package feed")
    func cancelEndsThePackageFeed() async throws {
        let (ended, endedContinuation) = AsyncStream.makeStream(of: Void.self)
        var endpoint = RootNamedEndpoint()
        endpoint.events = {
            AsyncThrowingStream { continuation in
                continuation.yield(RootNamedEndpoint.eventWithExtensions)
                continuation.onTermination = { _ in endedContinuation.yield() }
            }
        }
        let stream = try await ComposedGraphQLSchema(groups: [endpoint.group]).subscribe(
            query: "subscription { labelsChanged }", viewer: nil, session: nil, gate: .rootRunWithNoHostRule)
        let reader = Task {
            for try await _ in stream {}
        }
        reader.cancel()
        var endings = ended.makeAsyncIterator()

        #expect(await endings.next() != nil)
    }

    @Test("a fault in the stream of a package feed ends the composed feed with the fault")
    func faultInThePackageFeedEndsTheComposedFeed() async throws {
        var endpoint = RootNamedEndpoint()
        endpoint.events = {
            AsyncThrowingStream { continuation in continuation.finish(throwing: CompositionFeedFault()) }
        }
        let stream = try await ComposedGraphQLSchema(groups: [endpoint.group]).subscribe(
            query: "subscription { labelsChanged }", viewer: nil, session: nil, gate: .rootRunWithNoHostRule)

        await #expect(throws: CompositionFeedFault.self) {
            for try await _ in stream {}
        }
    }

    @Test("a coded error that ends a package feed gives one last response with its code, and the feed ends")
    func codedErrorInThePackageFeedGivesALastResponse() async throws {
        var endpoint = RootNamedEndpoint()
        endpoint.events = {
            AsyncThrowingStream { continuation in continuation.finish(throwing: CompositionFeedCodedFault()) }
        }
        let stream = try await ComposedGraphQLSchema(groups: [endpoint.group]).subscribe(
            query: "subscription { labelsChanged }", viewer: nil, session: nil, gate: .rootRunWithNoHostRule)
        let codes = try await stream.reduce(into: [Map]()) { codes, event in
            let response = try JSONDecoder().decode(Response.self, from: Data(event.utf8))
            codes += (response.errors ?? []).map { error in error["extensions", "code"] }
        }

        #expect(codes == [.string(CompositionFeedCodedFault().code)])
    }

    @Test("an extra feed <group><Feed> delegates to its package feed")
    func extraFeedDelegates() async throws {
        _ = try await firstEvent(of: "subscription { notesPins { id } }")

        #expect(documents == ["subscription { notesPins: pins { id } }"])
    }

    // MARK: - Names and introspection

    @Test("a near-miss name of a group field runs no package document")
    func nearMissNameRunsNoPackageDocument() async throws {
        _ = try await run(#"mutation { notes { create(input: {title: "x"}) { id } } }"#)

        #expect(documents.isEmpty)
    }

    @Test("a near-miss name of a group field fails validation")
    func nearMissNameFailsValidation() async throws {
        let errors = try await response(#"mutation { notes { create(input: {title: "x"}) { id } } }"#).errors

        #expect(errors?.map { error in error["extensions", "code"] } == [.string(GraphQLReply.validationFailedCode)])
    }

    @Test("the correction of a near-miss name of a group field lists the real fields of the group")
    func nearMissNameCorrectionListsTheFields() async throws {
        let errors = try await response(#"mutation { notes { create(input: {title: "x"}) { id } } }"#).errors

        let realNames = GraphQLReply.names(in: errors?.first?["extensions", "correction"].string ?? "")

        #expect(realNames.contains(GraphQLCatalogGroup.Standard.add), "names: \(realNames)")
    }

    @Test("the correction of a wrong name of a group field gives the name hint of the group")
    func wrongNameCorrectionGivesTheNameHint() async throws {
        let errors = try await response(#"mutation { notes { delete(input: {id: "n1"}) { id } } }"#).errors

        #expect(errors?.first?["extensions", "correction"].string?.contains(#"Did you mean "trash"?"#) == true)
    }

    @Test("the exact name of a group field runs")
    func exactGroupFieldNameRuns() async throws {
        _ = try await run(#"mutation { notes { pin(input: {id: "n1"}) { id } } }"#)

        #expect(documents == [#"mutation { pin: pinNote(input: { id: "n1" }) { id } }"#])
    }

    @Test("introspection runs on the composed schema")
    func introspectionRunsOnTheComposedSchema() async throws {
        #expect(
            try await run(#"{ __type(name: "TagsMutation") { fields { name } } }"#)
                == #"{"data":{"__type":{"fields":[{"name":"add"}]}}}"#)
    }

    @Test("introspection runs no package document")
    func introspectionRunsNoPackageDocument() async throws {
        _ = try await run(#"{ __type(name: "NotesQuery") { name } }"#)

        #expect(documents.isEmpty)
    }

    // MARK: - The call

    @Test("the package document runs with the viewer of the call")
    func packageRunsWithTheViewerOfTheCall() async throws {
        let viewer = GraphQLViewer(clientId: "app")
        _ = try await run("{ notes { cursor } }", viewer: viewer)

        #expect(probe.current.runs.map(\.viewer) == [viewer])
    }

    @Test("the endpoint resolver of a group gets the session of the call")
    func endpointResolverGetsTheSession() async throws {
        _ = try await run("{ notes { cursor } }", session: "s1")

        // The composition asks no group for its endpoint; the call asks the group that it selects with its session.
        #expect(probe.current.sessions == ["s1"])
    }

    @Test("the tool context of the call reaches the package resolver")
    func toolContextReachesThePackageResolver() async throws {
        let context = ToolContext(
            sessionID: ULID(), runPlane: RunPlane(userPresence: .interactive), sink: RecordingEventSink(),
            tool: "graphql", op: "graphql",
            completionToken: ToolContext.makeCompletionToken(), isCancelled: { false },
            inlineSettleGrace: FormerDefaults.inlineSettleGrace, correctiveRetryCap: nil,
            // No folder: the test reads only the completion token, and no resolver reads a folder.
            personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: nil)
        _ = try await ToolContext.$current.withValue(context) {
            try await run("{ notes { list(first: 1) { items { id } } } }")
        }

        #expect(probe.current.completionTokens == [context.completionToken])
    }
}
