// `BooksOperationTool` — a small operation tool of Extras, with the resolver of Extras, for the tests that call one
// root-level tool both directly and in a snippet. Its two operations answer a text that names what they did, thus
// two calls that ran one operation give one answer.

import FoundationModels
import FoundationModelsExtras
import Operations

/// The context of the operations of ``BooksOperationTool``: they keep no state.
struct BooksContext: Sendable {}

/// Adds one book (`add book`). Its `title` is a name that no other operation of the tool has, thus a payload with
/// no `op` and a `title` infers this operation.
@Generable
@Operation(verb: "add", noun: "book", description: "Adds one book to the shelf.", exposure: .both)
struct AddBook {
    /// The title of the book.
    @Guide(description: "The title of the book.")
    var title: String
}

extension AddBook {
    /// Answers the title of the book that it added.
    ///
    /// - Parameter context: The context of the tool, which holds nothing.
    /// - Returns: The answer.
    func execute(in context: BooksContext) async throws -> String {
        "added \(title)"
    }
}

/// Shows one book (`show book`).
@Generable
@Operation(verb: "show", noun: "book", description: "Shows one book of the shelf.", isReadOnly: true, exposure: .both)
struct ShowBook {
    /// The id of the book.
    @Guide(description: "The id of the book.")
    var id: String
}

extension ShowBook {
    /// Answers the id of the book that it showed.
    ///
    /// - Parameter context: The context of the tool, which holds nothing.
    /// - Returns: The answer.
    func execute(in context: BooksContext) async throws -> String {
        "book \(id)"
    }
}

/// Makes the `books` tool: ``AddBook`` and ``ShowBook`` under the default resolver of Extras.
enum BooksOperationTool {
    /// The name of the tool.
    static let name = "books"

    /// Makes the tool.
    ///
    /// - Returns: The tool.
    /// - Throws: The error of `OperationTool.init` when the schema of the operations cannot be fused.
    static func make() throws -> OperationTool<BooksContext> {
        try OperationTool(
            name: name, description: "Keeps the books of one shelf.", context: BooksContext(),
            operations: [AnyOperation(AddBook.self), AnyOperation(ShowBook.self)])
    }
}
