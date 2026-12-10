import Foundation
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the gate pre-pass of a run on the composed schema (M3b of the
/// unified namespace): the scope of each group, the gate of each package
/// document, and the folder hook of the host all run before any group runs.
/// When one of them denies, no group runs.
@Suite("ComposedGraphQLPrePassTests")
struct ComposedGraphQLPrePassTests {
    /// The decoded response of a run.
    struct Response: Decodable {
        /// The `data` of the response.
        let data: Map?

        /// The `errors` of the response, each as a map.
        let errors: [Map]?

        /// The `extensions` of the response, or `nil` when it has none.
        let extensions: Map?

        /// The `extensions.code` of the first error, or `nil` when the response has no error.
        var firstCode: String? {
            errors?.first?.dictionary?["extensions"]?.dictionary?["code"]?.string
        }

        /// The `extensions.correction` of the first error, or `nil` when the response has no error or the error has
        /// no correction.
        var firstCorrection: String? {
            errors?.first?.dictionary?["extensions"]?.dictionary?["correction"]?.string
        }

        /// The `message` of the first error, or `nil` when the response has no error.
        var firstMessage: String? {
            errors?.first?.dictionary?["message"]?.string
        }

        /// The message of each error, then each key of its `extensions` with its text value, sorted by key.
        var errorTexts: [[String]] {
            (errors ?? []).map { error in
                let extensions = error.dictionary?["extensions"]?.dictionary ?? [:]
                return [error.dictionary?["message"]?.string ?? ""]
                    + extensions.keys.sorted().map { key in "\(key)=\(extensions[key]?.string ?? "")" }
            }
        }
    }

    /// A check of the gate that records the work of each field, and denies each field when it has a denial.
    final class RecordingCheck: GraphQLFieldCheck {
        /// The denial of each field, or `nil` to let each field run.
        let denial: GraphQLFieldDenial?

        /// The op string of the only operation that the check denies, or `nil` to deny each field.
        let deniedOp: String?

        /// The work of each field that the check saw, in the order of the checks.
        private let seen = Mutex<[GraphQLFieldWork]>([])

        /// Makes a check.
        ///
        /// - Parameters:
        ///   - denial: The denial of each field, or `nil` to let each field run.
        ///   - deniedOp: The op string of the only operation that the check denies, or `nil` to deny each field. The
        ///     default is `nil`.
        init(denial: GraphQLFieldDenial? = nil, deniedOp: String? = nil) {
            self.denial = denial
            self.deniedOp = deniedOp
        }

        /// The work of each field that the check saw.
        var works: [GraphQLFieldWork] {
            seen.withLock { seen in seen }
        }

        /// Records the work, and gives the denial for a field that runs ``deniedOp``, or for each field when it is
        /// `nil`.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            seen.withLock { seen in seen.append(work) }
            guard let deniedOp else {
                return denial
            }
            return work.operations.contains { $0.op == deniedOp } ? denial : nil
        }
    }

    /// A folder hook of a host that records each call, and denies each call when it has a denial.
    final class RecordingFolderCheck: GroupFolderCheck {
        /// One call of the hook.
        struct Call: Equatable, Sendable {
            /// The name of the group.
            let group: String

            /// The session of the call.
            let session: String
        }

        /// The denial of each call, or `nil` to let each call run.
        let denial: GraphQLFieldDenial?

        /// The calls of the hook, in their order.
        private let seen = Mutex<[Call]>([])

        /// Makes a hook.
        ///
        /// - Parameter denial: The denial of each call, or `nil` to let each call run.
        init(denial: GraphQLFieldDenial? = nil) {
            self.denial = denial
        }

        /// The calls of the hook.
        var calls: [Call] {
            seen.withLock { seen in seen }
        }

        /// Records the call, and gives the denial.
        func checkFolder(group: String, session: String, viewer _: GraphQLViewer?) async -> GraphQLFieldDenial? {
            seen.withLock { seen in seen.append(Call(group: group, session: session)) }
            return denial
        }
    }

    /// The code of the denial of the deny check of these cases.
    static let ruleDeniedCode = "RULE_DENIED"

    /// The denial of the deny check and of the deny hook of these cases.
    static let denial = GraphQLFieldDenial(code: ruleDeniedCode, message: "A rule denies the call.")

    /// The name of the rule of ``ruleDenial``: a text that a viewer with no access to the folder must not get.
    static let hiddenRuleName = "the-rule-of-the-session"

    /// A denial of a rule that names the rule, as the deny rules of a session give it.
    static let ruleDenial = GraphQLFieldDenial(
        code: ruleDeniedCode, message: "A rule denies the call.",
        deniedRules: [GraphQLFieldDenial.DeniedRule(name: hiddenRuleName, reason: "No notes.")])

    /// The denial of a folder hook for a viewer that cannot see the folder of the session.
    static let hiddenFolder = GraphQLFieldDenial(code: "NOT_FOUND", message: "No session has the id s1.")

    /// The session of the calls that have one.
    static let session = "s1"

    /// A device of the user: a viewer that is a person.
    static let person = GraphQLViewer(clientId: "device")

    /// The marks of the `notes` package: the query `cursor`, each mutation and the feed `changes` run an operation,
    /// `pinNote` only a person can select, and `addNote` a child run cannot select.
    static let marks = GraphQLFieldMarks([
        "Query.cursor": GraphQLFieldMark.query(operations: [CompositionMarks.watchNotes]),
        "Mutation.trashNote": GraphQLFieldMark(
            operations: [CompositionMarks.trashNote], parentOnly: false, personOnly: false),
        "Subscription.changes": GraphQLFieldMark.query(operations: [CompositionMarks.watchNotes]),
        "Mutation.pinNote": GraphQLFieldMark(
            operations: [CompositionMarks.pinNote], parentOnly: false, personOnly: true),
        "Mutation.addNote": GraphQLFieldMark(
            operations: [CompositionMarks.addNote], parentOnly: true, personOnly: false),
    ])

    /// The probe of the case.
    let probe = CompositionProbe()

    // MARK: - Helpers

    /// Composes the `notes` and `tags` groups over ``probe``, with the marks of these cases on `notes`.
    ///
    /// - Parameter notesScope: The scope of the `notes` group.
    /// - Returns: The composed schema.
    /// - Throws: When a package schema or the composition fails.
    private func composed(notesScope: GraphQLEndpointScope = .server) throws -> ComposedGraphQLSchema {
        var notes = try CompositionGroups.notes(probe: probe, fieldMarks: Self.marks)
        notes.scope = notesScope
        return try ComposedGraphQLSchema(groups: [notes, CompositionGroups.tags(probe: probe)])
    }

    /// Runs a document on the composed schema, and gives the decoded response.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - viewer: The viewer of the call. The default is a person.
    ///   - session: The session of the call.
    ///   - gate: The gate of the call.
    ///   - notesScope: The scope of the `notes` group.
    /// - Returns: The response.
    /// - Throws: A fault of the run, or a response that does not decode.
    private func run(
        _ query: String, viewer: GraphQLViewer? = person, session: String? = nil,
        gate: ComposedGraphQLGate = .rootRunWithNoHostRule, notesScope: GraphQLEndpointScope = .server
    ) async throws -> Response {
        let json = try await asRootModel(viewer: viewer) {
            try await composed(notesScope: notesScope).execute(
                query: query, viewer: viewer, session: session, gate: gate, formattedWith: .sortedKeys)
        }
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// Starts a subscription on the composed schema, and gives its first response, decoded.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - session: The session of the call.
    ///   - gate: The gate of the call.
    ///   - notesScope: The scope of the `notes` group.
    /// - Returns: The first response.
    /// - Throws: A fault of the run, a stream with no response, or a response that does not decode.
    private func firstEvent(
        of query: String, session: String? = nil, gate: ComposedGraphQLGate = .rootRunWithNoHostRule,
        notesScope: GraphQLEndpointScope = .server
    ) async throws -> Response {
        let stream = try await composed(notesScope: notesScope).subscribe(
            query: query, viewer: Self.person, session: session, gate: gate, formattedWith: .sortedKeys)
        var iterator = stream.makeAsyncIterator()
        let json = try #require(try await iterator.next())
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// What each error of a response says when the response is the denial of ``hiddenFolder`` and nothing else: its
    /// message, then each key of its `extensions`, so a key of a rule shows.
    static let hiddenFolderErrors = [[hiddenFolder.message, "code=\(hiddenFolder.code)"]]

    /// Gives the gate of a call of a viewer that cannot see the folder of the session.
    ///
    /// - Parameters:
    ///   - checks: The checks of the gate. The default has none.
    ///   - sessionGroups: The groups of the session. The default is each group of the schema.
    /// - Returns: The gate.
    static func hiddenFolderGate(
        checks: [any GraphQLFieldCheck] = [], sessionGroups: Set<String>? = nil
    ) -> ComposedGraphQLGate {
        ComposedGraphQLGate(
            checks: checks, isChildRun: false, sessionGroups: sessionGroups,
            folderCheck: RecordingFolderCheck(denial: hiddenFolder))
    }

    /// The subscription to the standard feed of the `notes` group.
    private static let notesFeed = "subscription { notesChanged { cursor } }"

    /// The mutation that adds a tag, then trashes a note: two groups, the second with a field that runs an
    /// operation.
    private static let tagThenTrash =
        #"mutation { tags { add(input: {name: "x"}) { name } } notes { trash(input: {id: "n1"}) { id } } }"#

    // MARK: - All or nothing

    @Test("a denial in the second group means the first group did not run")
    func denialInTheSecondGroupRunsNoGroup() async throws {
        let check = RecordingCheck(denial: Self.denial, deniedOp: CompositionMarks.trashNote.op)
        _ = try await run(
            Self.tagThenTrash,
            gate: .rootRun(checks: [check]))

        #expect(probe.current.runs.isEmpty)
    }

    @Test("a denial of the gate is the response, with its code")
    func denialIsTheResponse() async throws {
        let response = try await run(
            Self.tagThenTrash,
            gate: .rootRun(checks: [RecordingCheck(denial: Self.denial)]))

        #expect(response.firstCode == Self.ruleDeniedCode)
    }

    @Test("a call that no step denies runs each group")
    func callWithNoDenialRunsEachGroup() async throws {
        _ = try await run(
            Self.tagThenTrash,
            gate: .rootRun(checks: [RecordingCheck()]))

        #expect(probe.current.runs.map(\.package) == ["tags", "notes"])
    }

    // MARK: - The work of a field

    @Test("the work of a field carries its group path")
    func workCarriesTheGroupPath() async throws {
        let check = RecordingCheck()
        _ = try await run(
            #"mutation { notes { trash(input: {id: "n1"}) { id } } }"#,
            gate: .rootRun(checks: [check]))

        #expect(check.works.map(\.groupPath) == ["mutation.notes.trash"])
    }

    @Test("the group path of a field names the group field, not its alias")
    func groupPathNamesTheFieldNotItsAlias() async throws {
        let check = RecordingCheck()
        _ = try await run(
            #"mutation { mine: notes { gone: trash(input: {id: "n1"}) { id } } }"#,
            gate: .rootRun(checks: [check]))

        #expect(check.works.map(\.groupPath) == ["mutation.notes.trash"])
    }

    // MARK: - The rules of the marks

    @Test("a call of a model to a field that only a person can select gives PERSON_ONLY")
    func modelCallToAPersonOnlyFieldGivesPersonOnly() async throws {
        let response = try await run(#"mutation { notes { pin(input: {id: "n1"}) { id } } }"#, viewer: nil)

        #expect(response.firstCode == GraphQLFieldDenial.personOnlyCode)
    }

    @Test("a call of a model to a field that only a person can select runs no group")
    func modelCallToAPersonOnlyFieldRunsNoGroup() async throws {
        _ = try await run(
            #"mutation { tags { add(input: {name: "x"}) { name } } notes { pin(input: {id: "n1"}) { id } } }"#,
            viewer: nil)

        #expect(probe.current.runs.isEmpty)
    }

    @Test("a field that a child run cannot select gives CHILD_RUN in a child run")
    func parentOnlyFieldInAChildRunGivesChildRun() async throws {
        let response = try await run(
            #"mutation { notes { add(input: {title: "a"}) { id } } }"#,
            gate: .childRunWithNoHostRule)

        #expect(response.firstCode == GraphQLFieldDenial.childRunCode)
    }

    // MARK: - The scope of each group

    @Test("a group that the session does not have gives UNKNOWN_GROUP")
    func groupThatTheSessionDoesNotHaveGivesUnknownGroup() async throws {
        let response = try await run(
            "{ notes { cursor } }", session: Self.session,
            gate: .rootRun(sessionGroups: ["tags"]))

        #expect(response.firstCode == ComposedGraphQLRefusal.unknownGroupCode)
    }

    @Test("UNKNOWN_GROUP names the group and the groups of the session")
    func unknownGroupNamesTheGroupAndTheSessionGroups() async throws {
        let response = try await run(
            "{ notes { cursor } }", session: Self.session,
            gate: .rootRun(sessionGroups: ["tags"]))

        #expect(
            response.firstMessage
                == ComposedGraphQLRefusal.unknownGroup(group: "notes", sessionGroups: ["tags"]).message)
    }

    @Test("a group that the session does not have runs no group of the document")
    func unknownGroupRunsNoGroup() async throws {
        _ = try await run(
            "{ tags { list { name } } notes { cursor } }", session: Self.session,
            gate: .rootRun(sessionGroups: ["tags"]))

        #expect(probe.current.runs.isEmpty)
    }

    @Test("a session folder group with no session gives SESSION_REQUIRED")
    func sessionFolderGroupWithNoSessionGivesSessionRequired() async throws {
        let response = try await run("{ notes { cursor } }", notesScope: .sessionFolder)

        #expect(response.firstCode == ComposedGraphQLRefusal.sessionRequiredCode)
    }

    @Test("SESSION_REQUIRED names the group path")
    func sessionRequiredNamesTheGroupPath() async throws {
        let response = try await run("{ notes { cursor } }", notesScope: .sessionFolder)

        #expect(response.firstMessage == ComposedGraphQLRefusal.sessionRequired(groupPath: "query.notes").message)
    }

    @Test("a server group with no session runs")
    func serverGroupWithNoSessionRuns() async throws {
        let response = try await run("{ notes { cursor } }")

        #expect(response.data == ["notes": ["cursor": "2"]])
    }

    // MARK: - The folder hook

    @Test("the folder hook runs for a session folder group, with its group and its session")
    func folderHookRunsForASessionFolderGroup() async throws {
        let hook = RecordingFolderCheck()
        _ = try await run(
            "{ notes { cursor } }", session: Self.session,
            gate: .rootRun(folderCheck: hook),
            notesScope: .sessionFolder)

        #expect(hook.calls == [RecordingFolderCheck.Call(group: "notes", session: Self.session)])
    }

    @Test("the folder hook runs for a server group too, with its group and its session")
    func folderHookRunsForAServerGroup() async throws {
        let hook = RecordingFolderCheck()
        _ = try await run(
            "{ notes { cursor } }", session: Self.session,
            gate: .rootRun(folderCheck: hook))

        #expect(hook.calls == [RecordingFolderCheck.Call(group: "notes", session: Self.session)])
    }

    @Test("a call with a session that selects no group asks the folder hook for the endpoint")
    func folderHookRunsForACallWithNoGroup() async throws {
        let hook = RecordingFolderCheck()
        _ = try await run("{ __typename }", session: Self.session, gate: .rootRun(folderCheck: hook))

        #expect(
            hook.calls
                == [RecordingFolderCheck.Call(group: ComposedGraphQLEndpoint.oneEndpointName, session: Self.session)])
    }

    @Test("a call with no session does not ask the folder hook")
    func folderHookDoesNotRunWithNoSession() async throws {
        let hook = RecordingFolderCheck()
        _ = try await run("{ notes { cursor } }", gate: .rootRun(folderCheck: hook))

        #expect(hook.calls.isEmpty)
    }

    @Test("a denial of the folder hook runs no group")
    func folderHookDenialRunsNoGroup() async throws {
        _ = try await run(
            "{ tags { list { name } } notes { cursor } }", session: Self.session,
            gate: .rootRun(folderCheck: RecordingFolderCheck(denial: Self.denial)),
            notesScope: .sessionFolder)

        #expect(probe.current.runs.isEmpty)
    }

    // MARK: - The folder comes first

    @Test(
        "a viewer with no access to the folder gets the denial of the folder, not the denial of a rule",
        arguments: ["{ notes { cursor } }", tagThenTrash])
    func hiddenFolderComesBeforeTheRules(document: String) async throws {
        let gate = Self.hiddenFolderGate(checks: [RecordingCheck(denial: Self.ruleDenial)])

        let response = try await run(document, session: Self.session, gate: gate, notesScope: .sessionFolder)

        #expect(response.errorTexts == Self.hiddenFolderErrors, "response: \(response)")
    }

    @Test("a call of a viewer with no access to the folder asks no rule")
    func hiddenFolderAsksNoRule() async throws {
        let check = RecordingCheck(denial: Self.ruleDenial)

        _ = try await run(
            Self.tagThenTrash, session: Self.session, gate: Self.hiddenFolderGate(checks: [check]),
            notesScope: .sessionFolder)

        #expect(check.works.isEmpty)
    }

    @Test("a viewer with no access to the folder does not learn which groups the session has")
    func hiddenFolderComesBeforeTheScope() async throws {
        let response = try await run(
            "{ notes { cursor } }", session: Self.session, gate: Self.hiddenFolderGate(sessionGroups: ["tags"]),
            notesScope: .sessionFolder)

        #expect(response.errorTexts == Self.hiddenFolderErrors, "response: \(response)")
    }

    @Test("a viewer with no access to the folder gets the denial of the folder on a feed, not the denial of a rule")
    func hiddenFolderComesBeforeTheRulesOfAFeed() async throws {
        let response = try await firstEvent(
            of: Self.notesFeed, session: Self.session,
            gate: Self.hiddenFolderGate(checks: [RecordingCheck(denial: Self.ruleDenial)]),
            notesScope: .sessionFolder)

        #expect(response.errorTexts == Self.hiddenFolderErrors, "response: \(response)")
    }

    @Test(
        "a viewer with no access to the folder gets the denial of the folder for server groups only too",
        arguments: ["{ notes { cursor } }", tagThenTrash, "{ __typename }"])
    func hiddenSessionRefusesAServerGroupCall(document: String) async throws {
        let gate = Self.hiddenFolderGate(checks: [RecordingCheck(denial: Self.ruleDenial)])

        let response = try await run(document, session: Self.session, gate: gate)

        #expect(response.errorTexts == Self.hiddenFolderErrors, "response: \(response)")
    }

    @Test("a viewer with no access to the folder gets the denial of the folder on a feed of a server group")
    func hiddenSessionRefusesAServerGroupFeed() async throws {
        let response = try await firstEvent(
            of: Self.notesFeed, session: Self.session,
            gate: Self.hiddenFolderGate(checks: [RecordingCheck(denial: Self.ruleDenial)]))

        #expect(response.errorTexts == Self.hiddenFolderErrors, "response: \(response)")
    }

    // MARK: - Feeds

    @Test("a feed of a group that the session does not have gives UNKNOWN_GROUP")
    func feedOfAnUnknownGroupGivesUnknownGroup() async throws {
        let response = try await firstEvent(
            of: Self.notesFeed, session: Self.session,
            gate: .rootRun(sessionGroups: ["tags"]))

        #expect(response.firstCode == ComposedGraphQLRefusal.unknownGroupCode)
    }

    @Test("a feed of a session folder group with no session gives SESSION_REQUIRED with the path of the feed")
    func feedOfASessionFolderGroupWithNoSessionGivesSessionRequired() async throws {
        let response = try await firstEvent(of: Self.notesFeed, notesScope: .sessionFolder)

        #expect(
            response.firstMessage
                == ComposedGraphQLRefusal.sessionRequired(groupPath: "subscription.notesChanged").message)
    }

    @Test("a denial of the gate on a feed starts no package feed")
    func gateDenialOfAFeedStartsNoPackageFeed() async throws {
        _ = try await firstEvent(
            of: Self.notesFeed,
            gate: .rootRun(checks: [RecordingCheck(denial: Self.denial)]))

        #expect(probe.current.runs.isEmpty)
    }

    @Test("a denial of the gate on a feed is the response, with its code")
    func gateDenialOfAFeedIsTheResponse() async throws {
        let response = try await firstEvent(
            of: Self.notesFeed,
            gate: .rootRun(checks: [RecordingCheck(denial: Self.denial)]))

        #expect(response.firstCode == Self.ruleDeniedCode)
    }

    @Test("the work of a feed carries the path of the feed")
    func workOfAFeedCarriesThePathOfTheFeed() async throws {
        let check = RecordingCheck()
        _ = try await firstEvent(
            of: Self.notesFeed,
            gate: .rootRun(checks: [check]))

        #expect(check.works.map(\.groupPath) == ["subscription.notesChanged"])
    }

    @Test("the folder hook runs for a feed of a session folder group")
    func folderHookRunsForAFeed() async throws {
        let hook = RecordingFolderCheck()
        _ = try await firstEvent(
            of: Self.notesFeed, session: Self.session,
            gate: .rootRun(folderCheck: hook),
            notesScope: .sessionFolder)

        #expect(hook.calls == [RecordingFolderCheck.Call(group: "notes", session: Self.session)])
    }

    @Test("a denial of the folder hook on a feed starts no package feed")
    func folderHookDenialOfAFeedStartsNoPackageFeed() async throws {
        _ = try await firstEvent(
            of: Self.notesFeed, session: Self.session,
            gate: .rootRun(folderCheck: RecordingFolderCheck(denial: Self.denial)),
            notesScope: .sessionFolder)

        #expect(probe.current.runs.isEmpty)
    }
}
