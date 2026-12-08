// `OperationAnswer` — the plain text of an answer of an Extras
// `OperationTool` whose operations give text.

import Foundation

/// The answer of an operation tool whose operations give text.
///
/// `AnyOperation` encodes the output of an operation as JSON, thus a text
/// comes back as a JSON string. A refusal of the resolver is plain text
/// already.
enum OperationAnswer {
    /// The plain text of an answer of the operation tool.
    ///
    /// - Parameter answer: The answer of the operation tool.
    /// - Returns: The text of the JSON string, or the answer as it is when it
    ///   is not a JSON string.
    static func plainText(of answer: String) -> String {
        (try? JSONDecoder().decode(String.self, from: Data(answer.utf8))) ?? answer
    }
}
