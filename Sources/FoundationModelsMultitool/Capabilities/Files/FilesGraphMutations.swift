// The mutations of the `files` GraphQL endpoint (D251 (i)): each mutation
// does the work of a write verb of `tools.files`, over the same
// `FileContext`.
//
// A mutation calls its verb, so the `PathGuard`, the size cap, the refusals
// and the change journal are the code of the verb. The verb gives a refusal
// in band, as a `correction`; the mutation gives it as `INVALID_FILE`. Before
// the verb runs, the mutation refuses an external client
// (`EXTERNAL_CLIENT_READ_ONLY`) and a read-only session (`FILE_READ_ONLY`),
// and it sends the path through the guard, so a path outside the session
// gives `PATH_REFUSED`, the same code as the queries. The change feed runs the
// mutations one after the other and reads the tree again after each one, so
// each mutation gives one change, which is in the feed when the response
// comes. The checks of a mutation run in that same line, so no other mutation
// can make or remove the file between the check and the write. Another writer,
// for example a verb of the model or an editor, does not use that line: the
// write of `addFile` is exclusive, so the file system refuses to replace a file
// that such a writer makes after the check.
//
// The names come from the catalog contract (TestudoApp D250, D251): a verb
// that does the work of a catalog operation of the `file` noun gives the
// field the name of the contract, and each other verb gives the field its own
// name. `addFile` does the work of `write` for a path that has no file,
// `updateFile` does the work of `write` and of `edit` for a path that has a
// file, and `removeFile` does the work of `delete`. The fields of each input
// are the parameters of the verb.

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

/// The `AddFileInput` input object: the parameters of the `write` verb.
struct FilesGraphAddFileInput: Codable, Sendable {
    /// The path of the file to make.
    let path: String

    /// The full content of the new file.
    let content: String
}

/// The `UpdateFileInput` input object: the parameters of the `write` verb and
/// of the `edit` verb. A call gives the content or the edits, and not the two.
struct FilesGraphUpdateFileInput: Codable, Sendable {
    /// The path of the file to change.
    let path: String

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

    /// Whether the call gives a parameter of the `edit` verb other than the
    /// path.
    var hasEdits: Bool {
        find != nil || replace != nil || replacesAll != nil || occurrence != nil
    }
}

/// The `RemoveFileInput` input object: the parameters of the `delete` verb.
struct FilesGraphRemoveFileInput: Codable, Sendable {
    /// The path of the file to delete.
    let path: String

    /// Whether the path can be an empty folder, or `nil` for a file only.
    let directory: Bool?
}

/// The `PatchFilesInput` input object: the parameter of the `patch` verb.
struct FilesGraphPatchFilesInput: Codable, Sendable {
    /// The full patch envelope.
    let patch: String
}

/// The `MakeDirectoryInput` input object: the parameters of the
/// `makeDirectory` verb.
struct FilesGraphMakeDirectoryInput: Codable, Sendable {
    /// The path of the folder to make.
    let path: String

    /// Whether each absent parent folder is made too, or `nil` for yes.
    let parents: Bool?
}

/// The `RemoveDirectoryInput` input object: the parameters of the
/// `removeDirectory` verb.
struct FilesGraphRemoveDirectoryInput: Codable, Sendable {
    /// The path of the folder to remove.
    let path: String

    /// Whether a folder that is not empty is removed with all it holds, or
    /// `nil` for an empty folder only.
    let recursive: Bool?
}

// MARK: - The payloads

/// The `RemoveFilePayload` object: the id of the removed file, and the item
/// at its path after the remove.
///
/// A file has no layer, so the payload has no `layer`, and `file` is always
/// `nil` after a remove: no lower layer exists that can show a file at the
/// path.
struct FilesGraphRemoveFilePayload: Codable, Sendable {
    /// The id of the removed file: its path.
    let id: ToolkitID

    /// The item at the path after the remove. Always `nil`, because a file
    /// has no lower layer.
    let file: FilesGraphFile?
}

/// The `PatchFilesPayload` object: the result of the `patch` verb.
struct FilesGraphPatchFilesPayload: Codable, Sendable {
    /// The status of the whole patch: `applied`.
    let status: String

    /// One result for each file of the patch, with its path, its action, and
    /// whether it applied.
    let files: [Map]
}

/// The `MakeDirectoryPayload` object: the result of the `makeDirectory` verb.
struct FilesGraphMakeDirectoryPayload: Codable, Sendable {
    /// The path of the folder, relative to the session folder.
    let path: String

    /// Whether this call made the folder; `false` when it was there.
    let created: Bool
}

/// The `RemoveDirectoryPayload` object: the result of the `removeDirectory`
/// verb.
struct FilesGraphRemoveDirectoryPayload: Codable, Sendable {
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
    ///   ``FilesGraphError/fileExists(path:)`` for a path that has a file, a
    ///   folder or a package, and ``FilesGraphError/invalidFile(correction:)``
    ///   for a correction of the verb.
    func addFile(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphAddFileInput>
    ) async throws -> FilesGraphFile {
        let input = arguments.input
        return try await write(in: context) {
            let url = try guardedURL(of: input.path)
            if let existing = try item(at: url) {
                throw FilesGraphError.fileExists(path: existing.path)
            }
            try await writeContent(input.content, to: input.path, at: url, existingFile: .refused)
            return try writtenItem(at: url, path: input.path)
        }
    }

    /// Resolves `Mutation.updateFile`: the work of the `write` verb for the
    /// full content of a file that is there, or the work of the `edit` verb
    /// for the edits.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The file after the write.
    /// - Throws: The refusals of ``write(in:_:)``, the `NOT_FOUND` of the
    ///   toolkit for a path where there is nothing, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a call with the
    ///   content and the edits or with none of them, for a correction of the
    ///   verb, or for an edit that did not apply.
    func updateFile(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphUpdateFileInput>
    ) async throws -> FilesGraphFile {
        let input = arguments.input
        return try await write(in: context) {
            let url = try existingURL(of: input.path)
            switch (input.content, input.hasEdits) {
            case (let content?, false):
                try await writeContent(content, to: input.path, at: url, existingFile: .replaced)
            case (nil, true):
                try await applyEdits(of: input)
            case (_?, true), (nil, false):
                throw FilesGraphError.invalidFile(correction: Self.contentOrEditsCorrection)
            }
            return try writtenItem(at: url, path: input.path)
        }
    }

    /// The correction of an `updateFile` call that gives the content and the
    /// edits, or none of them.
    private static let contentOrEditsCorrection =
        "Give `content` to replace the whole file, or `find` and `replace` to edit it. Give one of the two, and not "
        + "the two together."

    /// Writes the full content of a file with the work of the `write` verb.
    ///
    /// - Parameters:
    ///   - content: The full content.
    ///   - path: The path of the call.
    ///   - url: The location that the guard gave for the path, for the error.
    ///   - existingFile: What to do when something is at the path.
    /// - Throws: ``FilesGraphError/fileExists(path:)`` when something is at
    ///   the path and the rule refuses it, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a correction of the
    ///   verb.
    func writeContent(
        _ content: String, to path: String, at url: URL, existingFile: AtomicWriter.ExistingFileRule
    ) async throws {
        let result: WriteResult
        do {
            result = try await Write(context: context)
                .write(WriteArguments(path: path, content: content), existingFile: existingFile)
        } catch is AtomicWriter.DestinationExistsError {
            throw FilesGraphError.fileExists(path: clientPath(of: url))
        }
        try Self.require(no: result.correction)
    }

    /// Edits a file with the `edit` verb.
    ///
    /// - Parameter input: The input of the call, with the edits.
    /// - Throws: ``FilesGraphError/invalidFile(correction:)`` for a correction
    ///   of the verb or an edit that did not apply.
    private func applyEdits(of input: FilesGraphUpdateFileInput) async throws {
        let result = try await Edit(context: context)
            .call(
                arguments: EditArguments(
                    path: input.path, find: input.find, replace: input.replace, replacesAll: input.replacesAll,
                    occurrence: input.occurrence))
        try Self.require(no: result.correction)
        try Self.requireApplied(status: result.status, outcomes: result.outcomes)
    }

    /// Resolves `Mutation.removeFile`: the work of the `delete` verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The id of the file, and the item at its path after the
    ///   remove, which is always `nil` because a file has no lower layer.
    /// - Throws: The refusals of ``write(in:_:)``, the `NOT_FOUND` of the
    ///   toolkit for a path where there is nothing, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a correction of the
    ///   verb.
    func removeFile(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphRemoveFileInput>
    ) async throws -> FilesGraphRemoveFilePayload {
        let input = arguments.input
        return try await write(in: context) {
            let url = try removableURL(of: input.path)
            let result = try await Delete(context: self.context)
                .call(arguments: DeleteArguments(path: input.path, directory: input.directory))
            try Self.require(no: result.correction)
            return FilesGraphRemoveFilePayload(id: ToolkitID(clientPath(of: url)), file: try item(at: url))
        }
    }

    /// Resolves `Mutation.patchFiles`: the work of the `patch` verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The status and the result of each file of the patch.
    /// - Throws: The refusals of ``write(in:_:)``, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a correction of the
    ///   verb or a patch that did not apply.
    func patchFiles(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphPatchFilesInput>
    ) async throws -> FilesGraphPatchFilesPayload {
        let patch = arguments.input.patch
        return try await write(in: context) {
            let result = try await Patch(context: self.context).call(arguments: PatchArguments(patch: patch))
            try Self.require(no: result.correction)
            try Self.requireApplied(status: result.status, outcomes: result.outcome.map { [$0] } ?? [])
            let files = try result.files.map { text in try JSONDecoder().decode(Map.self, from: Data(text.utf8)) }
            return FilesGraphPatchFilesPayload(status: result.status, files: files)
        }
    }

    /// Resolves `Mutation.makeDirectory`: the work of the `makeDirectory`
    /// verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The path of the folder, and whether this call made it.
    /// - Throws: The refusals of ``write(in:_:)``, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a correction of the
    ///   verb.
    func makeDirectory(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphMakeDirectoryInput>
    ) async throws -> FilesGraphMakeDirectoryPayload {
        let input = arguments.input
        return try await write(in: context) {
            let url = try guardedURL(of: input.path)
            let result = try await MakeDirectory(context: self.context)
                .call(arguments: MakeDirectoryArguments(path: input.path, parents: input.parents))
            try Self.require(no: result.correction)
            return FilesGraphMakeDirectoryPayload(path: clientPath(of: url), created: result.created)
        }
    }

    /// Resolves `Mutation.removeDirectory`: the work of the `removeDirectory`
    /// verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The path of the folder, whether this call removed it, and
    ///   the number of files that the remove deleted.
    /// - Throws: The refusals of ``write(in:_:)``, and
    ///   ``FilesGraphError/invalidFile(correction:)`` for a correction of the
    ///   verb.
    func removeDirectory(
        context: FilesGraphContext, arguments: FilesGraphMutationArguments<FilesGraphRemoveDirectoryInput>
    ) async throws -> FilesGraphRemoveDirectoryPayload {
        let input = arguments.input
        return try await write(in: context) {
            let url = try guardedURL(of: input.path)
            let result = try await RemoveDirectory(context: self.context)
                .call(arguments: RemoveDirectoryArguments(path: input.path, recursive: input.recursive))
            try Self.require(no: result.correction)
            return FilesGraphRemoveDirectoryPayload(
                path: clientPath(of: url), removed: result.removed, filesRemoved: result.filesRemoved)
        }
    }

    // MARK: The rules of each mutation

    /// Runs the work of one mutation: it refuses an external client and a
    /// read-only session, then runs the work in the change feed, which
    /// records the change before the response comes.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - work: The work of the mutation.
    /// - Returns: The result of the work.
    /// - Throws: The `EXTERNAL_CLIENT_READ_ONLY` of the toolkit for an
    ///   external client, ``FilesGraphError/readOnly`` for a read-only
    ///   session, and the error of the work.
    private func write<Output: Sendable>(
        in context: FilesGraphContext, _ work: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        guard context.viewer?.trust != .external else {
            throw GraphQLToolkitError.externalClientReadOnly
        }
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
            throw GraphQLToolkitError.notFound(kind: Self.itemKind, id: path)
        }
        return url
    }

    /// The location that a remove works on: the link itself for a symlink,
    /// as the `delete` verb removes it, else the location that the guard
    /// gives, where something must be.
    ///
    /// - Parameter path: The path of the call.
    /// - Returns: The absolute location.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, and the `NOT_FOUND` of the toolkit when nothing is at
    ///   the path.
    private func removableURL(of path: String) throws -> URL {
        switch self.context.pathGuard.validateSymlinkLocation(path) {
        case .success(let link):
            return link
        case .failure(let violation):
            throw FilesGraphError.pathRefused(reason: violation.correctiveMessage)
        case nil:
            return try existingURL(of: path)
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
            throw GraphQLToolkitError.notFound(kind: Self.itemKind, id: path)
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
            InputField("path", at: \.path).description(pathDescription)
            InputField("content", at: \.content).description("The full content of the new file.")
        }
        .description("The file to make, and its content: the parameters of tools.files.write.")
    }

    /// The `UpdateFileInput` input object.
    ///
    /// - Returns: The input object.
    static func updateFileInput() -> SchemaType {
        Input(FilesGraphUpdateFileInput.self, as: "UpdateFileInput") {
            InputField("path", at: \.path).description(pathDescription)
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
            "The file to change, and its full content or the edits: the parameters of tools.files.write or of "
                + "tools.files.edit.")
    }

    /// The `RemoveFileInput` input object.
    ///
    /// - Returns: The input object.
    static func removeFileInput() -> SchemaType {
        Input(FilesGraphRemoveFileInput.self, as: "RemoveFileInput") {
            InputField("path", at: \.path).description(pathDescription)
            InputField("directory", at: \.directory)
                .description("Whether the path can be an empty folder, which is then deleted. None: a file only.")
        }
        .description("The file to delete: the parameters of tools.files.delete.")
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

    /// The `MakeDirectoryInput` input object.
    ///
    /// - Returns: The input object.
    static func makeDirectoryInput() -> SchemaType {
        Input(FilesGraphMakeDirectoryInput.self, as: "MakeDirectoryInput") {
            InputField("path", at: \.path).description(pathDescription)
            InputField("parents", at: \.parents)
                .description("Whether each absent parent folder is made too. None: they are made.")
        }
        .description("The folder to make: the parameters of tools.files.makeDirectory.")
    }

    /// The `RemoveDirectoryInput` input object.
    ///
    /// - Returns: The input object.
    static func removeDirectoryInput() -> SchemaType {
        Input(FilesGraphRemoveDirectoryInput.self, as: "RemoveDirectoryInput") {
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
            Field("file", at: \.file)
                .description(
                    "The item at the path after the remove. Always null: a file has no layer, so no lower layer "
                        + "can show a file at the path.")
        }
        .description("The result of removeFile. A file has no layer, so the payload has no layer.")
    }

    /// The `PatchFilesPayload` type.
    ///
    /// - Returns: The type.
    static func patchFilesPayloadType() -> SchemaType {
        Type(FilesGraphPatchFilesPayload.self, as: "PatchFilesPayload") {
            Field("status", at: \.status).description("The status of the whole patch: applied.")
            Field("files", at: \.files)
                .description(
                    "One result for each file of the patch: path, action and applied, with movedTo for a moved "
                        + "file and bytesWritten and hash for a written file.")
        }
        .description("The result of patchFiles: the result of tools.files.patch.")
    }

    /// The `MakeDirectoryPayload` type.
    ///
    /// - Returns: The type.
    static func makeDirectoryPayloadType() -> SchemaType {
        Type(FilesGraphMakeDirectoryPayload.self, as: "MakeDirectoryPayload") {
            Field("path", at: \.path).description("The path of the folder, relative to the session folder.")
            Field("created", at: \.created).description("Whether this call made the folder; false when it was there.")
        }
        .description("The result of makeDirectory: the result of tools.files.makeDirectory.")
    }

    /// The `RemoveDirectoryPayload` type.
    ///
    /// - Returns: The type.
    static func removeDirectoryPayloadType() -> SchemaType {
        Type(FilesGraphRemoveDirectoryPayload.self, as: "RemoveDirectoryPayload") {
            Field("path", at: \.path).description("The path of the folder, relative to the session folder.")
            Field("removed", at: \.removed).description("Whether this call removed the folder.")
            Field("filesRemoved", at: \.filesRemoved)
                .description("The number of regular files that the remove deleted.")
        }
        .description("The result of removeDirectory: the result of tools.files.removeDirectory.")
    }

    /// The text that ends the description of each mutation: the refusals
    /// that each mutation can give.
    private static let refusals =
        " EXTERNAL_CLIENT_READ_ONLY for an external client, FILE_READ_ONLY for a read-only session, PATH_REFUSED "
        + "for a path outside the session, and INVALID_FILE with the correction of the verb."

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
                "Changes a file. With content, it replaces the whole file, as tools.files.write does. With find and "
                    + "replace, it edits the file, as tools.files.edit does. Gives the file, NOT_FOUND when nothing "
                    + "is at the path, or INVALID_FILE when the call gives the two, gives none of them, or gives an "
                    + "edit that did not apply." + refusals),
            Field("removeFile", at: FilesGraphResolver.removeFile) {
                Argument("input", at: \.input).description("The file.")
            }
            .description(
                "Deletes a file, as tools.files.delete does. Gives its id, or NOT_FOUND when nothing is at the "
                    + "path. A file has no layer, so the payload has no layer, and its file is always null "
                    + "after a remove, because no lower layer exists." + refusals),
            Field("patchFiles", at: FilesGraphResolver.patchFiles) {
                Argument("input", at: \.input).description("The patch envelope.")
            }
            .description(
                "Applies a patch envelope that can change more than one file, as tools.files.patch does. Gives "
                    + "the result of each file, or INVALID_FILE when the patch did not apply." + refusals),
            Field("makeDirectory", at: FilesGraphResolver.makeDirectory) {
                Argument("input", at: \.input).description("The folder.")
            }
            .description("Makes a folder, as tools.files.makeDirectory does." + refusals),
            Field("removeDirectory", at: FilesGraphResolver.removeDirectory) {
                Argument("input", at: \.input).description("The folder.")
            }
            .description("Removes a folder, as tools.files.removeDirectory does." + refusals),
        ]
    }
}
