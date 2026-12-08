// The field marks of the fields that give the content of a file (Extras
// `GraphQLFieldMarks`, a mark of a nested field; step 3b): `File.text`, the
// lines of a search, the diffs of the files, of git and of the snapshots. Each
// such field runs the operation `read file` of the `files` tool, so a rule on
// `read file` stops a read of the content through each endpoint, at each depth
// of a document and in a fragment. A selection with no content, for example
// `file(id:) { id }`, runs no read.

import Foundation
import FoundationModelsExtras

/// The marks of the fields that give the content of a file.
enum FileContentMarks {
    /// Makes a `files` tool that only describes its operations. Its context is
    /// the temporary folder of the process, and the marks read no file: they
    /// read only the declarations of the operations.
    ///
    /// - Returns: The tool.
    static func describingTool() -> FilesTool {
        do {
            return try FilesTool(context: FileContext(root: FileManager.default.temporaryDirectory))
        } catch {
            // The operations of the tool are a static list, and the tests of the
            // tool build it: a schema that does not fuse is an error of the code.
            preconditionFailure("The operations of the files tool do not fuse into one schema: \(error)")
        }
    }

    /// The operation of a field of `tool` with an op string.
    ///
    /// - Parameters:
    ///   - opString: The op string, for example `read file`.
    ///   - tool: The `files` tool.
    /// - Returns: The operation, with the facts of its one declaration.
    static func operation(_ opString: String, of tool: FilesTool) -> GraphQLFieldOperation {
        guard let descriptor = tool.operationDescriptors.first(where: { $0.opString == opString }) else {
            // Each op string here is the `opString` of an operation of the tool.
            preconditionFailure("The files tool has no operation \(opString).")
        }
        return GraphQLFieldOperation(tool: tool.name, descriptor: descriptor)
    }

    /// Gives the mark `read file` to each field of a list.
    ///
    /// - Parameters:
    ///   - coordinates: The fields that give the content of a file, each as
    ///     `Type.field`, for example `File.text`.
    ///   - tool: The `files` tool.
    /// - Returns: The mark of each field, by its coordinate.
    static func marks(of coordinates: [String], tool: FilesTool) -> [String: GraphQLFieldMark] {
        let read = GraphQLFieldMark(operations: [operation(ReadFile.opString, of: tool)])
        return Dictionary(uniqueKeysWithValues: coordinates.map { coordinate in (coordinate, read) })
    }
}
