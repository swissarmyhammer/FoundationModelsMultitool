import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the model tool `graphql` (M5 of the unified namespace): the run of one document on the one endpoint
/// `sah` of the session, with no viewer, the group set of the session, the field checks of the host and the child-run
/// test; the generated map in its description; `tools.graphql` in a snippet; and the mount order.
///
/// No package gives a group yet, so each case uses the test groups `notes` and `tags` of
/// `ComposedGraphQLTestEndpoints.swift`.
@Suite("UnifiedGraphQLToolTests", .ownsTemporaryDirectories)
struct UnifiedGraphQLToolTests {
    /// The decoded response of a call.
    typealias Response = ComposedGraphQLScopeTests.Response

    /// A document that lists the first note.
    static let listQuery = "{ notes { list(first: 1) { items { id } } } }"

    /// The probe of the case.
    let probe = CompositionProbe()

    // MARK: - Helpers

    /// Gives the `notes` group (with the marks of the pre-pass cases) and the `tags` group, in that order.
    ///
    /// - Returns: The groups.
    /// - Throws: An error of the schema builder of a test package.
    private func groups() throws -> [GraphQLCatalogGroup] {
        [
            try CompositionGroups.notes(probe: probe),
            try CompositionGroups.tags(probe: probe),
        ]
    }

    /// Gives a registry with no tool and the groups of ``groups()``.
    ///
    /// - Parameters:
    ///   - innerCallCheck: The check of the host before each call inside a snippet.
    /// - Returns: The registry.
    /// - Throws: An error of the schema builder of a test package.
    private func registry(innerCallCheck: InnerCallCheck? = nil) throws -> MultiTool.Registry {
        MultiTool.Registry(
            surface: APISurface(entries: []), tools: [:], graphQLGroups: try groups(), innerCallCheck: innerCallCheck)
    }

    /// Gives the `graphql` tool that the mount of a registry vends.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The tool.
    /// - Throws: An error of the mount, or no `graphql` tool in it.
    private static func graphQLTool(of registry: MultiTool.Registry) throws -> UnifiedGraphQLTool {
        try #require(try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
    }

    /// Gives the `runCode` tool that the mount of a registry vends.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The tool.
    /// - Throws: An error of the mount, or no `runCode` tool in it.
    private static func runCode(of registry: MultiTool.Registry) throws -> MultiTool {
        try #require(try registry.makeSessionTools(selection: nil).compactMap { $0 as? MultiTool }.first)
    }

    /// Calls the `graphql` tool of the groups of ``groups()``, and decodes the response.
    ///
    /// - Parameters:
    ///   - query: The document.
    /// - Returns: The response.
    /// - Throws: A fault of the call, or a response that does not decode.
    private func call(_ query: String) async throws -> Response {
        let tool = try Self.graphQLTool(of: try registry())
        return try Self.decoded(try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: query)) })
    }

    /// Decodes a response.
    ///
    /// - Parameter json: The JSON text of the response.
    /// - Returns: The response.
    /// - Throws: A response that does not decode.
    private static func decoded(_ json: String) throws -> Response {
        try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    // MARK: - The run of a document

    @Test("a query runs on the groups and gives its data")
    func queryGivesItsData() async throws {
        let response = try await call(Self.listQuery)

        #expect(response.data?["notes"]["list"]["items"][0]["id"] == "n1")
    }

    @Test("a mutation runs on the groups and gives its data")
    func mutationGivesItsData() async throws {
        let response = try await call(#"mutation { tags { add(input: {name: "x"}) { name } } }"#)

        #expect(response.data?["tags"]["add"]["name"] == "x")
    }

    // MARK: - Unclosed brackets

    @Test("a mutation short of its last brace runs, with the brace added and a warning that says so")
    func mutationShortOfItsLastBraceRuns() async throws {
        let response = try await call(#"mutation { tags { add(input: { name: "x" }) { name } }"#)

        #expect(response.errors == nil)
        #expect(response.data?["tags"]["add"]["name"] == "x")
        #expect(response.extensions?["warnings", 0, "code"] == .string(UnclosedBrackets.warningCode))
        #expect(response.extensions?["warnings", 0, "message"].string?.contains("1 `}`") == true)
    }

    /// `{ git { status { } } }` gave 'Expected Name, found }' (default24b django__django-14855).
    @Test("an empty selection set runs through the tool, with its fields and a warning")
    func emptySelectionRunsThroughTheTool() async throws {
        let response = try await call("{ notes { list(first: 1) { items { } } } }")

        #expect(response.errors == nil)
        #expect(response.data?["notes"]["list"]["items"][0]["id"] == "n1")
        #expect(response.extensions?["warnings", 0, "code"] == .string(UnclosedBrackets.emptySelectionWarningCode))
    }

    /// 'Unknown operation named ...' (default24b django__django-14997).
    @Test("an operation name that names no operation of a document of one operation runs through the tool")
    func mismatchedOperationNameRunsThroughTheTool() async throws {
        let tool = try Self.graphQLTool(of: try registry())

        let response = try Self.decoded(
            try await asRootModel {
                try await tool.call(
                    arguments: GraphQLArguments(query: Self.listQuery, variables: [:], operationName: "Other"))
            })

        #expect(response.errors == nil)
        #expect(response.data?["notes"]["list"]["items"][0]["id"] == "n1")
        #expect(
            response.extensions?["warnings", 0, "code"] == .string(ComposedGraphQLSchema.operationNameIgnoredWarningCode))
    }

    @Test("a query short of four braces runs, with the four braces added")
    func queryShortOfFourBracesRuns() async throws {
        let response = try await call("{ notes { list(first: 1) { items { id")

        #expect(response.errors == nil)
        #expect(response.data?["notes"]["list"]["items"][0]["id"] == "n1")
        #expect(response.extensions?["warnings", 0, "message"].string?.contains("4 `}`") == true)
    }

    @Test("a brace inside a string of the document does not count")
    func braceInsideAStringDoesNotCount() async throws {
        let response = try await call(#"mutation { tags { add(input: { name: "{ \" {" }) { name } }"#)

        #expect(response.errors == nil)
        #expect(response.data?["tags"]["add"]["name"] == #"{ " {"#)
    }

    @Test("a balanced document gets no warning about brackets")
    func balancedDocumentGetsNoBracketWarning() async throws {
        let response = try await call(Self.listQuery)

        #expect(response.extensions?.dictionary?["warnings"] == nil)
    }

    @Test("a document that adding closers does not mend gives a parse error that names the count of each bracket")
    func unmendedDocumentNamesTheBracketCounts() async throws {
        let response = try await call("{ notes { list(first: 1) { items { id } } } } cursor }")

        #expect(response.firstCode == GraphQLToolkitError.graphQLParseFailed(detail: "").code)
        let message = response.errors?.first?["message"].string ?? ""
        #expect(message.contains("opens 4 `{` and closes 5: remove 1 `}`"), "message: \(message)")
    }

    @Test("a closer that does not match its opener gives a parse error that names the count of each bracket")
    func mismatchedCloserNamesTheBracketCounts() async throws {
        let response = try await call("{ notes { list(first: 1 { items { id } } }")

        #expect(response.firstCode == GraphQLToolkitError.graphQLParseFailed(detail: "").code)
        let message = response.errors?.first?["message"].string ?? ""
        #expect(message.contains("opens 4 `{` and closes 3"), "message: \(message)")
        #expect(message.contains("opens 1 `(` and closes 0"), "message: \(message)")
    }

    @Test("a field of an object type with no selection runs through the tool with the fields of its type added")
    func objectFieldWithNoSelectionRunsThroughTheTool() async throws {
        let response = try await call(#"{ notes { show(id: "n1") } }"#)

        #expect(response.errors == nil)
        #expect(response.data?["notes"]["show"]["title"] == "One")
        #expect(response.extensions?["warnings", 0, "code"] == .string(MissingSelections.warningCode))
    }

    @Test("a subscription gives SUBSCRIPTION_NOT_IN_TOOL")
    func subscriptionIsRefused() async throws {
        let response = try await call("subscription { notesChanged(after: null) { cursor } }")

        #expect(response.firstCode == GraphQLToolkitError.subscriptionNotInTool(hint: nil).code)
    }

    @Test("the endpoint resolver of each group gets the session of the tool context")
    func endpointResolverGetsTheSessionOfTheToolContext() async throws {
        let tool = try Self.graphQLTool(of: try registry())
        // No folder: the GraphQL calls of this session have no root folder.
        let session = LeasedSession(workingDirectory: nil)

        _ = try await ToolContext.$current.withValue(session.context) {
            try await tool.call(arguments: GraphQLArguments(query: "{ notes { cursor } }"))
        }

        #expect(probe.current.sessions.last == session.sessionID.ulidString)
    }

    @Test("a wrong field of a group gives GRAPHQL_VALIDATION_FAILED")
    func wrongFieldGivesValidationFailed() async throws {
        let response = try await call("{ notes { listEverything(first: 1) { items { id } } } }")

        #expect(response.firstCode == GraphQLToolkitError.graphQLValidationFailed(detail: "").code)
    }

    @Test("the correction of a wrong field of a group names the real fields of the group")
    func wrongFieldNamesTheRealFields() async throws {
        let response = try await call("{ notes { listEverything(first: 1) { items { id } } } }")

        let realNames = GraphQLReply.names(in: response.firstCorrection ?? "")

        #expect(realNames.contains(GraphQLCatalogGroup.Standard.list), "names: \(realNames)")
    }

    // MARK: - The tool context

    @Test("the tool context of a direct call reaches the package resolver, with the session")
    func toolContextOfADirectCallReachesTheResolver() async throws {
        let tool = try Self.graphQLTool(of: try registry())

        // No folder: the GraphQL calls of this test have no root folder.
        let sessionID = try await withOuterRunContext(workingDirectory: nil) { context in
            _ = try await ToolContext.$current.withValue(context) {
                try await tool.call(arguments: GraphQLArguments(query: Self.listQuery))
            }
            return context.sessionID
        }

        #expect(probe.current.contextSessions == [sessionID])
    }

    @Test("the tool context of tools.graphql in a snippet reaches the package resolver, with the session")
    func toolContextOfASnippetCallReachesTheResolver() async throws {
        let runCode = try Self.runCode(of: try registry())

        // No folder: the GraphQL calls of this test have no root folder.
        let sessionID = try await withOuterRunContext(workingDirectory: nil) { context in
            _ = try await ToolContext.$current.withValue(context) {
                try await runCode.call(
                    arguments: RunCodeArguments(code: "return await tools.graphql(\"\(Self.listQuery)\");"))
            }
            return context.sessionID
        }

        #expect(probe.current.contextSessions == [sessionID])
    }

    // MARK: - tools.graphql in a snippet

    @Test("tools.graphql gives the data of the response")
    func snippetCallGivesTheData() async throws {
        let runCode = try Self.runCode(of: try registry())

        let output = try await runCode.call(
            arguments: RunCodeArguments(
                code: "return (await tools.graphql(\"\(Self.listQuery)\")).notes.list.items[0].id;"))

        #expect(output == "\"n1\"")
    }

    @Test("tools.graphql also gives the data under r.data, as a GraphQL response has it, for a string")
    func snippetCallGivesTheDataUnderData() async throws {
        let runCode = try Self.runCode(of: try registry())

        let output = try await runCode.call(
            arguments: RunCodeArguments(
                code: "const r = await tools.graphql(\"\(Self.listQuery)\"); return r.data.notes.list.items[0].id;"))

        #expect(output == "\"n1\"")
    }

    @Test("tools.graphql also gives the data under r.data for one object with the query")
    func snippetCallWithAnObjectGivesTheDataUnderData() async throws {
        let runCode = try Self.runCode(of: try registry())

        let output = try await runCode.call(
            arguments: RunCodeArguments(
                code: "const r = await tools.graphql({ query: \"\(Self.listQuery)\" }); "
                    + "return [r.data.notes.list.items[0].id, r.notes.list.items[0].id];"))

        #expect(output == #"["n1","n1"]"#)
    }

    @Test("the data under r.data does not show in the value that the snippet returns")
    func snippetDataUnderDataDoesNotRepeatInTheOutput() async throws {
        let runCode = try Self.runCode(of: try registry())

        let output = try await runCode.call(
            arguments: RunCodeArguments(code: "return await tools.graphql(\"{ notes { cursor } }\");"))

        #expect(output == #"{"notes":{"cursor":"2"}}"#)
    }

    @Test("a made-up member of tools.graphql calls tools.graphql with the same arguments",
        arguments: ["query", "run", "execute", "exec", "request"])
    func madeUpMemberCallsGraphQL(member: String) async throws {
        let runCode = try Self.runCode(of: try registry())

        let output = try await runCode.call(
            arguments: RunCodeArguments(
                code: "const r = await tools.graphql.\(member)(\"\(Self.listQuery)\"); "
                    + "const s = await tools.graphql.\(member)({ query: \"\(Self.listQuery)\" }); "
                    + "return [r.data.notes.list.items[0].id, s.notes.list.items[0].id];"))

        #expect(output == #"["n1","n1"]"#)
    }

    @Test("awaiting tools.graphql itself does not call it")
    func awaitingGraphQLDoesNotCallIt() async throws {
        let runCode = try Self.runCode(of: try registry())

        let output = try await runCode.call(
            arguments: RunCodeArguments(code: "const g = await tools.graphql; return typeof g;"))

        #expect(output == #""function""#)
    }

    @Test("tools.graphql takes the variables after the document")
    func snippetCallTakesTheVariables() async throws {
        let runCode = try Self.runCode(of: try registry())
        let query = "query ($first: Int) { notes { list(first: $first) { items { id } } } }"

        let output = try await runCode.call(
            arguments: RunCodeArguments(
                code: "return (await tools.graphql(\"\(query)\", { first: 2 })).notes.list.items.length;"))

        #expect(output == "2")
    }

    @Test("tools.graphql also takes one object with the query")
    func snippetCallTakesOneObject() async throws {
        let runCode = try Self.runCode(of: try registry())

        let output = try await runCode.call(
            arguments: RunCodeArguments(
                code: "return (await tools.graphql({ query: \"\(Self.listQuery)\" })).notes.list.items[0].id;"))

        #expect(output == "\"n1\"")
    }

    @Test("tools.graphql throws the coded error of a response with an error")
    func snippetCallThrowsTheCodedError() async throws {
        let runCode = try Self.runCode(of: try registry())
        let wrong = #"{ notes { noSuchField } }"#

        let output = try await asRootModel {
            try await runCode.call(
                arguments: RunCodeArguments(
                    code: "try { await tools.graphql(\"\(wrong)\"); return \"ran\"; } catch (error) { return String(error); }"))
        }

        #expect(output.contains("GRAPHQL_VALIDATION_FAILED"))
    }

    @Test("tools.graphql passes the inner-call check of the host with the path graphql")
    func snippetCallPassesTheInnerCallCheck() async throws {
        let seen = Mutex<[InnerCall]>([])
        let check: InnerCallCheck = { call in
            seen.withLock { $0.append(call) }
            return .allow
        }
        let runCode = try Self.runCode(of: try registry(innerCallCheck: check))

        _ = try await runCode.call(arguments: RunCodeArguments(code: "return await tools.graphql(\"\(Self.listQuery)\");"))

        #expect(seen.withLock { $0.map(\.path) } == [MultiTool.graphQLPath])
    }

    @Test("a rule of a person selects a mutation of tools.graphql in a snippet as one call")
    func aRuleSelectsASnippetMutation() async throws {
        let rule = PersonRule(paths: [MultiTool.graphQLPath])
        let runCode = try Self.runCode(of: try registry(innerCallCheck: rule.check))
        let add = #"mutation { tags { add(input: {name: \"x\"}) { name } } }"#

        let output = try await runCode.call(
            arguments: RunCodeArguments(
                code: "try { await tools.graphql(\"\(add)\"); return \"ran\"; } catch (error) { return String(error); }"))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    // MARK: - The generated map

    @Test("the description gives the map line of each group, in group order")
    func descriptionGivesTheMapLines() throws {
        let groups = try groups()

        let description = try Self.graphQLTool(of: try registry()).description

        #expect(description.contains(groups.map(\.mapLine).joined(separator: "\n")))
    }

    @Test("the description gives the introspection query of one group")
    func descriptionGivesTheIntrospectionQuery() throws {
        let description = try Self.graphQLTool(of: try registry()).description

        #expect(
            description.contains(
                #"{ __type(name: "NotesQuery") { fields { name description args { name type { name kind ofType { name } } } } } }"#
            ))
    }

    @Test("the introspection query of one group gives the fields of the group")
    func introspectionOfOneGroupGivesItsFields() async throws {
        let notes = try groups()[0]

        let response = try await call(UnifiedGraphQLTool.introspectionQuery(of: notes))

        #expect(
            response.data?["__type"]["fields"].array?.compactMap { $0["name"].string }.contains("list") == true)
    }

    @Test("the description changes only when a staged registry is applied")
    func descriptionChangesAtTheSubmissionBoundary() async throws {
        let empty = MultiTool.Registry(surface: APISurface(entries: []), tools: [:])
        let (tools, staging) = try empty.makeSessionToolsAndStaging(selection: nil)
        let tool = try #require(tools.compactMap { $0 as? UnifiedGraphQLTool }.first)
        let runCode = try #require(tools.compactMap { $0 as? MultiTool }.first)
        staging.stage(try registry())
        let before = tool.description

        await runCode.submissionWillBegin()

        #expect(before != tool.description)
    }

    // MARK: - No group

    @Test("with no group, the description says that the session has no group")
    func noGroupDescriptionSaysSo() throws {
        let empty = MultiTool.Registry(surface: APISurface(entries: []), tools: [:])

        let description = try Self.graphQLTool(of: empty).description

        #expect(description.contains(UnifiedGraphQLTool.noGroupText))
    }

    @Test("with no group, a call gives NO_GROUP")
    func noGroupCallGivesNoGroup() async throws {
        let tool = try Self.graphQLTool(of: MultiTool.Registry(surface: APISurface(entries: []), tools: [:]))

        let json = try await tool.call(arguments: GraphQLArguments(query: "{ __typename }"))

        #expect(try Self.decoded(json).firstCode == UnifiedGraphQLRefusal.noGroupCode)
    }

    // MARK: - The mount

    @Test("the mount gives searchTools, runCode and graphql, in that order")
    func mountOrder() throws {
        let mounted = try registry().makeSessionTools(selection: nil)

        #expect(mounted.map(\.name) == ["searchTools", "runCode", MultiTool.graphQLPath])
    }

    @Test("the mount in direct mode gives runCode and graphql, in that order")
    func directModeMountOrder() throws {
        let mounted = try registry().directMode().makeSessionTools(selection: nil)

        #expect(mounted.map(\.name) == ["runCode", MultiTool.graphQLPath])
    }

}
