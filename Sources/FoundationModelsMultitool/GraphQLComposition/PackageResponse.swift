// The response of a package document, read back for the composed response
// (M3 of the unified namespace; the half of Multitool, section 2, "Errors").
//
// - The path of each error moves under the group: `["trashNote"]` of the
//   package document `trash: trashNote(...)` is `["trash"]` there, and
//   `["notes", "trash"]` in the composed response. An alias stays.
// - `extensions.code` and each other extension of an error stay.
// - `extensions.rewrites` of the package go into the composed response, with
//   the response key of the group at the start of each path.
// - `extensions.warnings` of the package go into the composed response.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The response of one package document: its data, its errors, its rewrites
/// and its warnings.
struct PackageResponse: Sendable {
    /// A key of a response, an error, a rewrite or a warning.
    private enum Key {
        /// The `data` of a response.
        static let data = "data"

        /// The `errors` of a response.
        static let errors = "errors"

        /// The `extensions` of a response or of an error.
        static let extensions = "extensions"

        /// The `rewrites` of the `extensions` of a response.
        static let rewrites = "rewrites"

        /// The `warnings` of the `extensions` of a response.
        static let warnings = "warnings"

        /// The `message` of an error or of a warning.
        static let message = "message"

        /// The `code` of a warning.
        static let code = "code"

        /// The `path` of an error or of a rewrite.
        static let path = "path"

        /// The `from` of a rewrite.
        static let from = "from"

        /// The `to` of a rewrite.
        static let to = "to"
    }

    /// The `data` of the response, or `nil` when it has none.
    let data: Map?

    /// The errors of the response, with their paths in the package document.
    let errors: [GraphQLError]

    /// The rewrites of the response, with their paths in the package document.
    let rewrites: [NameRewrite]

    /// The warnings of the response.
    let warnings: [ResponseWarning]

    /// Reads the JSON text of a package response.
    ///
    /// - Parameter json: The JSON text.
    /// - Throws: An error of the JSON decoder when the text is not a JSON object.
    init(json: String) throws {
        let response = try JSONDecoder().decode(Map.self, from: Data(json.utf8))
        let extensions = response[Key.extensions]
        data = Self.present(response[Key.data])
        errors = (response[Key.errors].array ?? []).map(Self.error(of:))
        rewrites = (extensions[Key.rewrites].array ?? []).map { rewrite in
            NameRewrite(
                from: rewrite[Key.from].string ?? "", to: rewrite[Key.to].string ?? "",
                path: (rewrite[Key.path].array ?? []).map { element in element.string ?? element.description })
        }
        warnings = (extensions[Key.warnings].array ?? []).map { warning in
            ResponseWarning(message: warning[Key.message].string ?? "", code: warning[Key.code].string)
        }
    }

    /// Gives the errors of the response with a path that starts with some response keys.
    ///
    /// - Parameter keys: The response keys before the path of the package document, for example `["notes"]`.
    /// - Returns: The errors. An error with no path gets the keys as its path.
    func errors(under keys: [String]) -> [GraphQLError] {
        errors.map { error in
            GraphQLError(
                message: error.message, locations: [],
                path: IndexPath(keys.map(\.indexPathValue) + error.path.elements), extensions: error.extensions)
        }
    }

    /// Gives the rewrites of the response with a path that starts with some response keys.
    ///
    /// - Parameter keys: The response keys before the path of the package document, for example `["notes"]`.
    /// - Returns: The rewrites.
    func rewrites(under keys: [String]) -> [NameRewrite] {
        rewrites.map { rewrite in NameRewrite(from: rewrite.from, to: rewrite.to, path: keys + rewrite.path) }
    }

    /// Gives one error of the response, with its message, its path and its extensions, and no location: a
    /// location of the package document is not a place in the document of the caller.
    ///
    /// - Parameter error: The error object.
    /// - Returns: The error.
    private static func error(of error: Map) -> GraphQLError {
        let path = (error[Key.path].array ?? []).map { element -> IndexPathValue in
            element.int.map(IndexPathValue.index) ?? .key(element.string ?? element.description)
        }
        let extensions = (error[Key.extensions].dictionary ?? [:]).map { key, value in (key, value) }
        return GraphQLError(
            message: error[Key.message].string ?? "", locations: [], path: IndexPath(path),
            extensions: Dictionary(extensions) { first, _ in first })
    }

    /// Gives a value, or `nil` when it is `null` or not there.
    ///
    /// - Parameter value: The value.
    /// - Returns: The value, or `nil`.
    private static func present(_ value: Map) -> Map? {
        switch value {
        case .null, .undefined: nil
        default: value
        }
    }
}
