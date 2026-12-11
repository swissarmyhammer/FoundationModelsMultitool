// `FileReadAccess` — whether a running call can read the content of a file
// (cards ^fhcd3k2 and ^kytx9nr).
//
// An edit by content is a change whose answer depends on the text of the file:
// a find applies, or it does not, or it has two matches. Each answer is one
// fact about the text, so many answers are the text. So `edit` and `patch` ask
// each check of the host about `read file` of the file (`ReadAccess`), with the
// path as the arguments and as the reached files (`ReadReach.pathsKey`), as a
// read gives them. A rule about a folder thus selects it. The question gives
// each path as the caller wrote it, made absolute, and as the guard resolved
// it, because a rule can name a symbolic link or its target.
//
// On a denial the verb gives one refusal (``FileReadAccess/editRefusal``)
// before it looks at the file: before it knows if the file is there, if it is
// text, and if a find is in it. A write of the whole content reads nothing, so
// it asks nothing.
//
// The same question comes before the progress event of a change, which the
// model reads (`FileChangeJournal`).

import FoundationModelsExtras

/// The question about `read file` of the files of a call.
enum FileReadAccess {
    /// The code of the refusal of an edit by content.
    static let editRefusalCode = FilesGraphError.Code.editNeedsRead.rawValue

    /// What the refusal of an edit by content tells the model. It is one text
    /// for each file and each edit, so it tells nothing about a file.
    static let editRefusalReason =
        "You cannot read this file, so this file may be written whole, not edited by its content. To change it, "
        + "give its full new content. Do not try other edits. Tell the user if you need its text."

    /// The correction of a verb that refuses an edit by content: the code and
    /// the reason.
    static let editRefusal = "\(editRefusalCode): \(editRefusalReason)"

    /// Tells if the running call can read the file at one path of a call.
    ///
    /// - Parameters:
    ///   - path: The path as the caller wrote it.
    ///   - pathGuard: The guard that resolves it. A file that is not there
    ///     resolves too, so the question does not depend on it.
    /// - Returns: `true` when each check allows the read of it.
    static func canRead(_ path: String, using pathGuard: PathGuard) async -> Bool {
        var paths = [pathGuard.absolutePath(of: path)]
        if case .success(let url) = pathGuard.validatePath(path, absentFolders: .accepted) {
            paths.append(url.path)
        }
        return await canRead(paths)
    }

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
                    pathArgument: first, ReadReach.pathsKey: ReadReach.pathsOfQuestion(paths),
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
