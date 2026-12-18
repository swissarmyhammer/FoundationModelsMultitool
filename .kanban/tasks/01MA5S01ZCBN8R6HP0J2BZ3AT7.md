---
depends_on:
- 01MA5S00Q8GFX46JKVSC5TNY9Z
position_column: todo
position_ordinal: 8f80
title: 'No nil with meaning: cross-cutting patterns (N56-N58)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

Default for the conflicts: enums that encode to null/absent, so the published GraphQL schema and JSON Schema do not change. If `@Generable` cannot hold the enum, keep the `@Generable` wire type and convert at the edge.

The scope is runtime structures only. Configuration types and raw `@Generable` input that is resolved at the boundary are left out. Each item: where it is, what `nil` means, the enum that replaces it, and where the value is resolved. There are 58 items, covering about 290 fields; sections N56-N58 are the bulk patterns. Line numbers are as of commit 4baf06a0.

### Conflicts for the user to decide before the fix
- GraphQL nullable OUTPUT fields (N26, N38, N48, N57) are a published schema contract. The enum must still encode to `null`, or the user changes the schema.
- JSON Schema bounds (N50) follow JSON Schema, where a missing bound means unbounded.
- `@Generable` result types (N56): it is not yet checked whether they can hold an enum with associated values.

## Items (from ^4zxajyy, verbatim)

- [ ] **N56.** The `correction: String?` result shape, in 21+ types: Snapshots Take/Rollback; Web Fetch, Search, WebToolSearchOperation; MCPServersGraphTypes.swift:476; Files Grep, MakeDirectory, RemoveDirectory, Write, Patch, Read, FilesToolText:246, Glob, Delete, FilesToolOperations:172/494, List, Edit; Environment Variables, Now; Git Blame, Log, Diff, Commit, Branches, Changes. Also Patch.swift:76/82, Commit.swift:165 and the `CorrectiveEncodable` projections (:45, :48).
  - `nil` means success, and the success fields are filled with placeholder values when there is a correction.
  - Enum: `VerbOutcome<Success> { case success(Success); case corrective(String) }`, encoded through `CorrectiveEncodable`.
  - Conflict: `@Generable` compatibility.
- [ ] **N57.** Paging results, 39 fields: `nextCursor`/`nextOffset`/`nextStartLine` (`nil` = the last page) and `total` (`nil` = not counted). For example GlobEngine.swift:43; FilesGraphCatalog.swift:27/34/78/85; GitGraphPage.swift:30/35; Blame.swift:162; Log.swift:173/181; MCPServersPages.swift:17/25; SessionsGraphSearch.swift:226/242; SessionsGraphTranscript.swift:114/121; UnifiedSearchHits.swift:95/98; SessionsGraphExternal.swift:314/326 (always `nil`); SessionQuerySearcher.swift:192/210.
  - Enums: `NextPage { case end; case cursor(String) }` and `Total { case uncounted; case count(Int) }`.
  - The schema conflict applies.
- [ ] **N58.** Raw input passed straight into the work, about 90 fields:
  - `GrepEngine.run` resolves `type`/`glob`/`outputMode` inside the engine (GrepEngine.swift:359-390).
  - The git args `ref` (`nil` = HEAD), `path`, `limit` and `startLine` are read with `??` in the verb bodies (Blame.swift:363; Log.swift:267; Commit.swift:211).
  - The files GraphQL `path` (`nil` = the session folder) and `respectGitIgnore` (`nil` = yes) (FilesGraphSearch.swift:21-62; FilesGraphCatalog.swift:104-116; FilesGraphMutations.swift:59-116).
  - Environment `timeZone` (Now.swift:37; EnvironmentGraphSchema.swift:21).
  - Fix: Each verb builds a `Resolved…` struct at its top, with an enum for each meaning, as `Glob.swift:119 private struct Resolved` already does.

### Function parameters and returns whose `nil` has a meaning (not stored; fix with the type they feed)
- [ ] `GrepEngine.run(… outputMode: = nil)`.