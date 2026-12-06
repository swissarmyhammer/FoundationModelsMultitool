// `MCPServersNameTests` — each operation of the `mcpServers` tool has the
// parameters of the endpoint field that does the same work (TestudoApp D250).
//
// The noun is not a catalog noun, so the catalog check of the toolkit is not
// for it. `MCPServersAliasTests` checks the aliases.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Tests for the parameter names of ``MCPServersTool`` and ``MCPServersGraph``.
@Suite("MCPServersNameTests")
struct MCPServersNameTests {

    /// One operation of a tool, the endpoint field that does its work, and the
    /// names that only one side has.
    struct NameCase: Sendable, CustomTestStringConvertible {
        /// The op string.
        let op: String

        /// The coordinate of the endpoint field, for example `Query.mcpServer`.
        let coordinate: String

        /// The names that only the tool has.
        var onlyTool: Set<String> = []

        /// The names that only the endpoint has.
        var onlyEndpoint: Set<String> = []

        /// The name of the case in the test report.
        var testDescription: String { "\(op) and \(coordinate)" }
    }

    /// Reads the names that a field of a schema takes: its arguments, or the
    /// fields of the input object that is the argument `input`.
    ///
    /// - Parameters:
    ///   - coordinate: The coordinate of the field.
    ///   - schema: The SDL of the endpoint.
    /// - Returns: The names.
    /// - Throws: An error from the schema, or the failure of a requirement.
    private static func names(of coordinate: String, in schema: String) throws -> Set<String> {
        let parts = coordinate.split(separator: ".").map(String.init)
        let type = try #require(try buildSchema(source: schema).getType(name: parts[0]) as? GraphQLObjectType)
        let arguments = try #require(try type.fields()[parts[1]]).args
        let nested = try arguments.flatMap { name, argument -> [String] in
            guard name == "input", let input = getNamedType(type: argument.type) as? GraphQLInputObjectType else {
                return [name]
            }
            return Array(try input.fields().keys)
        }
        return Set(nested)
    }

    /// The names of the secrets. A model never gives a secret value: it names
    /// the secret, and the user gives the value.
    private static let secretNames: Set = ["secretHeaders", "secretEnv"]

    /// The values that only a client gives: the secret values, the headers,
    /// whose values are references to secrets, and the switch, which is the
    /// work of `enable mcp server` and `disable mcp server` in the tool.
    private static let clientNames: Set = ["headerSecrets", "envSecrets", "headers", "enabled"]

    /// Each operation of the `mcpServers` tool.
    static let serverCases = [
        NameCase(op: "list mcp servers", coordinate: "Query.mcpServers"),
        NameCase(op: "show mcp server", coordinate: "Query.mcpServer"),
        NameCase(
            op: "add mcp server", coordinate: "Mutation.addMCPServer", onlyTool: secretNames,
            onlyEndpoint: clientNames),
        NameCase(
            op: "edit mcp server", coordinate: "Mutation.updateMCPServer", onlyTool: secretNames,
            onlyEndpoint: clientNames),
        NameCase(op: "remove mcp server", coordinate: "Mutation.removeMCPServer"),
        // The verb gives the value of `enabled`.
        NameCase(
            op: "enable mcp server", coordinate: "Mutation.setMCPServerEnabled", onlyEndpoint: ["enabled"]),
        NameCase(
            op: "disable mcp server", coordinate: "Mutation.setMCPServerEnabled", onlyEndpoint: ["enabled"]),
    ]

    /// The registry of each case.
    private static let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage([]))

    @Test("an operation of the mcpServers tool has the parameters of its field", arguments: serverCases)
    func aServerOperationHasTheNamesOfItsField(_ nameCase: NameCase) throws {
        let tool = try MCPServersTool(registry: Self.registry) { _ in true }
        let operation = try #require(tool.operationDescriptors.first { $0.opString == nameCase.op })
        let toolNames = Set(operation.parameters.map(\.name))
        let endpointNames = try Self.names(
            of: nameCase.coordinate, in: MCPServersGraph.endpoint(of: Self.registry).schema)

        #expect(toolNames.subtracting(endpointNames) == nameCase.onlyTool)
        #expect(endpointNames.subtracting(toolNames) == nameCase.onlyEndpoint)
    }

    @Test("each operation of the mcpServers tool has a case")
    func eachServerOperationHasACase() throws {
        let tool = try MCPServersTool(registry: Self.registry) { _ in true }

        #expect(tool.operationDescriptors.map(\.opString) == Self.serverCases.map(\.op))
    }
}
