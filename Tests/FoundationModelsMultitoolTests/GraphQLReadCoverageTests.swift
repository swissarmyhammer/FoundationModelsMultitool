// `GraphQLReadCoverageTests` — a walk of the schema of each group of the
// package: each field that can give data runs an operation, so that a rule
// can see it, or is on the list of this file with the reason that it needs no
// check (card 01M9GW7CBCZEV8R1AFE6TS85GZ).
//
// The walk fails closed. A new field of a schema has no mark and is not on
// the list, so the test of its group fails until a person marks it or adds it
// here with a reason. An entry of the list that the schema does not have, or
// that has a mark now, fails too.
//
// A field is a root field of `Query` or `Subscription`, or a field of a type
// that a root field reaches, also through a mutation. A root field of
// `Mutation` is not in the walk: the gate refuses a mutation with no
// operation by itself (`UNMARKED_MUTATION`).

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the checks of each field that can give data.
@Suite("GraphQLReadCoverageTests", .ownsTemporaryDirectories)
struct GraphQLReadCoverageTests {
    /// A group of the package.
    typealias Group = GraphQLFieldMarksCoverageTests.Group

    /// The fields of one type that need no check, with the reason.
    struct Unchecked: Sendable {
        /// The name of the type, for example `Session`.
        let type: String

        /// The names of the fields, with a space between them.
        let fields: String

        /// Why no rule needs to see these fields.
        let reason: String

        /// The coordinate of each field, for example `Session.id`.
        var coordinates: [String] {
            fields.split(separator: " ").map { field in "\(type).\(field)" }
        }
    }

    /// The reason of the position of a change feed.
    private static let position = "The position of the change feed: an opaque text that names no item."

    /// The reason of a type that holds a page of a list.
    private static let page = "The shape of a page. Each field that gives the page is checked."

    /// The reason of the result of a mutation.
    private static let mutationResult = "The result of a mutation, which the gate checks before it runs."

    /// The reason of an event of a feed.
    private static let event = "An event of a change feed, which is checked as the list of the items."

    /// The reason of the facts of a session.
    private static let sessionFact =
        "A fact of a session. Each root field that gives a session is checked. Its content and its share have marks."

    /// The reason of the facts of a session of another agent.
    private static let externalFact =
        "A fact of a session of another agent, below a checked field. The fields that can hold the text of a prompt, "
        + "and its entries, have marks. Its title is the title record of its file."

    /// The reason of the facts of a message.
    private static let messageFact =
        "A fact of a message. Each root field that gives a message is checked: inbox, message, messages and "
        + "updateMessage. Its text has a mark."

    /// The reason of the facts of a search hit.
    private static let searchFact = "A part of the answer of a search, which is checked. The text of a hit has a mark."

    /// The reason of the facts of an MCP server.
    private static let serverFact = "A fact of an MCP server. Each root field that gives a server is checked."

    /// The reason of the facts of a file.
    private static let fileFact =
        "A fact of a file. Each root field that gives it is checked. The content of a file has a mark."

    /// The reason of the facts of a snapshot.
    private static let snapshotFact = "A fact of a snapshot. Each root field that gives a snapshot is checked."

    /// The reason of the facts of git.
    private static let gitFact =
        "A fact of the repository, below a root field that is checked. The content of a file has a mark."

    /// The reason of the facts of the environment.
    private static let environmentFact = "A part of the answer of a root field that is checked."

    /// The fields of each group that need no check.
    static let unchecked: [Group: [Unchecked]] = [
        .sessions: [
            Unchecked(type: "Query", fields: "cursor", reason: position),
            Unchecked(
                type: "Session",
                fields: "id shortId slug agentId agentName cwd title tags kind state origin parent startedBy "
                    + "children createdAt updatedAt recapAt isLive pinned pinnedAt lastUsedAt trashedAt uncovered "
                    + "importedFrom ownedByViewer hasOwner",
                reason: sessionFact),
            Unchecked(
                type: "Session", fields: "unreadCount",
                reason: "A count. It gives no message: no id, no sender, no date and no text."),
            Unchecked(type: "SessionPage", fields: "items nextCursor unknownKeys total", reason: page),
            Unchecked(
                type: "SessionImportProvenance",
                fields: "agent sourceId sourcePath sourceLastDate importedAt skippedRecordCount",
                reason: sessionFact),
            Unchecked(
                type: "SessionShare", fields: "id url anyoneWithLink thoughts toolOutput updatedAt",
                reason: "The share. Query.share and Session.share run show share, and the share mutations are checked."),
            Unchecked(type: "Message", fields: "id from to inReplyTo sentAt chainDepth isRead", reason: messageFact),
            Unchecked(type: "Sender", fields: "session clientId", reason: messageFact),
            Unchecked(type: "MessagePage", fields: "items nextCursor unknownKeys total", reason: page),
            Unchecked(
                type: "TranscriptMessagePage", fields: "messages nextOffset lastNumber total",
                reason: "A page of the transcript, below Session.messages, which runs read session."),
            Unchecked(
                type: "TranscriptMessage", fields: "number entryId kind author at",
                reason: "A fact of a message of the transcript, below Session.messages, which runs read session."),
            Unchecked(
                type: "SessionSearchConnection",
                fields: "items nextCursor unavailableFolders unknownKeys total rows",
                reason: searchFact),
            Unchecked(type: "SessionSearchResult", fields: "session hitCount hits", reason: searchFact),
            Unchecked(
                type: "SessionSearchHit", fields: "entryId kind author at ranges messageNumber matchedKeys",
                reason: searchFact),
            Unchecked(type: "TextRange", fields: "start end", reason: searchFact),
            Unchecked(type: "SearchRow", fields: "id noun title matchedKeys", reason: searchFact),
            Unchecked(
                type: "ExternalSessionSearchResult", fields: "session field",
                reason: "A match, below SessionSearchConnection.externalSessions, which runs read external session."),
            Unchecked(
                type: "ExternalSessionPage",
                fields: "sessions indexState folderIndexState nextCursor unreadableSources total", reason: page),
            Unchecked(
                type: "ExternalSessionCounts", fields: "typedCount automatedCount indexState", reason: externalFact),
            Unchecked(
                type: "ExternalSession",
                fields: "source sourceId path filePath projectKey size modified cwd gitBranch isAutomated title "
                    + "firstDate lastDate state displayDate continuedSessions",
                reason: externalFact),
            Unchecked(type: "ExternalSessionContinuation", fields: "id createdAt", reason: externalFact),
            Unchecked(type: "ExternalSessionIndexState", fields: "filesFound filesRead isComplete", reason: externalFact),
            Unchecked(
                type: "ExternalSessionChange", fields: "changed removed indexState folderIndexState", reason: event),
            Unchecked(type: "ExternalSessionKey", fields: "source sourceId", reason: event),
            Unchecked(type: "ExternalSessionUpdateBatch", fields: "entries", reason: externalFact),
            Unchecked(type: "ExternalSessionEntry", fields: "kind timestamp", reason: externalFact),
            Unchecked(type: "SessionChange", fields: "cursor at added changed removed", reason: event),
            Unchecked(type: "SendReceipt", fields: "messageId target outcome reason", reason: mutationResult),
            Unchecked(type: "EmptyTrashPayload", fields: "count ids", reason: mutationResult),
            Unchecked(type: "RemoveSharePayload", fields: "id share", reason: mutationResult),
        ],
        .mcpServers: [
            Unchecked(type: "Query", fields: "cursor", reason: position),
            Unchecked(
                type: "MCPServer",
                fields: "id name enabled transport command args env url headers tags connections trashID trashedAt "
                    + "uncovered",
                reason: serverFact),
            Unchecked(type: "MCPServerSetting", fields: "name value secret", reason: serverFact),
            Unchecked(type: "MCPServerConnection", fields: "sessionId state reason", reason: serverFact),
            Unchecked(type: "MCPServerPage", fields: "items nextCursor unknownKeys total", reason: page),
            Unchecked(type: "MCPServerSearchPage", fields: "items nextCursor unknownKeys total rows", reason: page),
            Unchecked(type: "MCPServerSearchItem", fields: "item snippets", reason: serverFact),
            Unchecked(type: "SearchRow", fields: "id noun title snippet matchedKeys", reason: serverFact),
            Unchecked(type: "DiagnosticPage", fields: "items nextCursor total", reason: page),
            Unchecked(
                type: "Diagnostic", fields: "code severity id path message",
                reason: "A finding. Query.diagnostics and MCPServer.diagnostics run list diagnostics."),
            Unchecked(type: "MCPServerChange", fields: "cursor at added changed removed", reason: event),
            Unchecked(type: "EmptyTrashPayload", fields: "count ids", reason: mutationResult),
        ],
        .files: [
            Unchecked(type: "Query", fields: "cursor", reason: position),
            Unchecked(type: "File", fields: "id path name kind size", reason: fileFact),
            Unchecked(type: "FilePage", fields: "items nextCursor unknownKeys total", reason: page),
            Unchecked(type: "FileDiff", fields: "id path oldPath status", reason: fileFact),
            Unchecked(type: "FileSearchPage", fields: "items nextCursor unknownKeys total rows skipped", reason: page),
            Unchecked(type: "FileSearchHit", fields: "path line isMatch", reason: searchFact),
            Unchecked(type: "SearchRow", fields: "id noun title matchedKeys", reason: searchFact),
            Unchecked(type: "GlobResult", fields: "pattern files total nextCursor skipped", reason: searchFact),
            Unchecked(
                type: "GrepResult", fields: "matches files matchCount fileCount elapsedMs skipped", reason: searchFact),
            Unchecked(type: "GrepLine", fields: "file line isMatch", reason: searchFact),
            Unchecked(type: "GrepSkipped", fields: "count files", reason: searchFact),
            Unchecked(type: "GrepSkippedFile", fields: "file reason", reason: searchFact),
            Unchecked(type: "FileChange", fields: "cursor at added changed removed", reason: event),
            Unchecked(type: "RemoveFilePayload", fields: "id path file", reason: mutationResult),
            Unchecked(type: "PatchFilesPayload", fields: "status files", reason: mutationResult),
            Unchecked(type: "AddFolderPayload", fields: "path created", reason: mutationResult),
            Unchecked(type: "RemoveFolderPayload", fields: "id path removed filesRemoved", reason: mutationResult),
        ],
        .snapshots: [
            Unchecked(type: "Query", fields: "cursor", reason: position),
            Unchecked(
                type: "Snapshot", fields: "id sessionId index trigger toolCallId files at owner", reason: snapshotFact),
            Unchecked(type: "SnapshotPage", fields: "items nextCursor unknownKeys total", reason: page),
            Unchecked(
                type: "SnapshotFileChange", fields: "path diff",
                reason: "A diff, below Snapshot.changes, which runs read file."),
            Unchecked(
                type: "SnapshotChange", fields: "cursor at sessionId owner added changed removed", reason: event),
        ],
        .git: [
            Unchecked(type: "GitStatus", fields: "branch head isClean files", reason: gitFact),
            Unchecked(
                type: "GitStatusFile", fields: "id path oldPath isStaged isUnstaged isUntracked isRenamed",
                reason: gitFact),
            Unchecked(type: "GitStatusFilePage", fields: "items nextCursor total", reason: page),
            Unchecked(type: "GitBranch", fields: "id name isCurrent isMain commit parent", reason: gitFact),
            Unchecked(type: "GitBranchPage", fields: "items nextCursor total", reason: page),
            Unchecked(
                type: "GitCommit", fields: "id sha shortSha author date subject message parents files", reason: gitFact),
            Unchecked(type: "GitCommitPage", fields: "items nextCursor total", reason: page),
            Unchecked(type: "GitCommitFile", fields: "id path oldPath status additions deletions", reason: gitFact),
            Unchecked(type: "GitCommitFilePage", fields: "items nextCursor total", reason: page),
            Unchecked(type: "GitChanges", fields: "branch parent range files", reason: gitFact),
            Unchecked(type: "GitChangedFile", fields: "id path", reason: gitFact),
            Unchecked(type: "GitChangedFilePage", fields: "items nextCursor total", reason: page),
            Unchecked(type: "GitBlame", fields: "path lines nextStartLine", reason: gitFact),
            Unchecked(type: "GitBlameLine", fields: "line state commit", reason: gitFact),
            Unchecked(type: "GitDiff", fields: "summary changes", reason: gitFact),
            Unchecked(type: "GitDiffSummary", fields: "files added modified deleted moved renamed", reason: gitFact),
            Unchecked(
                type: "GitEntityChange",
                fields: "id changeType entityType entityName entityId filePath oldFilePath isStructuralChange",
                reason: gitFact),
            Unchecked(type: "GitEntityChangePage", fields: "items nextCursor total", reason: page),
        ],
        .environment: [
            Unchecked(
                type: "Now", fields: "iso8601 utc date time weekday timeZone utcOffset epochSeconds",
                reason: environmentFact),
            Unchecked(
                type: "OperatingSystem",
                fields: "name version build architecture hostName userName homeDirectory processorCount "
                    + "physicalMemoryBytes locale",
                reason: environmentFact),
            Unchecked(type: "Variable", fields: "name value", reason: environmentFact),
        ],
    ]

    /// Gives the coordinate of each field of the walk of a schema: each root
    /// field of `Query` and `Subscription`, and each field of each other type
    /// that a root field reaches.
    ///
    /// - Parameter schema: The schema.
    /// - Returns: The coordinates.
    /// - Throws: The error of a type whose fields do not build.
    private static func dataFields(of schema: GraphQLSchema) throws -> Set<String> {
        var waiting = [schema.queryType, schema.mutationType, schema.subscriptionType].compactMap { $0 }
        var visited: Set<String> = []
        var coordinates: Set<String> = []
        while let type = waiting.popLast() {
            guard visited.insert(type.name).inserted else {
                continue
            }
            for (name, field) in try type.fields() {
                if type.name != schema.mutationType?.name {
                    coordinates.insert("\(type.name).\(name)")
                }
                let named = getNamedType(type: field.type)
                if let object = named as? GraphQLObjectType {
                    waiting.append(object)
                } else if !(named is any GraphQLLeafType) {
                    // The walk reads object types only. An interface or a union needs its own step first.
                    Issue.record("The walk cannot read the type of \(type.name).\(name).")
                }
            }
        }
        return coordinates
    }

    @Test("each field that can give data runs an operation or is on the list", arguments: Group.allCases)
    func eachDataFieldIsCheckedOrListed(_ group: Group) throws {
        let (endpoint, marks, _) = GraphQLFieldMarksCoverageTests.endpoint(group)

        let unmarked = try Self.dataFields(of: try buildSchema(source: endpoint.schema))
            .filter { coordinate in marks[coordinate]?.operations.isEmpty ?? true }
        let listed = (Self.unchecked[group] ?? []).flatMap(\.coordinates)

        #expect(unmarked.subtracting(listed).sorted() == [], "Mark each field, or list it with its reason.")
        #expect(Set(listed).subtracting(unmarked).sorted() == [], "These entries are not in the schema or have a mark.")
    }

    /// The groups whose marks name the verbs of a snippet, because no
    /// operation tool declares their reads.
    private static let verbGroups: [Group] = [.git, .environment, .snapshots]

    @Test("each read that a mark of a verb group names is a verb of a snippet or an operation of a tool")
    func eachVerbOfAMarkIsAVerbOfASnippet() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withGit(root: TestSupport.makeTemporaryDirectory(named: "GraphQLReadCoverageTests"), deniedPaths: .none)
            .withEnvironment()
            .withCapability(
                SnapshotsCapability(
                    store: SnapshotStore(
                        directory: TestSupport.makeTemporaryDirectory(named: "GraphQLReadCoverageTests"))))
            .buildRegistry()
        let verbs = Set(registry.surface.entries.compactMap(\.journalOp))

        let named = Self.verbGroups.flatMap { group -> [String] in
            let marks = GraphQLFieldMarksCoverageTests.endpoint(group).marks
            return marks.coordinates.filter { $0.hasPrefix("Query.") || $0.hasPrefix("Subscription.") }
                .flatMap { marks[$0]?.operations ?? [] }
                .filter { operation in operation.tool != "files" }
                .map(\.op)
        }

        #expect(!named.isEmpty)
        #expect(Set(named).subtracting(verbs).sorted() == [])
    }
}
