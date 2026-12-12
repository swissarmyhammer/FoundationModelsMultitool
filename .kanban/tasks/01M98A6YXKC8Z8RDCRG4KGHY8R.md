---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n25k46ahz8rpzmbagm2k3y
  text: 'Closed by the sweep (2026-12-12), OBSOLETE: Query.files(path, first, after) gives a FilePage (Goldens/files.graphql:490; FilesGraphGroupTests "files gives one level of the tree"); the conformance check runs through GraphQLCatalogGroupConformance. The stale `list` row (FileNames.swift:40,48) moved to card 7pwgsht. Open question for the user: does GraphQL need an anchor on `File` for updateFile.find? tools.files.read gives anchors today.'
  timestamp: 2026-12-12T12:03:15.206311+00:00
position_column: done
position_ordinal: fffffffffffb80
title: 'The files verbs and the files endpoint: list files has no field, and the differences'
---
## Why
- Order of the user (2026-12-07), "All verbs, also work": each operation of a tool has a query or a mutation in the GraphQL endpoint of the same package. It has the same parameter names, the same aliases and the same result. A mutation refuses a viewer with the trust `external`. Contract: TestudoApp origin/main f06aadeb, `features/catalog-contract.md`, rule 5 and the paragraph after the first one.
- Source: the audit of 2026-12-07 on Multitool 80cbc5be. Each row below is verified on origin/main 4dca9278. Paths are below `Sources/FoundationModelsMultitool/Capabilities/Files/`.
- For each difference, the card names the two sides. The main session decides which side changes, unless the contract decides it.

## Missing
- `list files`. `FileNames.swift:61-64` states `field: nil` for `list`. Tool: `List.swift:20`, `:139`, with `path`; it gives the entries of one folder. Nearest field: `Query.files(path:)` (`FilesGraphSchema.swift:463`), which gives the whole tree below the folder, with no hidden and no ignored files. That is not the same work. A query with the parameter and the result of the verb is necessary. It is a list: the page form of the endpoint pages card.

## Different
- `write file`. Tool: `Write.swift:33`, `:269`; it replaces a file that is there. Endpoint: `addFile` (`FilesGraphMutations.swift:653`) gives `FILE_EXISTS` for a path that has a file (`FilesGraph.swift:42`); the replace is `updateFile` with `content`. Card 01M95X0V593TCRXEVGV7H6MFV4 (done) made this on purpose. Results: tool `path`, `bytesWritten`, `hash`, `taggedContent`; field `File`. The main session decides.
- `read file`. Tool: `Read.swift:32`, `:419`; it gives `hash` (`:98`), `lines` with hashline anchors, and `note`. Endpoint: `Query.file(path:offset:limit:)` (`FilesGraphSchema.swift:482`) gives `File { id path name kind size text }`, with no hash and no anchors. But `updateFile.find` accepts an anchor "from a read" (`FilesGraphMutations.swift:523`), so a client cannot get an anchor from the endpoint. `format` is only in the tool (stated in the test). The main session decides.
- `edit file`. Tool: `Edit.swift:39`, `:543`; it gives `status`, `applied`, `outcomes`, `skipped`, `note`, `bytesWritten`, `encoding`, `lineEndings`, `hash`, `taggedContent`. Endpoint: `updateFile` (`FilesGraphMutations.swift:659`) gives `File` only; an edit that did not apply is `INVALID_FILE`. The main session decides.
- `delete file`. Tool: `Delete.swift:22`, `:224`; it gives `path`, `deleted`. Endpoint: `removeFile` (`FilesGraphMutations.swift:667`) gives `id`, `path`, `file`; an absent path is `NOT_FOUND`. The main session decides.
- The conformance test `Tests/FoundationModelsMultitoolTests/FilesConformanceTests.swift:104` does not compare `list`, `glob`, `grep`, `patch`, `makeDirectory` and `removeDirectory`. So no test finds that `list` has no field.

## Siblings that read this
- TestudoApp: `Sources/TestudoKit/Library/FileLibrary.swift:134`, `:147`, `:155` (it reads `file(path:)`).
- FoundationModelsACPAgent: `Agent/GraphQLTunnel.swift:220` publishes the endpoint.

## Work
- [ ] Send the decisions to the main session: the shape of the list field, and the four result differences. Wait for the answer.
- [ ] Add the query of `list files`, and set its field in `FileNames.swift`.
- [ ] Make each decided change on the decided side.
- [ ] Extend the conformance test to each of the 10 verbs.

## Acceptance
- [ ] Each of the 10 files verbs has a field with the same parameter names, the same aliases and the same result, or a stated exception with its reason.
- [ ] A client can get an anchor for `updateFile.find` from the endpoint, or the main session states why not.
- [ ] A test fails when a new files verb has no field.
- [ ] Each mutation refuses a viewer with the trust `external`.