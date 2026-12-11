// The mutations of the `files` GraphQL endpoint (D251 (i)): each mutation
// does the work of a write verb of `tools.files`, over the same
// `FileContext`.
//
// A mutation calls its verb, so the `PathGuard`, the refusals and the change
// journal are the code of the verb. The verb gives a refusal in band, as a
// `correction`; the mutation gives it as `INVALID_FILE`. Before the verb runs,
// the mutation refuses a read-only session (`FILE_READ_ONLY`), and it sends
// the path through the guard, so a path outside the session gives
// `PATH_REFUSED` and a path that the host denies gives `PATH_DENIED`, the same
// codes as the queries. The change feed runs the mutations one after the other
// and reads the tree again after each one, so each mutation gives one change,
// which is in the feed when the response comes. The checks of a mutation run
// in that same line, so no other mutation can make or remove the file between
// the check and the write. Another writer, for example a verb of the model or
// an editor, does not use that line: the write of `addFile` is exclusive, so
// the file system refuses to replace a file that such a writer makes after the
// check. `patchFiles` writes an added file in the same exclusive way.
//
// The names come from the catalog contract (TestudoApp D250, D251): a verb
// that does the work of a catalog operation of the `file` noun gives the
// field the name of the contract. `addFile` does the work of `write` for a path
// that has no file, `updateFile` does the work of `edit` for a path that has a
// file, and `removeFile` does the work of `delete`. `addFolder`
// does the work of `makeDirectory`, `removeFolder` the work of
// `removeDirectory`, and `patchFiles` the work of `patch`. The fields of each
// input are the parameters of the verb.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL

// MARK: - The inputs

/// The `input` argument of a mutation.
struct FilesGraphMutationArguments<Input: Codable & Sendable>: Codable, Sendable {
    /// The input object.
    let input: Input
}

/// The `AddFileInput` input object: the parameters of the `write` verb, with
/// the path of the file as its id.
struct FilesGraphAddFileInput: Codable, Sendable {
    /// The id of the file to make: its path.
    let id: ToolkitID

    /// The full content of the new file.
    let content: String
}

/// The `UpdateFileInput` input object: the parameters of the `edit` verb, with
/// the path of the file as its id. A call gives the content or the edits, and
/// not the two.
struct FilesGraphUpdateFileInput: Codable, Sendable {
    /// The id of the file to change: its path.
    let id: ToolkitID

    /// The full content that replaces the whole file, or `nil` for an edit.
    let content: String?

    /// The find values to locate, or `nil` for none.
    let find: [String]?

    /// The replace values: one for each find value, or one for all of them.
    let replace: [String]?

    /// Whether each occurrence of each find value changes, or `nil` for one.
    let replacesAll: Bool?

    /// The 1-based occurrence to select when a find value matches more than
    /// one site, or `nil` for none.
    let occurrence: Int?
}

/// The `RemoveFileInput` input object: the parameters of the `delete` verb.
struct FilesGraphRemoveFileInput: Codable, Sendable {
    /// The path of the file to delete.
    let path: String
}

/// The `TrashFileInput` input object: the parameters of the `trash file`
/// operation of the `files` tool, with the path of the item as its id.
struct FilesGraphTrashFileInput: Codable, Sendable {
    /// The id of the file or the folder to move to the Trash: its path.
    let id: ToolkitID

    /// Whether a folder that is not empty goes, with each file and folder in
    /// it, or `nil` for an empty folder only.
    let recursive: Bool?
}

/// The `PatchFilesInput` input object: the parameter of the `patch` verb.
struct FilesGraphPatchFilesInput: Codable, Sendable {
    /// The full patch envelope.
    let patch: String
}

/// The `AddFolderInput` input object: the parameters of the
/// `makeDirectory` verb.
struct FilesGraphAddFolderInput: Codable, Sendable {
    /// The path of the folder to make.
    let path: String

    /// Whether each absent parent folder is made too, or `nil` for yes.
    let parents: Bool?
}

/// The `RemoveFolderInput` input object: the parameters of the
/// `removeDirectory` verb.
struct FilesGraphRemoveFolderInput: Codable, Sendable {
    /// The path of the folder to remove.
    let path: String

    /// Whether a folder that is not empty is removed with all it holds, or
    /// `nil` for an empty folder only.
    let recursive: Bool?
}

// MARK: - The payloads

/// The `RemoveFilePayload` object: the id and the path of the removed file,
/// and the file that applies after the remove, as the catalog contract asks.
struct FilesGraphRemoveFilePayload: Codable, Sendable {
    /// The id of the removed file: its path.
    let id: ToolkitID

    /// The path of the removed file, relative to the session folder.
    let path: String

    /// The file that applies after the remove. Always `nil`: a file has no
    /// layer, so no other file applies at the path.
    let file: FilesGraphFile?
}

/// The `PatchFilesPayload` object: the result of the `patch` verb.
struct FilesGraphPatchFilesPayload: Codable, Sendable {
    /// The status of the whole patch: `applied`.
    let status: String

    /// One result for each file that the patch added, modified, deleted or
    /// moved: the fields of ``PatchFileResult``, with the paths that a client
    /// sees.
    let files: [Map]
}

/// The `AddFolderPayload` object: the result of the `makeDirectory` verb.
struct FilesGraphAddFolderPayload: Codable, Sendable {
    /// The path of the folder, relative to the session folder.
    let path: String

    /// Whether this call made the folder; `false` when it was there.
    let created: Bool
}

/// The `RemoveFolderPayload` object: the id of the removed folder, and the
/// result of the `removeDirectory` verb.
struct FilesGraphRemoveFolderPayload: Codable, Sendable {
    /// The id of the removed folder: its path.
    let id: ToolkitID

    /// The path of the folder, relative to the session folder.
    let path: String

    /// Whether this call removed the folder.
    let removed: Bool

    /// The number of regular files that the remove deleted.
    let filesRemoved: Int
}

// MARK: - The resolvers

extension FilesGraphResolver {
    /// Resolves `Mutation.addFile`: the work of the `write` verb for a path
    /// where there is nothing. It never replaces a file.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The file that the call made.
    /// - Throws: The refusals of ``write(in:_:)``,
    ///   ``FilesGraphError/fileExists(reason:)`` for a path that has a file, a
    ///   folder or a package, and ``FilesGraphError/invalidFile(correction:)``
    ///   for a correction of the verb.
    func addFile(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphAddFileInput>
    ) async throws -> FilesGraphFile {
        let input = arguments.input
        let path = input.id.text
        return try await write(in: context) {
            let url = try guardedURL(of: path)
            if let existing = try item(at: url) {
                throw FilesGraphError.fileExists(reason: FilesGraphError.fileExistsReason(path: existing.path))
            }
            try await writeContent(input.content, to: path, at: url)
            return try writtenItem(at: url, path: path)
        }
    }

    /// Resolves `Mutation.updateFile`: the work of the `edit` verb, for the
    /// full content of a file that is there or for the edits. The verb has the
    /// rule that a call gives one of the two.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The file after the write.
    /// - Throws: The refusals of ``write(in:_:)``,
    ///   ``FilesGraphError/editNeedsRead`` for each call but one with only the
    ///   content, when the caller cannot read the file, the `NOT_FOUND` of the
    ///   toolkit for a path where there is nothing, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a call with the
    ///   content and the edits or with none of them, for a correction of the
    ///   verb, or for an edit that did not apply.
    func updateFile(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphUpdateFileInput>
    ) async throws -> FilesGraphFile {
        let input = arguments.input
        let path = input.id.text
        return try await write(in: context) {
            // The verb comes first: its refusal of an unreadable file must come before the check that the file is
            // there.
            _ = try guardedURL(of: path)
            let result = try await Edit(context: self.context)
                .call(
                    arguments: EditArguments(
                        path: path, find: input.find, replace: input.replace, replacesAll: input.replacesAll,
                        occurrence: input.occurrence, content: input.content))
            try Self.requireNoReadRefusal(result.correction)
            let url = try existingURL(of: path)
            try Self.require(no: result.correction)
            try Self.requireApplied(status: result.status, outcomes: result.outcomes)
            return try writtenItem(at: url, path: path)
        }
    }

    /// Writes the full content of a new file with the work of the `write` verb.
    ///
    /// - Parameters:
    ///   - content: The full content.
    ///   - path: The path of the call.
    ///   - url: The location that the guard gave for the path, for the error.
    ///   - steps: The file system calls of the write.
    /// - Throws: ``FilesGraphError/fileExists(reason:)`` when something is at
    ///   the path, and ``FilesGraphError/invalidFile(correction:)`` for a
    ///   correction of the verb.
    func writeContent(
        _ content: String, to path: String, at url: URL, steps: AtomicWriter.RenameSteps = .system
    ) async throws {
        let result: WriteResult
        do {
            result = try await Write(context: context)
                .write(WriteArguments(path: path, content: content), existingFile: .refused, steps: steps)
        } catch let error as AtomicWriter.DestinationExistsError {
            throw FilesGraphError.fileExists(
                reason: PathCorrective.message(
                    FilesGraphError.fileExistsReason(path: clientPath(of: url)), leftFiles: error.leftFiles,
                    shownPath: context.pathGuard.shownPath(of:)))
        }
        try Self.require(no: result.correction)
    }

    /// Resolves `Mutation.removeFile`: the work of the `delete` verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The id and the path of the file, with no file that applies
    ///   after the remove.
    /// - Throws: The errors of ``removeItem(in:path:correction:verb:)``.
    func removeFile(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphRemoveFileInput>
    ) async throws -> FilesGraphRemoveFilePayload {
        let input = arguments.input
        let (path, _) = try await removeItem(in: context, path: input.path, correction: \.correction) {
            try await Delete(context: self.context)
                .call(arguments: DeleteArguments(path: input.path))
        }
        return FilesGraphRemoveFilePayload(id: ToolkitID(path), path: path, file: nil)
    }

    /// Resolves `Mutation.trashFile`: the work of the `trash file` operation
    /// of the `files` tool, which moves a file or a folder to the macOS Trash
    /// (the decision of the user, 2026-12-08). Finder puts it back.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The item as it was before the move: its id, its path, its
    ///   name and its kind. Its size and its text are those of the item in the
    ///   Trash, when the system gives its place there.
    /// - Throws: The refusals of ``write(in:_:)``, the `NOT_FOUND` of the
    ///   toolkit for a path where there is nothing, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a correction of the
    ///   operation.
    func trashFile(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphTrashFileInput>
    ) async throws -> FilesGraphFile? {
        let input = arguments.input
        let path = input.id.text
        return try await write(in: context) {
            let url = try removableURL(of: path)
            let before = try writtenItem(at: url, path: path)
            let result = try await TrashFile(path: path, recursive: input.recursive).execute(in: self.context)
            try Self.require(no: result.correction)
            let place = result.trashPath.map { URL(fileURLWithPath: $0) } ?? before.url
            return FilesGraphFile(path: before.path, kind: before.kind, url: place)
        }
    }

    /// Resolves `Mutation.patchFiles`: the work of the `patch` verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The status and the result of each file of the patch.
    /// - Throws: The refusals of ``write(in:_:)``,
    ///   ``FilesGraphError/pathRefused(reason:)`` when the guard refuses a
    ///   path of the patch, ``FilesGraphError/editNeedsRead`` when the patch
    ///   updates a file that the caller cannot read, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a correction of the
    ///   verb or a patch that did not apply.
    func patchFiles(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphPatchFilesInput>
    ) async throws -> FilesGraphPatchFilesPayload {
        try await applyPatch(arguments.input.patch, in: context)
    }

    /// Applies a patch envelope with the work of the `patch` verb. A note of
    /// the verb is a warning of the response, because the patch is applied.
    ///
    /// - Parameters:
    ///   - patch: The patch envelope.
    ///   - context: The context of the call.
    ///   - steps: The file system calls of the renames.
    /// - Returns: The status and the result of each file of the patch.
    /// - Throws: The errors of ``patchFiles(context:arguments:)``.
    func applyPatch(
        _ patch: String, in context: FilesGraphContext, steps: AtomicWriter.RenameSteps = .system
    ) async throws -> FilesGraphPatchFilesPayload {
        try await write(in: context) {
            // The verb gives the correction of an envelope that does not parse.
            for path in (try? PatchParser.parse(patch).get())?.flatMap(\.paths) ?? [] {
                _ = try guardedURL(of: path)
            }
            let result = try await Patch(context: self.context)
                .apply(PatchArguments(patch: patch), steps: steps)
            try Self.requireNoReadRefusal(result.correction)
            try Self.require(no: result.correction)
            try Self.requireApplied(status: result.status, outcomes: result.outcome.map { [$0] } ?? [])
            if let note = result.note { await context.warnings.add(note) }
            return FilesGraphPatchFilesPayload(status: result.status, files: try result.files.map(clientFileResult))
        }
    }

    /// The result of one file of a patch, with the paths that a client sees in
    /// place of the absolute paths of the verb.
    ///
    /// - Parameter text: The JSON text of a ``PatchFileResult``.
    /// - Returns: The result.
    /// - Throws: The decode error of the text.
    private func clientFileResult(_ text: String) throws -> Map {
        var result = try Map.decodingJSON(Data(text.utf8))
        for name in ["path", "movedTo"] {
            if let path = result[name].string {
                result[name] = .string(clientPath(of: URL(fileURLWithPath: path)))
            }
        }
        return result
    }

    /// Resolves `Mutation.addFolder`: the work of the `makeDirectory` verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The path of the folder, and whether this call made it.
    /// - Throws: The refusals of ``write(in:_:)``, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a correction of the
    ///   verb.
    func addFolder(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphAddFolderInput>
    ) async throws -> FilesGraphAddFolderPayload {
        let input = arguments.input
        return try await write(in: context) {
            let url = try guardedURL(of: input.path)
            let result = try await MakeDirectory(context: self.context)
                .call(arguments: MakeDirectoryArguments(path: input.path, parents: input.parents))
            try Self.require(no: result.correction)
            return FilesGraphAddFolderPayload(path: clientPath(of: url), created: result.created)
        }
    }

    /// Resolves `Mutation.removeFolder`: the work of the `removeDirectory`
    /// verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The id and the path of the folder, whether this call removed
    ///   it, and the number of files that the remove deleted.
    /// - Throws: The errors of ``removeItem(in:path:correction:verb:)``.
    func removeFolder(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphRemoveFolderInput>
    ) async throws -> FilesGraphRemoveFolderPayload {
        let input = arguments.input
        let (path, result) = try await removeItem(in: context, path: input.path, correction: \.correction) {
            try await RemoveDirectory(context: self.context)
                .call(arguments: RemoveDirectoryArguments(path: input.path, recursive: input.recursive))
        }
        return FilesGraphRemoveFolderPayload(
            id: ToolkitID(path), path: path, removed: result.removed, filesRemoved: result.filesRemoved)
    }

    /// Removes the item at a path with a verb: the shared steps of
    /// `removeFile` and `removeFolder`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - path: The path of the call.
    ///   - correction: The correction in the result of the verb.
    ///   - verb: The call of the verb.
    /// - Returns: The path of the removed item, relative to the session
    ///   folder, and the result of the verb.
    /// - Throws: The refusals of ``write(in:_:)``, the `NOT_FOUND` of the
    ///   toolkit for a path where there is nothing, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a correction of the
    ///   verb.
    private func removeItem<Output: Sendable>(
        in context: FilesGraphContext, path: String, correction: KeyPath<Output, String?> & Sendable,
        verb: @escaping @Sendable () async throws -> Output
    ) async throws -> (path: String, result: Output) {
        try await write(in: context) {
            let url = try removableURL(of: path)
            let result = try await verb()
            try Self.require(no: result[keyPath: correction])
            return (clientPath(of: url), result)
        }
    }

    // MARK: The rules of each mutation

    /// Runs the work of one mutation: it refuses a read-only session, then
    /// runs the work in the change feed, which records the change before the
    /// response comes.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - work: The work of the mutation.
    /// - Returns: The result of the work.
    /// - Throws: ``FilesGraphError/readOnly`` for a read-only session, and the
    ///   error of the work.
    private func write<Output: Sendable>(
        in context: FilesGraphContext, _ work: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        guard !self.context.readOnly else {
            throw FilesGraphError.readOnly
        }
        return try await context.changes.record(work)
    }

    /// Sends a path through the guard, and checks that something is at it.
    ///
    /// - Parameter path: The path of the call.
    /// - Returns: The absolute location.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, and the `NOT_FOUND` of the toolkit when nothing is at
    ///   the path.
    private func existingURL(of path: String) throws -> URL {
        let url = try guardedURL(of: path)
        guard try item(at: url) != nil else {
            throw GraphQLToolkitError.notFound(kind: Self.itemKind, id: context.pathGuard.shownPath(path))
        }
        return url
    }

    /// The location that a remove works on: the link itself for a symlink,
    /// as the `delete` and `removeDirectory` verbs remove it, else the
    /// location that the guard gives, where something must be.
    ///
    /// - Parameter path: The path of the call.
    /// - Returns: The absolute location.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, ``FilesGraphError/pathDenied(reason:)`` for a denied
    ///   path and for a folder that holds one, and the `NOT_FOUND` of the
    ///   toolkit when nothing is at the path.
    private func removableURL(of path: String) throws -> URL {
        switch self.context.pathGuard.validateSymlinkLocation(path) {
        case .success(let link):
            return link
        case .failure(let violation):
            throw FilesGraphError.refusing(violation)
        case nil:
            let url = try existingURL(of: path)
            if let violation = self.context.pathGuard.deniedFolderViolation(url) {
                throw FilesGraphError.refusing(violation)
            }
            return url
        }
    }

    /// The item that a write left at a location.
    ///
    /// - Parameters:
    ///   - url: The location that the guard gave.
    ///   - path: The path of the call, for the error.
    /// - Returns: The item.
    /// - Throws: The `NOT_FOUND` of the toolkit when nothing is at the
    ///   location, for example when a process removed the file after the
    ///   write.
    private func writtenItem(at url: URL, path: String) throws -> FilesGraphFile {
        guard let item = try item(at: url) else {
            throw GraphQLToolkitError.notFound(kind: Self.itemKind, id: context.pathGuard.shownPath(path))
        }
        return item
    }

    /// The kind of item that a `NOT_FOUND` names.
    private static let itemKind = "file"

    /// Gives the correction of a verb as an error. The mutations and the
    /// search queries use it.
    ///
    /// - Parameter correction: The correction of the verb, or `nil`.
    /// - Throws: ``FilesGraphError/invalidFile(correction:)`` for a
    ///   correction.
    static func require(no correction: String?) throws {
        if let correction {
            throw FilesGraphError.invalidFile(correction: correction)
        }
    }

    /// Gives the refusal of an edit by content with its own code.
    ///
    /// - Parameter correction: The correction of the `edit` or the `patch`
    ///   verb, or `nil`.
    /// - Throws: ``FilesGraphError/editNeedsRead`` for
    ///   ``FileReadAccess/editRefusal``.
    private static func requireNoReadRefusal(_ correction: String?) throws {
        if correction == FileReadAccess.editRefusal {
            throw FilesGraphError.editNeedsRead
        }
    }

    /// Gives an edit or a patch that did not apply as an error.
    ///
    /// - Parameters:
    ///   - status: The status of the edit or the patch.
    ///   - outcomes: The JSON outcomes that say why it did not apply.
    /// - Throws: ``FilesGraphError/invalidFile(correction:)`` for a status
    ///   that is not `applied`.
    private static func requireApplied(status: String, outcomes: [String]) throws {
        guard status == EditOutcomeProjection.appliedStatus else {
            let detail = ([status] + outcomes).joined(separator: " ")
            throw FilesGraphError.invalidFile(correction: "The change did not apply: \(detail)")
        }
    }
}

// MARK: - The schema

extension FilesGraphAPI {
    /// The `AddFileInput` input object.
    ///
    /// - Returns: The input object.
    static func addFileInput() -> SchemaType {
        Input(FilesGraphAddFileInput.self, as: "AddFileInput") {
            InputField("id", at: \.id).description(idDescription)
            InputField("content", at: \.content).description("The full content of the new file.")
        }
        .description("The file to make, and its content: the parameters of tools.files.write.")
    }

    /// The text of the description of the `id` of a file in an input.
    static let idDescription =
        "The id of the file: its path, relative to the session folder. A path outside the folders of the session "
        + "gives PATH_REFUSED, and a path that the host denies gives PATH_DENIED."

    /// The `TrashFileInput` input object.
    ///
    /// - Returns: The input object.
    static func trashFileInput() -> SchemaType {
        Input(FilesGraphTrashFileInput.self, as: "TrashFileInput") {
            InputField("id", at: \.id).description(idDescription)
            InputField("recursive", at: \.recursive)
                .description("Whether a folder that is not empty goes, with all it holds. None: empty only.")
        }
        .description("The file or the folder to move to the Trash: the parameters of trash file of tools.files.")
    }

    /// The `UpdateFileInput` input object.
    ///
    /// - Returns: The input object.
    static func updateFileInput() -> SchemaType {
        Input(FilesGraphUpdateFileInput.self, as: "UpdateFileInput") {
            InputField("id", at: \.id).description(idDescription)
            InputField("content", at: \.content)
                .description(
                    "The full content to write. The write replaces the whole file. Give the content or the edits, "
                        + "and not the two.")
            InputField("find", at: \.find)
                .description(
                    "The find values: each one a literal text or an N:HH|text hashline anchor from a read.")
            InputField("replace", at: \.replace)
                .description("The replace values: one for each find value, or one for all of them.")
            InputField("replacesAll", at: \.replacesAll)
                .description("Whether each occurrence of each find value changes. None: one occurrence.")
            InputField("occurrence", at: \.occurrence)
                .description("The 1-based occurrence to select when a find value matches more than one site.")
        }
        .description(
            "The file to change, and its full content or the edits: the parameters of tools.files.edit.")
    }

    /// The `RemoveFileInput` input object.
    ///
    /// - Returns: The input object.
    static func removeFileInput() -> SchemaType {
        Input(FilesGraphRemoveFileInput.self, as: "RemoveFileInput") {
            InputField("path", at: \.path).description(pathDescription)
        }
        .description("The file to delete: the parameters of tools.files.delete. A folder is removeFolder.")
    }

    /// The `PatchFilesInput` input object.
    ///
    /// - Returns: The input object.
    static func patchFilesInput() -> SchemaType {
        Input(FilesGraphPatchFilesInput.self, as: "PatchFilesInput") {
            InputField("patch", at: \.patch)
                .description(
                    "The whole patch envelope, from *** Begin Patch to *** End Patch, with one or more "
                        + "Add/Update/Delete/Move file sections.")
        }
        .description("The patch to apply: the parameter of tools.files.patch.")
    }

    /// The `AddFolderInput` input object.
    ///
    /// - Returns: The input object.
    static func addFolderInput() -> SchemaType {
        Input(FilesGraphAddFolderInput.self, as: "AddFolderInput") {
            InputField("path", at: \.path).description(pathDescription)
            InputField("parents", at: \.parents)
                .description("Whether each absent parent folder is made too. None: they are made.")
        }
        .description("The folder to make: the parameters of tools.files.makeDirectory.")
    }

    /// The `RemoveFolderInput` input object.
    ///
    /// - Returns: The input object.
    static func removeFolderInput() -> SchemaType {
        Input(FilesGraphRemoveFolderInput.self, as: "RemoveFolderInput") {
            InputField("path", at: \.path).description(pathDescription)
            InputField("recursive", at: \.recursive)
                .description("Whether a folder that is not empty is removed with all it holds. None: empty only.")
        }
        .description("The folder to remove: the parameters of tools.files.removeDirectory.")
    }

    /// The `RemoveFilePayload` type.
    ///
    /// - Returns: The type.
    static func removeFilePayloadType() -> SchemaType {
        Type(FilesGraphRemoveFilePayload.self, as: "RemoveFilePayload") {
            Field("id", at: \.id).description("The id of the removed file: its path.")
            Field("path", at: \.path).description("The path of the removed file, relative to the session folder.")
            Field("file", at: \.file)
                .description(
                    "The file that applies after the remove. Always null: a file has no layer, so no other file "
                        + "applies at the path.")
        }
        .description("The result of removeFile.")
    }

    /// The `PatchFilesPayload` type.
    ///
    /// - Returns: The type.
    static func patchFilesPayloadType() -> SchemaType {
        Type(FilesGraphPatchFilesPayload.self, as: "PatchFilesPayload") {
            Field("status", at: \.status).description("The status of the whole patch: applied.")
            Field("files", at: \.files)
                .description(
                    "One result for each file of the patch. action is added, modified, deleted or moved. path is the "
                        + "path of the file, relative to the session folder, and movedTo is the new path of a moved "
                        + "file. applied is the number of edits. A file that the patch wrote also has bytesWritten "
                        + "and hash.")
        }
        .description("The result of patchFiles: the result of tools.files.patch.")
    }

    /// The `AddFolderPayload` type.
    ///
    /// - Returns: The type.
    static func addFolderPayloadType() -> SchemaType {
        Type(FilesGraphAddFolderPayload.self, as: "AddFolderPayload") {
            Field("path", at: \.path).description("The path of the folder, relative to the session folder.")
            Field("created", at: \.created).description("Whether this call made the folder; false when it was there.")
        }
        .description("The result of addFolder: the result of tools.files.makeDirectory.")
    }

    /// The `RemoveFolderPayload` type.
    ///
    /// - Returns: The type.
    static func removeFolderPayloadType() -> SchemaType {
        Type(FilesGraphRemoveFolderPayload.self, as: "RemoveFolderPayload") {
            Field("id", at: \.id).description("The id of the removed folder: its path.")
            Field("path", at: \.path).description("The path of the folder, relative to the session folder.")
            Field("removed", at: \.removed).description("Whether this call removed the folder.")
            Field("filesRemoved", at: \.filesRemoved)
                .description("The number of regular files that the remove deleted.")
        }
        .description("The result of removeFolder: the id, and the result of tools.files.removeDirectory.")
    }

    /// The text that ends the description of each mutation: the refusals
    /// that each mutation can give.
    private static let refusals =
        " FILE_READ_ONLY for a read-only session, PATH_REFUSED "
        + "for a path outside the session, PATH_DENIED for a path that the host denies, and INVALID_FILE with the "
        + "correction of the verb."

    /// The mutations.
    ///
    /// - Returns: The fields of the `Mutation` type.
    static func mutationFields() -> [SchemaField] {
        [
            Field("addFile", at: FilesGraphResolver.addFile) {
                Argument("input", at: \.input).description("The file and its content.")
            }
            .description(
                "Makes a file with its full content, as tools.files.write does. Gives the file, or FILE_EXISTS "
                    + "when something is at the path: updateFile changes a file that is there." + refusals),
            Field("updateFile", at: FilesGraphResolver.updateFile) {
                Argument("input", at: \.input).description("The file, and its full content or the edits.")
            }
            .description(
                "Changes a file, as tools.files.edit does. With content, it replaces the whole file. With find and "
                    + "replace, it edits the file. Gives the file, NOT_FOUND when nothing "
                    + "is at the path, or INVALID_FILE when the call gives the two, gives none of them, or gives an "
                    + "edit that did not apply. FILE_EDIT_NEEDS_READ when you cannot read the file and the call does "
                    + "not give only the content." + refusals),
            Field("removeFile", at: FilesGraphResolver.removeFile) {
                Argument("input", at: \.input).description("The file.")
            }
            .description(
                "Deletes a file, as tools.files.delete does. Gives its id and its path, or NOT_FOUND when nothing "
                    + "is at the path." + refusals),
            Field("patchFiles", at: FilesGraphResolver.patchFiles) {
                Argument("input", at: \.input).description("The patch envelope.")
            }
            .description(
                "Applies a patch envelope that can change more than one file, as tools.files.patch does. Gives "
                    + "the result of each file, or INVALID_FILE when the patch did not apply. When a write fails, the "
                    + "patch undoes its other writes. The correction gives the location of each file that the failed "
                    + "write could not remove or put back. If the undo also fails, the correction says so. "
                    + "FILE_EDIT_NEEDS_READ when the patch updates a file that you cannot read."
                    + refusals),
            Field("addFolder", at: FilesGraphResolver.addFolder) {
                Argument("input", at: \.input).description("The folder.")
            }
            .description("Makes a folder, as tools.files.makeDirectory does." + refusals),
            Field("removeFolder", at: FilesGraphResolver.removeFolder) {
                Argument("input", at: \.input).description("The folder.")
            }
            .description(
                "Removes a folder, as tools.files.removeDirectory does. Gives its id and its path, or NOT_FOUND when "
                    + "nothing is at the path." + refusals),
            Field("trashFile", at: FilesGraphResolver.trashFile) {
                Argument("input", at: \.input).description("The file or the folder.")
            }
            .description(
                "Moves a file or a folder to the macOS Trash, as trash file of tools.files does; Finder puts it back. "
                    + "Gives the item as it was before the move, or NOT_FOUND when nothing is at the path."
                    + refusals),
        ]
    }
}
