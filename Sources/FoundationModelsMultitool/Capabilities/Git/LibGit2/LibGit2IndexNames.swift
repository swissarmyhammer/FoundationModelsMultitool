// `LibGit2IndexNames` — the names that the index of a repository holds in one
// folder, for the file tree that the `files` endpoint reads one level at a
// time (`FilesGraphLevels`).
//
// The full read of the tree takes each path of the index (`listedFiles()`).
// A read of one level needs only the names in one folder. The index is sorted
// by path, thus the paths of one folder are next to each other, and a binary
// search finds the first of them. The names of a folder in the folder are not
// all next to each other (`a/x`, `a-b`, `a/y` is not their order, but `a-b`
// comes before `a/x`): the search jumps over the paths of each folder that it
// finds.
//
// On a macOS volume git sets `core.ignorecase`, and libgit2 then sorts the
// index without regard to case. This type sorts its copy of the index by the
// bytes of each path, thus the order is the order of `strcmp`, and a search
// for the bytes of a folder finds only that spelling. The free rules are the
// same as in `LibGit2Status.swift`: the index owns each entry, thus this type
// copies each name before it frees the index.

import Foundation
import libgit2

/// One name that the index holds directly in a folder.
struct LibGit2IndexName: Hashable, Sendable {
    /// The name, with no `/`.
    let name: String

    /// Whether the index holds paths below the name: the name is a folder.
    /// The index can hold one name as a file and as a folder.
    let isFolder: Bool
}

/// The open index of a repository, sorted by the bytes of each path, which
/// gives the names in one folder at a time.
///
/// A class, because it owns the `git_index *` and frees it one time in
/// `deinit`. Like ``LibGit2Repository``, it is not `Sendable`: open it, use
/// it, and let it go inside one call.
final class LibGit2IndexNames {
    /// The separator of the folders of a path.
    private static let separator = UInt8(ascii: "/")

    /// The byte directly after the separator: a path that starts with a
    /// folder and this byte comes after each path in that folder.
    private static let afterSeparator = UInt8(ascii: "0")

    /// The open `git_index *`. This instance owns it.
    private let index: OpaquePointer

    /// The number of entries of the index.
    private let count: Int

    /// Keeps an open index.
    ///
    /// - Parameter index: The open index.
    private init(index: OpaquePointer) {
        self.index = index
        count = git_index_entrycount(index)
    }

    /// Frees the `git_index *` that this instance owns.
    deinit {
        git_index_free(index)
    }

    /// Opens the index of a repository, and sorts it by the bytes of each
    /// path.
    ///
    /// The sort changes only the index in the memory of this open
    /// repository. No file of the repository changes.
    ///
    /// - Parameter repository: The open repository.
    /// - Returns: The index.
    /// - Throws: ``LibGit2Error`` when the index cannot be read.
    static func read(of repository: LibGit2Repository) throws(LibGit2Error) -> LibGit2IndexNames {
        let index = try LibGit2.makeHandle { index in git_repository_index(&index, repository.handle) }
        let names = LibGit2IndexNames(index: index)
        let caps = git_index_caps(index) & ~Int32(GIT_INDEX_CAPABILITY_IGNORE_CASE.rawValue)
        try LibGit2.check(git_index_set_caps(index, caps))
        return names
    }

    /// The names that the index holds directly in a folder, in the order of
    /// the index. A name with each stage of a merge conflict is one name.
    ///
    /// - Parameter folder: The path of the folder, relative to the work
    ///   folder, with no `/` at its end; empty for the work folder.
    /// - Returns: The names, or `nil` when a name is not UTF-8 text.
    func names(in folder: String) -> [LibGit2IndexName]? {
        let base = folder.isEmpty ? [] : Array(folder.utf8) + [Self.separator]
        var names: [LibGit2IndexName] = []
        var position = lowerBound(of: base)
        while position < count, let path = path(at: position), path.starts(with: base) {
            let rest = path.dropFirst(base.count)
            let end = rest.firstIndex(of: Self.separator)
            guard let name = String(validating: rest[..<(end ?? rest.endIndex)], as: UTF8.self) else {
                return nil
            }
            let found = LibGit2IndexName(name: name, isFolder: end != nil)
            if names.last != found {
                names.append(found)
            }
            position =
                end == nil ? position + 1 : lowerBound(of: base + Array(name.utf8) + [Self.afterSeparator])
        }
        return names
    }

    /// The bytes of the path of one entry.
    ///
    /// - Parameter position: The position of the entry.
    /// - Returns: The bytes, with no terminating zero, or `nil` for an entry
    ///   with no path.
    private func path(at position: Int) -> [UInt8]? {
        git_index_get_byindex(index, position)?.pointee.path.map { path in
            Array(UnsafeRawBufferPointer(start: path, count: strlen(path)))
        }
    }

    /// The position of the first entry whose path does not come before a
    /// text, in the order of the bytes.
    ///
    /// - Parameter text: The bytes of the text.
    /// - Returns: The position, or the number of entries when each path
    ///   comes before the text.
    private func lowerBound(of text: [UInt8]) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = low + (high - low) / 2
            if let path = path(at: middle), path.lexicographicallyPrecedes(text) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}
