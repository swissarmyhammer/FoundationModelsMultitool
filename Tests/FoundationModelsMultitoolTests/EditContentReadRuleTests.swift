// `EditContentReadRuleTests` — a caller that may not read a file cannot learn
// its content from an edit (cards ^fhcd3k2 and ^kytx9nr).
//
// An edit by content answers a question about the text of its file: a find
// that applies, that does not apply or that has two matches is one fact about
// the text. So when a rule denies `read file` of a file, each such edit is
// refused with one coded reason, before the verb looks at the file. The
// refusal is the same bytes for each guess and for each state of the file, at
// each door: `tools.files.edit` in a snippet, the mutations of the `graphql`
// tool and of `tools.graphql`, and the direct call of the `files` tool. A write of the whole content reads
// nothing, so it stays allowed.
//
// The model reads the content of a change also in the progress event of a
// session that records changes, so that event meets the same question. The
// display diff and the attached record go only to the host, and keep the
// content.
//
// Each case has a real folder with files in a denied folder and an open file.
// The text files hold a mark that no find text and no path holds.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for an edit under a rule on the read of a file.
@Suite("EditContentReadRuleTests", .ownsTemporaryDirectories)
struct EditContentReadRuleTests {

    /// The denied folder, relative to the work folder.
    static let secretsFolder = "secrets"

    /// The file in the denied folder.
    static let secretFile = "\(secretsFolder)/key.txt"

    /// The file that no folder rule denies.
    static let openFile = "docs/plain.txt"

    /// A file in the denied folder that is not text.
    static let binaryFile = "\(secretsFolder)/blob.bin"

    /// A file in the denied folder with no content.
    static let emptyFile = "\(secretsFolder)/empty.txt"

    /// A path in the denied folder where there is no file.
    static let missingFile = "\(secretsFolder)/none.txt"

    /// A path in the denied folder whose parent folder is not there.
    static let missingFolderFile = "\(secretsFolder)/none/none.txt"

    /// The bytes of ``binaryFile``: no text encoding reads them.
    static let binaryContent = Data([0x80, 0x81, 0x00, 0xC3])

    /// The code of the refusal of an edit by content.
    static let refusalCode = "FILE_EDIT_NEEDS_READ"

    /// The words of the refusal that tell the model what it can do.
    static let refusalWords = "this file may be written whole, not edited by its content"

    /// The text that no answer of a denied read holds.
    static let mark = "hidden-value"

    /// The content of each file: two lines that start with the same word.
    static let content = "alpha \(mark) one\nbeta\nalpha \(mark) two\n"

    /// A find text with two matches, so the edit is ambiguous.
    static let ambiguousFind = "alpha"

    /// A find text that is only similar to a line, so the edit is a near miss.
    static let similarFind = "alpha hidden-valve one"

    /// A find text with one match, so the edit applies.
    static let uniqueFind = "beta"

    /// The text that replaces a find text.
    static let replacement = "gamma"

    /// The operation that reads a file.
    static let readFile = "read file"

    /// The rules that deny the read of the file in the denied folder.
    enum Denial: String, CaseIterable {
        /// A rule on `read file`, of each file.
        case readFile
        /// A rule on `read file`, limited to the denied folder.
        case readFileInFolder
        /// A rule on each read in the denied folder.
        case readsInFolder
    }

    /// A work folder with the two files.
    struct Fixture {
        /// The work folder.
        let root = TestSupport.makeTemporaryDirectory(named: "EditContentReadRuleTests")

        /// Makes the folder and its files.
        ///
        /// - Throws: An error of a write.
        init() throws {
            for file in [EditContentReadRuleTests.secretFile, EditContentReadRuleTests.openFile] {
                let url = root.appendingPathComponent(file)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try EditContentReadRuleTests.content.write(to: url, atomically: true, encoding: .utf8)
            }
            try EditContentReadRuleTests.binaryContent.write(
                to: root.appendingPathComponent(EditContentReadRuleTests.binaryFile))
            try Data().write(to: root.appendingPathComponent(EditContentReadRuleTests.emptyFile))
        }

        /// The bytes of each file of the denied folder, and of the paths with
        /// no file.
        ///
        /// - Returns: The bytes, or `nil` for a path with no file, by path.
        func deniedFiles() -> [String: Data?] {
            let files = [
                EditContentReadRuleTests.secretFile, EditContentReadRuleTests.binaryFile,
                EditContentReadRuleTests.emptyFile, EditContentReadRuleTests.missingFile,
                EditContentReadRuleTests.missingFolderFile,
            ]
            return Dictionary(
                uniqueKeysWithValues: files.map { file in
                    (file, try? Data(contentsOf: root.appendingPathComponent(file)))
                })
        }

        /// Reads a file of the work folder.
        ///
        /// - Parameter file: The file, relative to the work folder.
        /// - Returns: Its text.
        /// - Throws: An error of the read.
        func text(of file: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
        }

        /// Each spelling of a folder of the work folder.
        ///
        /// - Parameter folder: The folder, relative to the work folder.
        /// - Returns: The spellings.
        private func spellings(of folder: String) -> [String] {
            let url = root.appendingPathComponent(folder, isDirectory: true)
            let resolved = url.resolvingSymlinksInPath().path(percentEncoded: false)
            return [url.path(percentEncoded: false), resolved, "/private" + resolved]
        }

        /// Moves the denied folder to another name, and puts a symbolic link
        /// with its old name in its place.
        ///
        /// - Returns: The rule on `read file` in the folder under the name of
        ///   the link, which no spelling of the target matches.
        /// - Throws: An error of the file system.
        func linkingTheDeniedFolder() throws -> PersonRule {
            // Not a directory URL: its path has no slash at the end, also while a folder is there.
            let link = root.appendingPathComponent(EditContentReadRuleTests.secretsFolder, isDirectory: false)
            try FileManager.default.moveItem(at: link, to: root.appendingPathComponent("vault"))
            try FileManager.default.createSymbolicLink(
                atPath: link.path(percentEncoded: false), withDestinationPath: "vault")
            return PersonRule(
                commands: [EditContentReadRuleTests.readFile],
                folders: [link.path(percentEncoded: false) + "/"])
        }

        /// Makes a symbolic link in the work folder.
        ///
        /// - Parameters:
        ///   - link: The link, relative to the work folder.
        ///   - destination: The text of the link.
        /// - Throws: An error of the file system.
        func addingLink(_ link: String, to destination: String) throws {
            try FileManager.default.createSymbolicLink(
                atPath: root.appendingPathComponent(link).path(percentEncoded: false),
                withDestinationPath: destination)
        }

        /// A rule that denies each change in the denied folder.
        var changesInFolderRule: PersonRule {
            PersonRule(actions: [.change], folders: spellings(of: EditContentReadRuleTests.secretsFolder))
        }

        /// Runs one call in a snippet of a session that records the changes
        /// of the files, under a rule.
        ///
        /// - Parameters:
        ///   - call: The call.
        ///   - rule: The rule.
        ///   - allowSymlinks: Whether the verbs follow a symbolic link. The
        ///     default is `false`.
        /// - Returns: The detail of each progress event of the session, which
        ///   the model reads.
        /// - Throws: An error of the build or of the snippet.
        func progressDetails(of call: String, under rule: PersonRule, allowSymlinks: Bool = false) async throws
            -> [String]
        {
            let registry = try MultiTool.Builder(mode: .open)
                .withFiles(
                    root: root, allowSymlinks: allowSymlinks, recordsChanges: true, deniedPaths: .none,
                    folderWatch: .testProcessWatcher)
                .withInnerCallCheck(rule.check)
                .buildRegistry()
            let sink = RecordingEventSink()
            let context = ToolContext(
                sessionID: ULID(), runPlane: RunPlane(userPresence: .interactive), sink: sink, tool: "test",
                op: "test", completionToken: ToolContext.makeCompletionToken(), isCancelled: { false },
                inlineSettleGrace: FormerDefaults.inlineSettleGrace, correctiveRetryCap: nil,
                personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: root)
            _ = try await runSnippet("return await \(call);", over: registry, under: context)
            return await sink.events.filter { $0.kind == .progress }.map(\.detail)
        }

        /// The rule of a denial.
        ///
        /// - Parameter denial: The denial.
        /// - Returns: The rule.
        func rule(_ denial: Denial) -> PersonRule {
            let folders = spellings(of: EditContentReadRuleTests.secretsFolder)
            return switch denial {
            case .readFile: PersonRule(commands: [EditContentReadRuleTests.readFile])
            case .readFileInFolder: PersonRule(commands: [EditContentReadRuleTests.readFile], folders: folders)
            case .readsInFolder: PersonRule(actions: [.read], folders: folders)
            }
        }

        /// The builder of a registry with the files capability of the folder.
        var builder: MultiTool.Builder {
            get throws {
                try MultiTool.Builder(mode: .open)
                    .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            }
        }

        /// Runs one call in a snippet under a rule that is the inner-call
        /// check of the host.
        ///
        /// - Parameters:
        ///   - call: The call.
        ///   - rule: The rule.
        /// - Returns: The result as JSON, or the text of the error.
        /// - Throws: An error of the build or of the snippet.
        func snippet(_ call: String, under rule: PersonRule) async throws -> String {
            let tool = MultiTool(registry: try builder.withInnerCallCheck(rule.check).buildRegistry())
            return try await asRootModel {
                try await tool.call(
                    arguments: RunCodeArguments(
                        code: "try { return JSON.stringify(await \(call)); } catch (error) { return String(error); }"))
            }
        }

        /// Runs one document with the model tool `graphql` under a rule.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - registry: The registry, with the check of the rule.
        /// - Returns: The response as JSON text.
        /// - Throws: An error of the mount or of the call.
        func graphQL(_ document: String, of registry: MultiTool.Registry) async throws -> String {
            let tool = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            return try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: document)) }
        }

        /// Runs one `edit file` of the `files` tool with the check of a rule.
        ///
        /// - Parameters:
        ///   - fields: The fields of the operation.
        ///   - rule: The rule.
        /// - Returns: The answer.
        /// - Throws: An error of the tool.
        func direct(_ fields: [String: any ConvertibleToGeneratedContent], under rule: PersonRule) async throws
            -> String
        {
            let tool = try FilesTool(root: root, deniedPaths: .none).checkingContentReads(with: rule.check)
            var properties = fields
            properties["op"] = "edit file"
            let payload = GeneratedContent(
                properties: properties.keys.sorted().map { ($0, properties[$0]!) },
                uniquingKeysWith: { first, _ in first })
            return try await tool.call(arguments: payload)
        }
    }

    /// The patch of one update of a file.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - find: The find text.
    ///   - replace: The text that replaces it.
    /// - Returns: The envelope.
    static func patch(of file: String, find: String, replace: String = replacement) -> String {
        envelope("*** Update File: \(file)\n*** Find:\n\(find)\n*** Replace:\n\(replace)")
    }

    /// The envelope of some sections of a patch.
    ///
    /// - Parameter sections: The sections.
    /// - Returns: The envelope.
    static func envelope(_ sections: String) -> String {
        "*** Begin Patch\n\(sections)\n*** End Patch\n"
    }

    /// A text as a literal of JavaScript and of GraphQL.
    ///
    /// - Parameter text: The text.
    /// - Returns: The literal.
    static func literal(_ text: String) -> String {
        let data = try? JSONSerialization.data(
            withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    /// One guess of a caller about a file: a file, a find text and the text
    /// that replaces it.
    struct Guess: Sendable {
        /// The file.
        let file: String

        /// The find text.
        let find: String

        /// The text that replaces it.
        let replace: String
    }

    /// The guesses of a loop that wants the content of the files. With read
    /// allowed, each one has another answer.
    static let guesses = [
        // A right guess that changes the file.
        Guess(file: secretFile, find: uniqueFind, replace: replacement),
        // A right guess that changes nothing.
        Guess(file: secretFile, find: uniqueFind, replace: uniqueFind),
        // A wrong guess.
        Guess(file: secretFile, find: "delta", replace: replacement),
        // A guess with two matches.
        Guess(file: secretFile, find: ambiguousFind, replace: replacement),
        // A guess that is only similar to a line.
        Guess(file: secretFile, find: similarFind, replace: replacement),
        // A guess whose replacement is in the file already.
        Guess(file: secretFile, find: "delta", replace: uniqueFind),
        // A file that is not there, one with no folder, one that is not text and an empty one.
        Guess(file: missingFile, find: uniqueFind, replace: replacement),
        Guess(file: missingFolderFile, find: uniqueFind, replace: replacement),
        Guess(file: binaryFile, find: uniqueFind, replace: replacement),
        Guess(file: emptyFile, find: uniqueFind, replace: replacement),
    ]

    /// A way to ask for an edit by content.
    enum Door: String, CaseIterable {
        /// `tools.files.edit` in a snippet.
        case snippetEdit
        /// `tools.files.edit` with a patch in a snippet.
        case snippetPatch
        /// The update mutation with `tools.graphql` in a snippet.
        case snippetUpdateMutation
        /// The patch mutation with `tools.graphql` in a snippet.
        case snippetPatchMutation
        /// `edit file` of the `files` tool.
        case directEdit
        /// `edit file` of the `files` tool with a patch.
        case directPatch
        /// The update mutation, under a field check.
        case update
        /// The patch mutation, under a field check.
        case patchFiles
        /// The update mutation, under the inner-call check only.
        case updateWithInnerCallCheck
        /// The patch mutation, under the inner-call check only.
        case patchFilesWithInnerCallCheck

        /// Asks for the edit of one guess.
        ///
        /// - Parameters:
        ///   - guess: The guess.
        ///   - fixture: The work folder.
        ///   - rule: The rule that denies the read.
        /// - Returns: The whole answer, as the model gets it.
        /// - Throws: An error of the build or of the call.
        func answer(to guess: Guess, in fixture: Fixture, under rule: PersonRule) async throws -> String {
            let patch = EditContentReadRuleTests.patch(of: guess.file, find: guess.find, replace: guess.replace)
            switch self {
            case .snippetEdit:
                return try await fixture.snippet(
                    EditContentReadRuleTests.edit(guess.file, find: guess.find, replace: guess.replace), under: rule)
            case .snippetPatch:
                return try await fixture.snippet(EditContentReadRuleTests.patchCall(patch), under: rule)
            case .snippetUpdateMutation:
                return try await fixture.snippet(
                    EditContentReadRuleTests.graphQLCall(EditContentReadRuleTests.update(guess)), under: rule)
            case .snippetPatchMutation:
                return try await fixture.snippet(
                    EditContentReadRuleTests.graphQLCall(EditContentReadRuleTests.patchFiles(patch)), under: rule)
            case .directEdit:
                return try await fixture.direct(
                    ["path": guess.file, "find": [guess.find], "replace": [guess.replace]], under: rule)
            case .directPatch:
                return try await fixture.direct(["patch": patch], under: rule)
            case .update, .updateWithInnerCallCheck:
                return try await graphQL(EditContentReadRuleTests.update(guess), in: fixture, under: rule)
            case .patchFiles, .patchFilesWithInnerCallCheck:
                return try await graphQL(EditContentReadRuleTests.patchFiles(patch), in: fixture, under: rule)
            }
        }

        /// Runs one document with the check of this door.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - fixture: The work folder.
        ///   - rule: The rule.
        /// - Returns: The response.
        /// - Throws: An error of the build or of the call.
        private func graphQL(_ document: String, in fixture: Fixture, under rule: PersonRule) async throws -> String {
            let usesInnerCallCheck = self == .updateWithInnerCallCheck || self == .patchFilesWithInnerCallCheck
            let builder =
                usesInnerCallCheck
                ? try fixture.builder.withInnerCallCheck(rule.check)
                : try fixture.builder.withGraphQLFieldChecks([rule.fieldCheck])
            return try await fixture.graphQL(document, of: try builder.buildRegistry())
        }
    }

    /// An answer with the keys of each JSON object in order. A call gives the
    /// keys in a random order, which tells nothing.
    ///
    /// - Parameter answer: The answer: JSON text, JSON text in a JSON string,
    ///   or another text.
    /// - Returns: The JSON text with its keys in order, or `answer` when it is
    ///   not JSON.
    static func canonical(_ answer: String) -> String {
        guard
            let value = try? JSONSerialization.jsonObject(with: Data(answer.utf8), options: .fragmentsAllowed)
        else {
            return answer
        }
        if let text = value as? String {
            return canonical(text)
        }
        let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? answer
    }

    /// The call of a patch in a snippet.
    ///
    /// - Parameter patch: The envelope.
    /// - Returns: The call.
    static func patchCall(_ patch: String) -> String {
        "tools.files.edit({ patch: \(literal(patch)) })"
    }

    /// The call of one document with `tools.graphql` in a snippet.
    ///
    /// - Parameter document: The document.
    /// - Returns: The call.
    static func graphQLCall(_ document: String) -> String {
        "tools.graphql(\(literal(document)))"
    }

    /// The call that deletes a file for good.
    ///
    /// - Parameter file: The file.
    /// - Returns: The call.
    static func removeFile(_ file: String) -> String {
        graphQLCall("mutation { files { removeFile(input: { path: \(literal(file)) }) { path } } }")
    }

    /// The call that removes a folder with all that it holds.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The call.
    static func removeFolder(_ folder: String) -> String {
        graphQLCall(
            "mutation { files { removeFolder(input: { path: \(literal(folder)), recursive: true }) { path } } }")
    }

    /// The update mutation of one guess.
    ///
    /// - Parameter guess: The guess.
    /// - Returns: The document.
    static func update(_ guess: Guess) -> String {
        "mutation { files { update(input: { id: \(literal(guess.file)), find: [\(literal(guess.find))], "
            + "replace: [\(literal(guess.replace))] }) { id } } }"
    }

    /// The patch mutation of one envelope.
    ///
    /// - Parameter patch: The envelope.
    /// - Returns: The document.
    static func patchFiles(_ patch: String) -> String {
        "mutation { files { patchFiles(input: { patch: \(literal(patch)) }) { status } } }"
    }

    /// The call of an edit in a snippet.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - find: The find text.
    ///   - replace: The text that replaces it.
    /// - Returns: The call.
    static func edit(_ file: String, find: String, replace: String = replacement) -> String {
        "tools.files.edit({ path: \(literal(file)), find: [\(literal(find))], replace: [\(literal(replace))] })"
    }

    /// The calls that change the file in the denied folder and stay allowed,
    /// each of which records its old text.
    static let recordedCalls = [
        "tools.files.write({ path: \(literal(secretFile)), content: \(literal(replacement)) })",
        "tools.files.edit({ path: \(literal(secretFile)), content: \(literal(replacement)) })",
        patchCall(envelope("*** Delete File: \(secretFile)")),
        "tools.files.trash({ path: \(literal(secretFile)) })",
        removeFile(secretFile),
        removeFolder(secretsFolder),
    ]

    /// The rules that deny `read file` and let each change run.
    static let commandDenials: [Denial] = [.readFile, .readFileInFolder]

    /// The calls of a snippet that need the content of the file in the denied
    /// folder, with the forms that the guesses do not have.
    static let otherContentCalls = [
        // An anchor, one occurrence of several and each occurrence.
        edit(secretFile, find: "2:00|beta"),
        "tools.files.edit({ path: \(literal(secretFile)), find: [\"alpha\"], replace: [\"a\"], occurrence: 2 })",
        "tools.files.edit({ path: \(literal(secretFile)), find: [\"alpha\"], replace: [\"a\"], replacesAll: true })",
        // A call that gives no content and no find, and one that gives the two.
        "tools.files.edit({ path: \(literal(missingFile)) })",
        "tools.files.edit({ path: \(literal(missingFile)), content: \"a\", find: [\"beta\"] })",
        // A move takes the content to a path that the caller can read.
        patchCall(envelope("*** Update File: \(secretFile)\n*** Move to: docs/copy.txt")),
        // One file of two is denied.
        patchCall(
            envelope(
                "*** Update File: \(openFile)\n*** Find:\nbeta\n*** Replace:\ngamma\n"
                    + "*** Update File: \(secretFile)\n*** Find:\nbeta\n*** Replace:\ngamma")),
    ]

    /// The calls that write a whole file in the denied folder.
    static let wholeWriteCalls = [
        "tools.files.write({ path: \(literal(secretFile)), content: \(literal(replacement)) })",
        "tools.files.edit({ path: \(literal(secretFile)), content: \(literal(replacement)) })",
    ]

    /// The old contents of a file that a whole write replaces.
    static let oldContents = [Data(content.utf8), Data("other\n".utf8), binaryContent, Data()]

    @Test(
        "each guess about a file that the caller cannot read gets the same refusal and changes nothing",
        arguments: Door.allCases, commandDenials)
    func aGuessingLoopLearnsNothing(_ door: Door, _ denial: Denial) async throws {
        let fixture = try Fixture()
        let rule = fixture.rule(denial)
        let before = fixture.deniedFiles()

        var answers: [String] = []
        for guess in Self.guesses {
            answers.append(Self.canonical(try await door.answer(to: guess, in: fixture, under: rule)))
        }

        let first = try #require(answers.first)
        #expect(first.contains(Self.refusalCode), "answer: \(first)")
        #expect(first.contains(Self.refusalWords), "answer: \(first)")
        for (index, answer) in answers.enumerated() {
            #expect(Data(answer.utf8) == Data(first.utf8), "guess \(index): \(answer)")
        }
        #expect(fixture.deniedFiles() == before)
    }

    // The check gets the real path of the file with the first question, so the rule denies the call itself.
    @Test("a rule on each read of a folder denies an edit by content", arguments: guesses.indices)
    func aFolderRuleOnReadsRefusesAnEdit(_ index: Int) async throws {
        let fixture = try Fixture()
        let before = fixture.deniedFiles()

        let output = try await Door.snippetEdit.answer(
            to: Self.guesses[index], in: fixture, under: fixture.rule(.readsInFolder))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
        #expect(fixture.deniedFiles() == before)
    }

    @Test("each other form of an edit by content is refused and changes nothing", arguments: otherContentCalls)
    func eachFormOfAnEditByContentIsRefused(_ call: String) async throws {
        let fixture = try Fixture()
        let before = fixture.deniedFiles()

        let output = try await fixture.snippet(call, under: fixture.rule(.readFileInFolder))

        #expect(output.contains(Self.refusalCode), "output: \(output)")
        #expect(!output.contains(Self.mark), "output: \(output)")
        #expect(fixture.deniedFiles() == before)
        #expect(try fixture.text(of: Self.openFile) == Self.content)
    }

    @Test("a refused edit gives no progress event")
    func aRefusedEditGivesNoEvent() async throws {
        let fixture = try Fixture()

        let details = try await fixture.progressDetails(
            of: Self.edit(Self.secretFile, find: Self.uniqueFind), under: fixture.rule(.readFile))

        #expect(details.isEmpty, "details: \(details)")
    }

    @Test(
        "a write of the whole content stays allowed, and its answer does not depend on the old content",
        arguments: wholeWriteCalls, commandDenials)
    func aWholeWriteStaysAllowed(_ call: String, _ denial: Denial) async throws {
        let fixture = try Fixture()
        let file = fixture.root.appendingPathComponent(Self.secretFile)

        var answers: Set<String> = []
        for old in Self.oldContents {
            try old.write(to: file)
            answers.insert(Self.canonical(try await fixture.snippet(call, under: fixture.rule(denial))))
            #expect(try fixture.text(of: Self.secretFile) == Self.replacement)
        }

        #expect(answers.count == 1, "answers: \(answers)")
        #expect(answers.allSatisfy { !$0.contains(Self.refusalCode) }, "answers: \(answers)")
    }

    @Test("a write of the whole content with the update mutation and the files tool stays allowed")
    func aWholeWriteStaysAllowedAtTheOtherDoors() async throws {
        let fixture = try Fixture()
        let rule = fixture.rule(.readFile)
        let registry = try fixture.builder.withGraphQLFieldChecks([rule.fieldCheck]).buildRegistry()
        let document =
            "mutation { files { update(input: { id: \(Self.literal(Self.secretFile)), content: \"one\" }) { id } } }"

        let mutation = try await fixture.graphQL(document, of: registry)
        #expect(try fixture.text(of: Self.secretFile) == "one", "response: \(mutation)")
        let direct = try await fixture.direct(["path": Self.secretFile, "content": "two"], under: rule)

        #expect(try fixture.text(of: Self.secretFile) == "two", "answer: \(direct)")
        #expect(!mutation.contains(Self.mark), "response: \(mutation)")
        #expect(!direct.contains(Self.mark), "answer: \(direct)")
    }

    @Test("a patch that only adds a file needs no read of it")
    func aPatchThatAddsAFileStaysAllowed() async throws {
        let fixture = try Fixture()

        let output = try await fixture.snippet(
            Self.patchCall(Self.envelope("*** Add File: \(Self.missingFile)\n+new")),
            under: fixture.rule(.readFile))

        #expect(output.contains("applied"), "output: \(output)")
        #expect(try fixture.text(of: Self.missingFile).hasPrefix("new"))
    }

    @Test(
        "an edit through a symbolic link meets a rule on the folder of the link",
        arguments: [uniqueFind, similarFind])
    func aRuleOnALinkedFolderRefusesTheEdit(_ find: String) async throws {
        let fixture = try Fixture()
        let rule = try fixture.linkingTheDeniedFolder()

        let output = try await fixture.snippet(Self.edit(Self.secretFile, find: find), under: rule)

        #expect(output.contains(Self.refusalCode), "output: \(output)")
        #expect(!output.contains(Self.mark), "output: \(output)")
    }

    @Test("a patch through a symbolic link meets a rule on the folder of the link")
    func aRuleOnALinkedFolderRefusesAPatch() async throws {
        let fixture = try Fixture()
        let rule = try fixture.linkingTheDeniedFolder()
        let patch = Self.patch(of: Self.secretFile, find: Self.similarFind)

        let output = try await fixture.snippet(Self.patchCall(patch), under: rule)

        #expect(output.contains(Self.refusalCode), "output: \(output)")
        #expect(!output.contains(Self.mark), "output: \(output)")
    }

    /// Paths that go through a link into the denied folder: a link to the
    /// folder before a file that is there, before one that is not, and before
    /// a folder that is not.
    static let linkedPaths = ["alias/key.txt", "alias/none.txt", "alias/none/none.txt"]

    @Test(
        "a path through a link to the denied folder is refused also when nothing is at its end",
        arguments: linkedPaths)
    func aMissingFileBelowALinkIsRefused(_ path: String) async throws {
        let fixture = try Fixture()
        try fixture.addingLink("alias", to: Self.secretsFolder)
        let rule = fixture.rule(.readFileInFolder)

        for call in [Self.edit(path, find: Self.uniqueFind), Self.patchCall(Self.patch(of: path, find: "delta"))] {
            let output = try await fixture.snippet(call, under: rule)

            #expect(output.contains(Self.refusalCode), "output: \(output)")
        }
    }

    @Test(
        "a link to a file in the denied folder is refused also when the file is not there",
        arguments: [secretFile, missingFile])
    func aLinkToADeniedFileIsRefused(_ target: String) async throws {
        let fixture = try Fixture()
        try fixture.addingLink("docs/link.txt", to: "../\(target)")

        let output = try await fixture.snippet(
            Self.edit("docs/link.txt", find: Self.uniqueFind), under: fixture.rule(.readFileInFolder))

        #expect(output.contains(Self.refusalCode), "output: \(output)")
    }

    @Test("a patch cannot add a file through a link into a folder that a rule denies")
    func aPatchAddThroughALinkMeetsTheFolderRule() async throws {
        let fixture = try Fixture()
        try fixture.addingLink("alias", to: Self.secretsFolder)

        let output = try await fixture.snippet(
            Self.patchCall(Self.envelope("*** Add File: alias/none.txt\n+new")), under: fixture.changesInFolderRule)

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
        #expect(fixture.deniedFiles()[Self.missingFile] == .some(nil), "output: \(output)")
    }

    @Test(
        "the progress event of a change has no content of a file that the caller cannot read",
        arguments: recordedCalls)
    func theProgressEventHidesTheContent(_ call: String) async throws {
        let fixture = try Fixture()

        let details = try await fixture.progressDetails(of: call, under: fixture.rule(.readFile))

        #expect(details.contains { FileChangeSet(operationEventDetail: $0) != nil }, "details: \(details)")
        #expect(!details.contains { $0.contains(Self.mark) }, "details: \(details)")
    }

    @Test("the progress event of a delete of a link has no content of its denied target")
    func theDeleteOfALinkHidesTheTarget() async throws {
        let fixture = try Fixture()
        let link = "docs/alias"
        try FileManager.default.createSymbolicLink(
            atPath: fixture.root.appendingPathComponent(link).path(percentEncoded: false),
            withDestinationPath: "../\(Self.secretFile)")

        let details = try await fixture.progressDetails(
            of: Self.removeFile(link), under: fixture.rule(.readFileInFolder),
            allowSymlinks: true)

        #expect(details.contains { FileChangeSet(operationEventDetail: $0) != nil }, "details: \(details)")
        #expect(!details.contains { $0.contains(Self.mark) }, "details: \(details)")
    }

    @Test("a removed folder meets a rule on a folder below a link, also with a slash at the end of its path")
    func aRemovedFolderBelowALinkHidesTheContent() async throws {
        let fixture = try Fixture()
        let inner = fixture.root.appendingPathComponent("\(Self.secretsFolder)/sub/inner")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try Self.content.write(to: inner.appendingPathComponent("key.txt"), atomically: true, encoding: .utf8)
        let linked = try fixture.linkingTheDeniedFolder()
        let rule = PersonRule(commands: [Self.readFile], folders: linked.folders.map { $0 + "sub/inner/" })
        let path = "\(Self.secretsFolder)/sub/"

        let details = try await fixture.progressDetails(of: Self.removeFolder(path), under: rule)

        #expect(details.contains { FileChangeSet(operationEventDetail: $0) != nil }, "details: \(details)")
        #expect(!details.contains { $0.contains(Self.mark) }, "details: \(details)")
    }

    @Test("the progress event of a change of a readable file keeps its content")
    func theProgressEventKeepsTheContentOfAReadableFile() async throws {
        let fixture = try Fixture()

        let details = try await fixture.progressDetails(
            of: Self.edit(Self.openFile, find: Self.uniqueFind), under: fixture.rule(.readFileInFolder))

        #expect(details.contains { $0.contains(Self.mark) }, "details: \(details)")
    }

    @Test(
        "a folder rule lets an edit outside the folder give its content",
        arguments: [Denial.readFileInFolder, .readsInFolder])
    func anEditOutsideTheDeniedFolderGivesTheContent(_ denial: Denial) async throws {
        let fixture = try Fixture()
        let rule = fixture.rule(denial)

        let failed = try await fixture.snippet(
            "tools.files.edit({ path: \(Self.literal(Self.openFile)), find: [\(Self.literal(Self.similarFind))], "
                + "replace: [\(Self.literal(Self.replacement))] })", under: rule)
        let applied = try await fixture.snippet(
            "tools.files.edit({ path: \(Self.literal(Self.openFile)), find: [\(Self.literal(Self.uniqueFind))], "
                + "replace: [\(Self.literal(Self.replacement))] })", under: rule)

        #expect(failed.contains(Self.mark), "output: \(failed)")
        #expect(applied.contains(Self.mark), "output: \(applied)")
    }
}
