// `SharedParameterTextTests` — the texts of a parameter that several operations
// of one tool have.
//
// The schema of an operation tool has one property for each name. A parameter
// with one text has only that text. A parameter with different texts has each
// text with the names of its operations, and the model gets it in each session.
// So a different text needs a reason: the behavior of the operations is
// different.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsMultitool

/// The tests of the texts of the shared parameters.
@Suite("SharedParameterTextTests", .ownsTemporaryDirectories)
struct SharedParameterTextTests {
    /// The golden file: each shared parameter of each operation tool, with its
    /// operations, its text in the schema, and the reason of a difference.
    private static let goldenPath = "\(TestResource.surfaceGoldensDirectory)/operation-tool-shared-parameters.txt"

    /// The part of the JSON schema that has the texts.
    private struct Schema: Decodable {
        /// One property of the schema.
        struct Property: Decodable {
            /// The text that the model reads.
            let description: String?
        }

        /// Each property by its name.
        let properties: [String: Property]
    }

    /// One parameter that several operations of a tool have.
    private struct SharedParameter {
        /// The name of the tool and the name of the parameter.
        let name: String

        /// The operations that have the parameter.
        let operations: [String]

        /// True when the operations have different texts.
        let hasDifferentTexts: Bool

        /// The text that the model reads.
        let text: String
    }

    /// Why the texts of a parameter are different, by the tool and the name.
    private static let reasons = [
        "sessions.agent": "One finds sessions, and one selects the agent of a new session and has a default.",
        "sessions.cursor": "A list starts at the newest session, and a read can also start at an offset.",
        "sessions.folder": "One group finds sessions, and two make a session: the default and the rule of . differ.",
        "sessions.id": "The default and the cut of a fork differ, and a restore finds the session in the Trash.",
        "sessions.limit":
            "The items are sessions, messages or turns, and the search counts only its own sessions.",
        "sessions.message": "Only a fork can have no message.",
        "sessions.offset": "One has the default 1, and one gives turns with no offset.",
        "sessions.source": "Only the operations that find sessions can have no source.",
        "sessions.anyoneWithLink": "A new share has a default, and an edit keeps the old value.",
        "sessions.tags": "A start sets the tags, a tag adds them, and an untag removes them.",
        "sessions.thoughts": "The default of a share is true.",
        "sessions.toolOutput": "A new share has a default, and an edit keeps the old value.",
        "mcpServers.args": "An edit replaces the old arguments.",
        "mcpServers.command": "An edit can remove the url and the headers.",
        "mcpServers.enabled": "An edit with true on a server that is on starts a new connect, and writes nothing.",
        "mcpServers.filter":
            "A list keeps each server that matches it, in the stored order; a search ranks by its query, and the "
            + "filter only tests.",
        "mcpServers.env": "An edit removes each variable that the call does not give, also each secret one.",
        "mcpServers.tags": "An add gives the tags, a tag adds them, and an untag removes only the named ones.",
        "mcpServers.url": "An edit can remove the command, the arguments and the env.",
        "ask.max": "A number ask limits the number, and a choose many ask limits the count of the chosen options.",
        "ask.min": "A number ask limits the number, and a choose many ask limits the count of the chosen options.",
        "files.content": "A write makes or replaces the file, and an edit replaces only a file that is there.",
        "files.path":
            "A read and a write name a file, an edit needs it only with no patch, a list names a folder, a search "
            + "names a folder or a file, and a trash names a file or a folder.",
        "shell.commandID": "A read needs the command, and a search with no command searches each command.",
        "web.cursor": "A cursor of a read names the url and the format, and a cursor of a search names the search.",
        "web.limit":
            "A search counts hits and has the default 10, and a read counts characters and reads the whole page.",
    ]

    /// Finds each shared parameter of each operation tool of the package.
    ///
    /// The text of a parameter is the text of the schema of the tool, which
    /// a model reads. A parameter that only GraphQL-only operations share is
    /// in no schema of the tool, thus its text is the text of its first
    /// operation.
    ///
    /// The tools are the tools of ``ToolParameterDescriptionTests``, whose test
    /// fails for a new tool type that is not there.
    ///
    /// - Returns: The parameters, in the order of the tools and of the names.
    /// - Throws: What a tool throws.
    private static func sharedParameters() throws -> [SharedParameter] {
        let tools = try ToolParameterDescriptionTests.tools().compactMap { $0 as? any OperationDescribing }
        return try tools.flatMap { tool in
            let texts = try JSONDecoder().decode(Schema.self, from: JSONEncoder().encode(tool.parameters))
                .properties.compactMapValues(\.description)
            let uses = tool.operationDescriptors.flatMap { operation in
                operation.parameters.map { (name: $0.name, opString: operation.opString, text: $0.description) }
            }
            return try Dictionary(grouping: uses, by: \.name).filter { $0.value.count > 1 }
                .sorted { $0.key < $1.key }
                .map { name, uses in
                    SharedParameter(
                        name: "\(tool.name).\(name)", operations: uses.map(\.opString),
                        hasDifferentTexts: Set(uses.map(\.text)).count > 1,
                        text: try #require(texts[name] ?? uses.first?.text))
                }
        }
    }

    @Test("each parameter with different texts has a reason, and each reason has a difference")
    func eachDifferenceHasAReason() throws {
        let parameters = try Self.sharedParameters()

        #expect(parameters.filter(\.hasDifferentTexts).map(\.name).sorted() == Self.reasons.keys.sorted())
        #expect(
            Set(parameters.map { $0.name.prefix { $0 != "." } })
                == ["sessions", "mcpServers", "files", "shell", "web", "ask"])
    }

    @Test("the text of each shared parameter is the text that a person read for each of its operations")
    func theTextsMatchTheGoldenFile() throws {
        let blocks = try Self.sharedParameters().map { parameter in
            let operations = parameter.operations.joined(separator: ", ")
            let reason = Self.reasons[parameter.name].map { "\n  reason: \($0)" } ?? ""
            let text = parameter.text.replacing("\n", with: "\n    ")
            return "\(parameter.name)\n  operations: \(operations)\(reason)\n  text:\n    \(text)"
        }

        #expect(
            GraphQLSchemaGolden.problems(
                of: blocks.joined(separator: "\n\n"),
                against: RepositoryFile.root.appendingPathComponent(Self.goldenPath)
            ) == [])
    }
}
