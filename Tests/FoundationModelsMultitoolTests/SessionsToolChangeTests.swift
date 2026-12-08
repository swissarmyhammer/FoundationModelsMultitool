import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the change operations of ``SessionsTool`` — `add session`,
/// `tag session`, `untag session`, and `edit session` with a title or with
/// archived true —
/// over an `InMemorySessionDirectory`.
///
/// Each case reads the state of the directory after the call, so it proves
/// the change and not only the text of the answer. The snippet case calls each
/// verb as `tools.sessions.<verb>` in one `runCode` snippet.
@Suite("SessionsToolChangeTests", .ownsTemporaryDirectories)
struct SessionsToolChangeTests {
    // MARK: - Shared test constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The folder that a start names in its `cwd`.
    private static let namedFolder = URL(fileURLWithPath: "/work/other")

    /// An agent id near ``SessionsToolFixtures/agentID``, which the launcher
    /// does not know.
    private static let misspelledAgent = "codr"

    /// An agent id with a capital letter: the folder name of an agent that a
    /// launcher registers as it is written.
    private static let capitalizedAgent = "Coder"

    /// The first message of each start.
    private static let firstMessage = "Review the parser and report back."

    /// A tag of the tag cases.
    private static let reviewTag = "review"

    /// A second tag of the tag cases.
    private static let urgentTag = "urgent"

    /// A text that is not a valid tag.
    private static let invalidTag = "not a tag!"

    /// The title of the rename and the start cases.
    private static let title = "Parser review"

    /// The sentence of the answer of a start.
    private static let startSentence = "The session works in the background."

    /// The sentence of the answer of an archive.
    private static let archiveSentence = "The session is archived."

    /// The op that brings an archived session back, with archived false,
    /// which the archive answer names (D204).
    private static let editSessionOp = "edit session"

    /// The call of the code-mode verb `edit` that the corrective of a session
    /// that is archived already names, with archived false (D204).
    /// `editSession` is no name of the verb.
    private static let editSessionVerb = "edit (op `edit session`) with archived false"

    /// The words of the archive answer and of the corrective of a session
    /// that is archived already that tell how to unarchive.
    private static let unarchiveWords = "archived false"

    /// The words of the corrective of a start with no launcher.
    private static let noLauncherWords = "cannot start a session"

    /// The call of the code-mode verb `list` that the corrective about a
    /// session id names. `listSessions` is no name of the verb.
    private static let listSessionsVerb = "Call list (op `list sessions`)"

    /// The code-mode verb name that the unknown-agent corrective names.
    private static let findAgentsVerb = "findAgents"

    /// A session id no session has.
    private static let absentID = ULID()

    // MARK: - Helpers

    /// The sessions that `starter` started.
    ///
    /// - Parameters:
    ///   - starter: The session that started them.
    ///   - directory: The directory.
    /// - Returns: Their summaries.
    /// - Throws: What `sessions(matching:)` throws.
    private static func sessions(
        startedBy starter: ULID, in directory: InMemorySessionDirectory
    ) async throws -> [SessionSummary] {
        try await directory.sessions(matching: SessionQuery(startedBy: starter))
    }

    // MARK: - add session

    @Test("add session starts a root session of the agent in the folder of the caller, started by the caller")
    func addSessionStartsASessionInTheFolderOfTheCaller() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let (output, started) = try await Fixtures.asCaller(in: directory) { callerID in
            let output = try await tool.call(
                arguments: Fixtures.payload(
                    "add session", [("agent", Fixtures.agentID), ("message", Self.firstMessage)]))
            return (output, try await Self.sessions(startedBy: callerID, in: directory))
        }

        let session = try #require(started.first)
        #expect(started.count == 1)
        #expect(session.agentID == Fixtures.agentID)
        #expect(session.workingDirectory == Fixtures.workingFolder)
        #expect(session.origin == .tool)
        #expect(session.kind == .root)
        #expect(output.contains(session.id.ulidString), "output was: \(output)")
        #expect(output.contains(Self.startSentence), "output was: \(output)")
    }

    @Test("add session with a folder, tags and a title starts the session with them")
    func addSessionTakesTheFolderTheTagsAndTheTitle() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let started = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(
                arguments: Fixtures.payload(
                    "add session",
                    [
                        ("agent", Fixtures.agentID), ("folder", Self.namedFolder.path), ("message", Self.firstMessage),
                        ("tags", [Self.reviewTag]), ("title", Self.title),
                    ]))
            return try await Self.sessions(startedBy: callerID, in: directory)
        }

        let session = try #require(started.first)
        #expect(session.workingDirectory.path == Self.namedFolder.path)
        #expect(session.tags == [Self.reviewTag])
        #expect(session.title == Self.title)
    }

    /// The names of `add session` that a model writes.
    static let addOps = ["add session", "create session", "new session", "start session", "start"]

    @Test("each name of add session starts the same session, with the old names of its parameters", arguments: addOps)
    func eachNameOfAddSessionStartsTheSession(_ op: String) async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let (output, started) = try await Fixtures.asCaller(in: directory) { callerID in
            let output = try await tool.call(
                arguments: Fixtures.payload(
                    op,
                    [
                        ("agentId", Fixtures.agentID), ("cwd", Self.namedFolder.path),
                        ("firstMessage", Self.firstMessage), ("name", Self.title),
                    ]))
            return (output, try await Self.sessions(startedBy: callerID, in: directory))
        }

        let session = try #require(started.first)
        #expect(started.count == 1)
        #expect(session.agentID == Fixtures.agentID)
        #expect(session.workingDirectory.path == Self.namedFolder.path)
        #expect(session.title == Self.title)
        #expect(output.hasPrefix("Started session \(session.id.ulidString)"), "output was: \(output)")
    }

    @Test("tools.sessions.startSession starts a session, with named and with positional arguments")
    func theOldStartVerbWorksInASnippet() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)
        let multiTool = MultiTool(registry: try MultiTool.Builder(mode: .open).withSessions(tool).buildRegistry())

        let (output, started) = try await Fixtures.asCaller(in: directory) { callerID in
            let output = try await multiTool.call(
                arguments: RunCodeArguments(
                    code: """
                        const folder = "\(Self.namedFolder.path)";
                        await tools.sessions.startSession({ cwd: folder, message: "\(Self.firstMessage)" });
                        await tools.sessions.startSession("\(Fixtures.agentID)", folder, "\(Self.firstMessage)");
                        return "done";
                        """))
            return (output, try await Self.sessions(startedBy: callerID, in: directory))
        }

        #expect(started.map(\.workingDirectory.path) == [Self.namedFolder.path, Self.namedFolder.path], "\(output)")
    }

    /// The values of a `folder` that does not win against `cwd`, as JSON: no
    /// value, a blank text and a different path.
    static let otherFolders = SessionsEditTests.blankValues + [#""/work/wrong""#]

    @Test("cwd wins against folder for each name of add session", arguments: addOps, otherFolders)
    func theOldNameOfTheFolderWins(_ op: String, _ folder: String) async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)
        let json = """
            {"op": "\(op)", "message": "\(Self.firstMessage)", "cwd": "\(Self.namedFolder.path)", "folder": \(folder)}
            """

        let started = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(arguments: GeneratedContent(json: json))
            return try await Self.sessions(startedBy: callerID, in: directory)
        }

        #expect(started.map(\.workingDirectory.path) == [Self.namedFolder.path])
    }

    @Test("a cwd with no value does not hide folder", arguments: addOps, ["null", #""""#])
    func aBlankOldNameDoesNotHideTheFolder(_ op: String, _ cwd: String) async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)
        let json = """
            {"op": "\(op)", "message": "\(Self.firstMessage)", "cwd": \(cwd), "folder": "\(Self.namedFolder.path)"}
            """

        let started = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(arguments: GeneratedContent(json: json))
            return try await Self.sessions(startedBy: callerID, in: directory)
        }

        #expect(started.map(\.workingDirectory.path) == [Self.namedFolder.path])
    }

    @Test(
        "cwd wins against folder in code mode", arguments: ["startSession", "add"], otherFolders)
    func theOldNameOfTheFolderWinsInASnippet(_ verb: String, _ folder: String) async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)
        let multiTool = MultiTool(registry: try MultiTool.Builder(mode: .open).withSessions(tool).buildRegistry())

        let (output, started) = try await Fixtures.asCaller(in: directory) { callerID in
            let output = try await multiTool.call(
                arguments: RunCodeArguments(
                    code: """
                        return await tools.sessions.\(verb)({
                          cwd: "\(Self.namedFolder.path)", folder: \(folder), message: "\(Self.firstMessage)"
                        });
                        """))
            return (output, try await Self.sessions(startedBy: callerID, in: directory))
        }

        #expect(started.map(\.workingDirectory.path) == [Self.namedFolder.path], "\(output)")
    }

    @Test("add session reads an agent id written as @agent with space around it")
    func addSessionReadsAnAgentAddress() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let started = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(
                arguments: Fixtures.payload(
                    "add session", [("agent", " @\(Fixtures.agentID) "), ("message", Self.firstMessage)]))
            return try await Self.sessions(startedBy: callerID, in: directory)
        }

        #expect(started.map(\.agentID) == [Fixtures.agentID])
    }

    @Test("add session with no launcher gives a corrective, not a thrown error, and starts nothing")
    func addSessionWithNoLauncherIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let (output, started) = try await Fixtures.asCaller(in: directory) { callerID in
            let output = try await tool.call(
                arguments: Fixtures.payload("add session", [("message", Self.firstMessage)]))
            return (output, try await Self.sessions(startedBy: callerID, in: directory))
        }

        #expect(output.contains(Self.noLauncherWords), "output was: \(output)")
        #expect(started.isEmpty)
    }

    @Test("add session of an unknown agent gives a corrective with the near names and findAgents")
    func addSessionOfAnUnknownAgentNamesTheNearNames() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(
                arguments: Fixtures.payload(
                    "add session", [("agent", Self.misspelledAgent), ("message", Self.firstMessage)]))
        }

        #expect(output.contains(Self.misspelledAgent), "output was: \(output)")
        #expect(output.contains(Fixtures.agentID), "output was: \(output)")
        #expect(output.contains(Self.findAgentsVerb), "output was: \(output)")
    }

    @Test("add session of an agent id with capitals, written as @Coder, starts the agent registered as Coder")
    func addSessionKeepsTheLetterCaseOfTheAgentID() async throws {
        let directory = Fixtures.directoryWithLauncher(agentIDs: [Self.capitalizedAgent])
        let tool = try SessionsTool(directory: directory)

        let started = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(
                arguments: Fixtures.payload(
                    "add session", [("agent", "@\(Self.capitalizedAgent)"), ("message", Self.firstMessage)]))
            return try await Self.sessions(startedBy: callerID, in: directory)
        }

        #expect(started.map(\.agentID) == [Self.capitalizedAgent])
    }

    @Test(
        "add session of a registered agent id in another letter case gives the unknown-agent corrective with the near name"
    )
    func addSessionOfAnAgentIDInAnotherCaseNamesTheNearMatch() async throws {
        let directory = Fixtures.directoryWithLauncher(agentIDs: [Self.capitalizedAgent])
        let tool = try SessionsTool(directory: directory)
        let otherCase = Self.capitalizedAgent.lowercased()

        let (output, started) = try await Fixtures.asCaller(in: directory) { callerID in
            let output = try await tool.call(
                arguments: Fixtures.payload("add session", [("agent", otherCase), ("message", Self.firstMessage)]))
            return (output, try await Self.sessions(startedBy: callerID, in: directory))
        }

        #expect(output.contains("\"\(otherCase)\""), "output was: \(output)")
        #expect(output.contains(Self.capitalizedAgent), "output was: \(output)")
        #expect(output.contains(Self.findAgentsVerb), "output was: \(output)")
        #expect(started.isEmpty)
    }

    @Test("add session with a blank first message gives a corrective and starts nothing")
    func addSessionWithABlankMessageIsACorrective() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let (output, started) = try await Fixtures.asCaller(in: directory) { callerID in
            let output = try await tool.call(arguments: Fixtures.payload("add session", [("message", "  ")]))
            return (output, try await Self.sessions(startedBy: callerID, in: directory))
        }

        #expect(output.contains("message"), "output was: \(output)")
        #expect(started.isEmpty)
    }

    @Test("add session with no ToolContext gives a corrective and starts nothing")
    func addSessionWithNoCallerIsACorrective() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(arguments: Fixtures.payload("add session", [("message", Self.firstMessage)]))

        #expect(output.contains("session"), "output was: \(output)")
        #expect(try await directory.sessions(matching: SessionQuery(includesRecorded: true)).isEmpty)
    }

    // MARK: - tag session and untag session

    @Test("tag session adds the tags to the session and gives the new tag set")
    func tagSessionAddsTheTags() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary(tags: [Self.urgentTag])
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(
                arguments: Fixtures.payload("tag session", [("id", other.id.ulidString), ("tags", [Self.reviewTag])]))
        }

        #expect(
            try await SessionsToolFixtures.summary(of: other.id, in: directory).tags == [
                Self.reviewTag, Self.urgentTag,
            ])
        #expect(output.contains(Self.reviewTag), "output was: \(output)")
        #expect(output.contains(Self.urgentTag), "output was: \(output)")
    }

    @Test("tag session with no id tags the caller session")
    func tagSessionWithNoIDTagsTheCaller() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let callerID = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(arguments: Fixtures.payload("tag session", [("tags", [Self.reviewTag])]))
            return callerID
        }

        #expect(try await SessionsToolFixtures.summary(of: callerID, in: directory).tags == [Self.reviewTag])
    }

    @Test("tag session reads a tag written as #tag with space around it")
    func tagSessionReadsAHashTag() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let callerID = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(arguments: Fixtures.payload("tag session", [("tags", [" #\(Self.reviewTag) "])]))
            return callerID
        }

        #expect(try await SessionsToolFixtures.summary(of: callerID, in: directory).tags == [Self.reviewTag])
    }

    @Test("tag session with an invalid tag gives a corrective and changes no tag")
    func tagSessionWithAnInvalidTagIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let (output, callerID) = try await Fixtures.asCaller(in: directory) { callerID in
            (try await tool.call(arguments: Fixtures.payload("tag session", [("tags", [Self.invalidTag])])), callerID)
        }

        #expect(output.contains(Self.invalidTag), "output was: \(output)")
        #expect(try await SessionsToolFixtures.summary(of: callerID, in: directory).tags.isEmpty)
    }

    @Test("tag session with no tag gives a corrective")
    func tagSessionWithNoTagIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("tag session", [("tags", ["  "])]))
        }

        #expect(output.contains("tag"), "output was: \(output)")
    }

    @Test("tag session with no ToolContext gives a corrective and changes no tag")
    func tagSessionWithNoCallerIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary()
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(
            arguments: Fixtures.payload("tag session", [("id", other.id.ulidString), ("tags", [Self.reviewTag])]))

        #expect(output.contains("session"), "output was: \(output)")
        #expect(try await SessionsToolFixtures.summary(of: other.id, in: directory).tags.isEmpty)
    }

    @Test("untag session removes the tags from the session and gives the tags that stay")
    func untagSessionRemovesTheTags() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary(tags: [Self.reviewTag, Self.urgentTag])
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(
                arguments: Fixtures.payload("untag session", [("id", other.id.ulidString), ("tags", [Self.urgentTag])]))
        }

        #expect(try await SessionsToolFixtures.summary(of: other.id, in: directory).tags == [Self.reviewTag])
        #expect(output.contains(Self.reviewTag), "output was: \(output)")
        #expect(!output.contains(Self.urgentTag), "output was: \(output)")
    }

    @Test("untag session of the last tag says that the session has no tags")
    func untagSessionOfTheLastTagSaysNoTags() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary(tags: [Self.reviewTag])
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(
                arguments: Fixtures.payload("untag session", [("id", other.id.ulidString), ("tags", [Self.reviewTag])]))
        }

        #expect(try await SessionsToolFixtures.summary(of: other.id, in: directory).tags.isEmpty)
        #expect(output.contains("no tags"), "output was: \(output)")
    }

    // MARK: - edit session with a title

    @Test("edit session with a title sets the title of the session")
    func editSessionSetsTheTitle() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary()
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(
                arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("title", Self.title)]))
        }

        #expect(try await SessionsToolFixtures.summary(of: other.id, in: directory).title == Self.title)
        #expect(output.contains(Self.title), "output was: \(output)")
    }

    @Test("edit session with a title and no id renames the caller session, and trims the title")
    func editSessionWithNoIDRenamesTheCaller() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let callerID = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(arguments: Fixtures.payload("edit session", [("title", "  \(Self.title)\n")]))
            return callerID
        }

        #expect(try await SessionsToolFixtures.summary(of: callerID, in: directory).title == Self.title)
    }

    @Test("edit session with a blank title gives a corrective and keeps the title")
    func editSessionWithABlankTitleIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary(title: Self.title)
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(
                arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("title", " ")]))
        }

        #expect(output.contains("title"), "output was: \(output)")
        #expect(try await SessionsToolFixtures.summary(of: other.id, in: directory).title == Self.title)
    }

    // MARK: - edit session with archived true

    @Test("edit session with archived true archives the session and gives its id, agent, folder and the archive sentence")
    func editSessionArchivesTheSession() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary()
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("archived", true)]))
        }

        let archived = try await SessionsToolFixtures.summary(of: other.id, in: directory)
        #expect(archived.state == .trashed)
        #expect(!archived.isLive)
        #expect(output.contains(other.id.ulidString), "output was: \(output)")
        #expect(output.contains(Fixtures.agentID), "output was: \(output)")
        #expect(output.contains(Fixtures.workingFolder.path), "output was: \(output)")
        #expect(output.contains(Self.archiveSentence), "output was: \(output)")
    }

    @Test("edit session with archived true of a session that is archived already gives a corrective that says so")
    func editSessionOfAnArchivedSessionIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary()
        directory.register(other)
        _ = try await directory.trash(other.id, by: .user(clientID: "test"))
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("archived", true)]))
        }

        #expect(output.contains("archived already"), "output was: \(output)")
        #expect(!output.contains(Self.archiveSentence), "output was: \(output)")
    }

    @Test("edit session with archived true says that edit session with archived false brings the session back")
    func editSessionArchiveNamesTheUnarchive() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary()
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("archived", true)]))
        }

        #expect(output.contains(Self.editSessionOp), "output was: \(output)")
        #expect(output.contains(Self.unarchiveWords), "output was: \(output)")
    }

    @Test("edit session with archived true of an archived session names editSession with archived false")
    func editSessionOfAnArchivedSessionNamesTheUnarchive() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary()
        directory.register(other)
        _ = try await directory.trash(other.id, by: .user(clientID: "test"))
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("archived", true)]))
        }

        #expect(output.contains(Self.editSessionVerb), "output was: \(output)")
        #expect(output.contains(Self.unarchiveWords), "output was: \(output)")
    }

    @Test("edit session with archived true of an unknown id gives a corrective that names listSessions")
    func editSessionArchiveOfAnUnknownIDNamesListSessions() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("edit session", [("id", Self.absentID.ulidString), ("archived", true)]))
        }

        #expect(output.contains(Self.absentID.ulidString), "output was: \(output)")
        #expect(output.contains(Self.listSessionsVerb), "output was: \(output)")
    }

    @Test("edit session with archived true and no ToolContext gives a corrective and archives nothing")
    func editSessionArchiveWithNoCallerIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary()
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("archived", true)]))

        #expect(output.contains("session"), "output was: \(output)")
        #expect(try await SessionsToolFixtures.summary(of: other.id, in: directory).state == .idle)
    }

    // MARK: - The snippet through withSessions

    /// What the snippet reports about the five verbs.
    private struct SnippetReport: Decodable {
        /// What `add` gave.
        let started: String

        /// What `tag` gave.
        let tagged: String

        /// What `untag` gave.
        let untagged: String

        /// What `renameSession`, the alias of `edit`, gave.
        let renamed: String

        /// What `archiveSession`, the alias of `remove`, gave.
        let archived: String
    }

    @Test(
        "tools.sessions.add, tag, untag and the aliases renameSession and archiveSession change the directory in one runCode snippet"
    )
    func theChangeVerbsWorkInASnippet() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary(tags: [Self.urgentTag])
        directory.register(other)
        let tool = try SessionsTool(directory: directory)
        let multiTool = MultiTool(registry: try MultiTool.Builder(mode: .open).withSessions(tool).buildRegistry())
        let id = other.id.ulidString

        let (output, started) = try await Fixtures.asCaller(in: directory) { callerID in
            let output = try await multiTool.call(
                arguments: RunCodeArguments(
                    code: """
                        const started = await tools.sessions.add({ agent: "\(Fixtures.agentID)", message: "\(Self.firstMessage)" });
                        const tagged = await tools.sessions.tag({ id: "\(id)", tags: ["\(Self.reviewTag)"] });
                        const untagged = await tools.sessions.untag({ id: "\(id)", tags: ["\(Self.urgentTag)"] });
                        const renamed = await tools.sessions.renameSession({ id: "\(id)", title: "\(Self.title)" });
                        const archived = await tools.sessions.archiveSession({ id: "\(id)" });
                        return { started, tagged, untagged, renamed, archived };
                        """))
            return (output, try await Self.sessions(startedBy: callerID, in: directory))
        }

        let report = try RunOutput.decoded(SnippetReport.self, from: output)
        let changed = try await SessionsToolFixtures.summary(of: other.id, in: directory)
        #expect(started.count == 1, "started was: \(report.started)")
        #expect(changed.tags == [Self.reviewTag], "tagged was: \(report.tagged), untagged was: \(report.untagged)")
        #expect(changed.title == Self.title, "renamed was: \(report.renamed)")
        #expect(changed.state == .trashed, "archived was: \(report.archived)")
    }
}
