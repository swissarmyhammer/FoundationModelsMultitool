// `OperationToolAnswer` — the plain text of an answer of an `OperationTool`.
//
// An `OperationTool` of Extras encodes the output of each operation as JSON.
// An operation whose output is a `String` thus answers with a JSON string, and
// a tool that wraps the operation tool gives the model the text in it.

import Foundation

/// Reads the answer of an `OperationTool` as the text that the model reads.
enum OperationToolAnswer {
    /// The plain text of an answer of an operation tool.
    ///
    /// The operation tool encodes the text of an operation as a JSON string.
    /// A refusal of its resolver is plain text already, and stays as it is.
    ///
    /// - Parameter answer: The answer of the operation tool.
    /// - Returns: The plain text.
    static func plainText(of answer: String) -> String {
        (try? JSONDecoder().decode(String.self, from: Data(answer.utf8))) ?? answer
    }
}
