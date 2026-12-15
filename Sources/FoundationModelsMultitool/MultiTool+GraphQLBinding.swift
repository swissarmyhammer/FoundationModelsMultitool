// `MultiTool+GraphQLBinding` — `tools.graphql` in a `runCode` snippet (M5 of
// the unified namespace; the half of Multitool, section 6).
//
// `tools.graphql` is a sibling binding, as `tools.runCode` and
// `tools.searchTools` are: the preamble binds it before the entries of the
// registry. It runs the model tool `graphql` through the same path as each
// other `tools.*` call, so it runs with the session of the run and passes the
// check of the host one time, with the path `graphql`. A snippet reads values,
// not text, so the binding gives the `data` of the response, and a response
// with an error throws. The value also reads as a response: `r.data` is the
// value itself, so `r.data.<group>` and `r.<group>` give the same data.

import Foundation
import FoundationModelsExtras

extension MultiTool {
    /// The `tools.*` path of the model tool `graphql` in a snippet, and its name.
    static let graphQLPath = "graphql"

    /// The flat global that the binding of ``graphQLPath`` installs under.
    ///
    /// `__`-prefixed for the reason of ``searchToolsHostName``.
    static let graphQLHostName = "__graphql"

    /// The key of the errors of a GraphQL response.
    static let graphQLErrorsKey = "errors"

    /// The key of the data of a GraphQL response.
    static let graphQLDataKey = "data"

    /// The preamble lines that bind `tools.graphql`.
    ///
    /// The binding gives the `data` of the response, and a model that knows the GraphQL response shape reads
    /// `r.data.<group>`. So the value also has a `data` property that is the value itself. The property is not
    /// enumerable: `JSON.stringify` and the value that a snippet returns do not show it, so the data does not show
    /// twice. A value that has a `data` key of its own (a group named `data`) keeps it.
    ///
    /// A member that the function does not have, for example `tools.graphql.query(...)` (default24b
    /// django__django-14667), calls `tools.graphql` with the same arguments. `then` is not such a member, so
    /// `await tools.graphql` gives the function.
    ///
    /// - Returns: The lines.
    static func graphQLBindingLines() -> [String] {
        [
            "tools.\(graphQLPath) = ((host) => {",
            "  const call = async (...args) => {",
            "    const value = await host(...args);",
            "    if (value !== null && typeof value === 'object' && !Array.isArray(value)",
            "        && !Object.prototype.hasOwnProperty.call(value, '\(graphQLDataKey)')) {",
            "      Object.defineProperty(value, '\(graphQLDataKey)', "
                + "{ value, enumerable: false, configurable: true, writable: true });",
            "    }",
            "    return value;",
            "  };",
            "  return new Proxy(call, { get(target, key) {",
            "    if (typeof key !== 'string' || key === 'then' || key in target) { return Reflect.get(target, key); }",
            "    return (...args) => target(...args);",
            "  } });",
            "})(\(graphQLHostName));",
            "delete globalThis.\(graphQLHostName);",
        ]
    }

    /// Gives the arguments object of a `tools.graphql` call.
    ///
    /// A snippet writes `tools.graphql(query, variables, operationName)`, so the values fill the keys of
    /// `GraphQLArguments` in their order, and a `null` value is left out. A snippet that writes one object, for
    /// example `tools.graphql({ query, variables })`, gives it as it is.
    ///
    /// - Parameter arguments: The arguments that the snippet gave.
    /// - Returns: One object with the keys of `GraphQLArguments`.
    static func graphQLArgumentObject(_ arguments: [InterpreterValue]) -> [InterpreterValue] {
        if case .object? = arguments.first {
            return arguments
        }
        let keys = GraphQLArguments.parameterDescriptors.map(\.name)
        let fields = zip(keys, arguments).filter { _, value in value != .null }
        return [.object(Dictionary(uniqueKeysWithValues: fields))]
    }

    /// Gives the value that a snippet gets for one response of `tools.graphql`: the `data` of the response.
    ///
    /// - Parameter response: The response, as the value that the call gave.
    /// - Returns: The `data` of the response, or `null` when it has none.
    /// - Throws: ``GraphQLSnippetError`` with the errors of a response that has an error, or with the response when
    ///   it is not an object.
    static func graphQLData(of response: InterpreterValue) throws -> InterpreterValue {
        guard case .object(let fields) = response else {
            throw GraphQLSnippetError(detail: try GraphQLSnippetError.json(of: response))
        }
        if case .array(let errors)? = fields[graphQLErrorsKey], !errors.isEmpty {
            throw GraphQLSnippetError(detail: try GraphQLSnippetError.json(of: .array(errors)))
        }
        return fields[graphQLDataKey] ?? .null
    }
}

/// The error that `tools.graphql` throws for a response with an error: the snippet catches it, or the run gives it to
/// the model as a repairable error.
struct GraphQLSnippetError: Error, Equatable, CustomStringConvertible, LocalizedError {
    /// The errors of the response as JSON, each with its message, its path and its code.
    let detail: String

    /// The text that the snippet reads: the errors, and what to do.
    var description: String {
        "tools.\(MultiTool.graphQLPath) gave errors: \(detail) Correct the document with the codes and the messages, "
            + "and send it again."
    }

    /// The same text as ``description``, for a host that reads a `LocalizedError`.
    var errorDescription: String? { description }

    /// Gives a value as JSON text, with sorted keys.
    ///
    /// - Parameter value: The value.
    /// - Returns: The JSON text.
    /// - Throws: An error from the JSON encoder.
    static func json(of value: InterpreterValue) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
