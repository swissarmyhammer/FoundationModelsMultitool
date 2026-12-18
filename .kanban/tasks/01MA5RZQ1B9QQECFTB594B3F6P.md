---
depends_on:
- 01MA5RZNTXV503XVEKDGNYVAZP
position_column: todo
position_ordinal: '8680'
title: 'Files: GraphQL and ops share read, guard, search and list (D6-D9)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

## Items (from ^4zxajyy, verbatim)

- [ ] **D6. Files: one file is read two ways (`read file` vs GraphQL `File.text`).**
  - Op: `ReadFile.execute` (Files/FilesToolOperations.swift:258-267) runs `LineRange.repair` → `Read.call` (Read.swift:213-236). That is `windowViolation`, then `pathGuard.validate(path, for: .read)` (a regular-file check), then `PathCorrective.readData`, then a UTF-8 decode. It gives numbered lines, a `hash` and a window `note`.
  - GraphQL: `Query.file` (FilesGraphSchema.swift:209-211) uses `guardedURL` with no `.read` target check. `File.text` (FilesGraphCatalog.swift:332-351) then does its own `Data(contentsOf:)` and UTF-8 decode, and calls `Read.windowText`.
  - Differences:
    - GraphQL has no regular-file check and no `windowViolation`, although the doc at Read.swift:257-266 says it has.
    - A binary file gives a correction in the op and `null` in GraphQL.
    - A read error is a correction in the op and `UNREADABLE_FILE` in GraphQL.
    - A window past the end gives a note in the op and an empty string in GraphQL.
    - GraphQL gives no hash.
  - Fix: Split the guard, read and decode steps out of `Read.call` into one function (for example `Read.content(at:) -> Result<(content, hash), PathViolation>`), and have `File.text` call it and `windowViolation`. Pick one answer for a binary file, and use it on both routes.
- [ ] **D7. Files: each GraphQL mutation runs a second path guard in front of the verb's own guard.**
  - Op side: each verb guards its own path. `Write.swift:159` uses `validate(path, for: .write)`. Edit, Delete, RemoveDirectory, MakeDirectory and `Patch.apply` use `context.pathGuard`. `TrashFile.execute` (FilesToolOperations.swift:459-473) also runs its own `validatePath` and `isDirectory`.
  - GraphQL side (FilesGraphMutations.swift) runs `guardedURL` (`absentFolders: .accepted`), `existingURL` (460-467) or `removableURL` (477-487) first:
    - `addFile` 185-197, `updateFile` 214-233, `addFolder` 377-389, `removeItem` 425-436.
    - `trashFile` 294-309 guards three times.
    - `applyPatch` 335-351 parses the patch a second time and guards each path (340-342) before `Patch.apply` parses and guards again.
    - `addFile` checks for an existing item twice: `item(at:)`, then `AtomicWriter.DestinationExistsError`.
  - Differences:
    - GraphQL throws `PATH_REFUSED`/`NOT_FOUND` before the verb runs; the op returns the verb's correction.
    - The two guards run with different `absentFolders` and target rules, so they can disagree.
  - Fix: The verbs hand back their typed `PathViolation` (in the result, or as a `Result`). The resolvers map it to `PATH_REFUSED`/`NOT_FOUND`, and the pre-guards and the second patch parse are deleted.
- [ ] **D8. Files: search by name and by text is written twice (`search files` vs `Query.glob` / `Query.grep`).**
  - Op: FilesToolOperations.swift:73-141. `searchByName` (123-141) refuses `type`/`contextLines`/`outputMode` without a pattern, runs `Glob.checkPage`, then pages. `textHits` (96-113) refuses `respectGitIgnore:false`, builds `GrepArguments` (with `caseInsensitive = !caseSensitive`), then pages.
  - GraphQL: FilesGraphSearch.swift:78-88 (`glob`) and 98-110 (`grep`) each run `guardSearchPath` and build their own arguments. `Query.search` (FilesGraphCatalog.swift:283-301) already calls `SearchFiles.textHits`, so GraphQL has two text searches.
  - Differences:
    - GraphQL `grep` does not page, takes `caseInsensitive` directly, and has no `respectGitIgnore` refusal.
    - A path outside the session gives `PATH_REFUSED` in GraphQL and the verb's correction in the op.
    - The op's corrections use the operation names (`withOwnNames`); GraphQL keeps the verb names.
  - Fix: Delete GraphQL `grep`, because `search` already calls `SearchFiles.textHits`. Split a by-name function out of `searchByName`, and have both the op and GraphQL `glob` call it.
- [ ] **D9. Files: "the items of one folder" has two meanings (`list files` vs `Query.files`).**
  - Op: FilesToolOperations.swift:411-418 → `List.call` (List.swift). It reads with `readDirectory`, filters by the host exclude patterns only, and puts `/` after a folder name.
  - GraphQL: FilesGraphCatalog.swift:265-268 → `listedFolder` (FilesGraphSchema.swift:185-200, which runs `List.readDirectory` for validation only) → `FilesGraphTreePage.read` (FilesGraphTreePage.swift:58-70) over `FilesGraphLevels`/`FilesTreeWalk`, with `FilesGraphTree.items` (378-450) as a fallback.
  - Differences: GraphQL applies the git ignore rules and the index, hides hidden files, shows a package as a leaf, and gives kind, size and date. The op lists every name. Paging also differs: limit/cursor in the op, first/after/filter/under in GraphQL.
  - Fix: The GraphQL level reader is the one meaning; it matches the ignore rules of the search verbs. `ListFiles.execute` calls the one-level read and renders `name` or `name/`. Delete `List.call`'s own listing.