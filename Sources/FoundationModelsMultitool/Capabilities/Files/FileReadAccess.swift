// `FileReadAccess` — whether the answer of a running call can show the content
// of a file (card ^fhcd3k2).
//
// An edit and a patch are changes. Their answers also show content of the
// file: an edit that did not apply gives the lines near its find text, and an
// edit that applied gives the whole file. That content is what `read file`
// gives. So the verb asks each check of the host about `read file` of the file
// (`ReadAccess`), with the path as the arguments and as the reached files
// (`ReadReach.pathsKey`), as a read gives them. A rule about a folder thus
// selects it. The question gives each path as the caller wrote it, made
// absolute, and as the guard resolved it, because a rule can name a symbolic
// link or its target.
//
// The same question comes before the progress event of a change, which the
// model reads (`FileChangeJournal`).
//
// A denial does not stop the change. The answer keeps the reason and the line
// numbers, and has no text of the file and nothing that comes from its text:
// no hash, size, encoding or line ending.

import FoundationModelsExtras

/// The question about `read file` of the files of an answer.
enum FileReadAccess {
    /// The sentence of an answer that leaves out the content of a file.
    static let hiddenContentNote =
        "The content of the file is not shown, because you cannot read this file. Do not use more edits to find "
        + "its text. Tell the user if you need it."

    /// Tells if the running call can show the content of some files, as
    /// `read file` does.
    ///
    /// - Parameter paths: The files of one answer, each as an absolute path:
    ///   each path as the caller wrote it and as the guard resolved it. The
    ///   first one is the `path` of the question.
    /// - Returns: `true` when each check allows the read of them, also when no
    ///   check sees the call.
    static func canRead(_ paths: [String]) async -> Bool {
        guard let first = paths.first else {
            return true
        }
        return await ReadAccess.allows(
            ReadAccess.Request(
                path: readPath, toolName: FilesTool.toolName, operation: readDescriptor,
                endpoint: FilesGraph.endpointName, field: readField, groupPath: readGroupPath,
                argumentsJSON: ArgumentsObject.json([
                    pathArgument: first, ReadReach.pathsKey: ReadReach.withTargets(paths).sorted(),
                ])))
    }

    /// The path of the verb that reads a file in a snippet.
    private static let readPath = "files.read"

    /// The field of the endpoint that gives the content of a file.
    private static let readField = "File.text"

    /// The path of the root field of that field in the one namespace.
    private static let readGroupPath = "query.files.file"

    /// The parameter of `read file` that names the file.
    private static let pathArgument = "path"

    /// The declaration of `read file`.
    private static let readDescriptor = GraphQLToolFieldMarks.descriptor(
        ReadFile.opString, of: FileContentMarks.describingTool())
}
