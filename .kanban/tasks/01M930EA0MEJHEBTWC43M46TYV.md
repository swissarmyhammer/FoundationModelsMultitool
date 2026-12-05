---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m932904w3yqm5t5ezkwyqevw
  text: 'Research: SnapshotsGraph and MCPServersGraph are the templates (Graphiti schema, ChangeLog of Extras, IDChange for the rule 9 event). The ACPAgent tunnel already checks the folder of an external viewer for a sessionFolder endpoint (GraphQLTunnel.requireVisibleFolder), so FilesGraph does not check the viewer again. The tree is the walk of FolderFiles (libgit2, git ignore rules, no hidden path) plus the host exclude patterns; packages collapse to one leaf as in the FolderListing of Testudo. The diffs are the work tree against HEAD with libgit2 in the process, rendered with GitPatch.'
  timestamp: 2026-12-05T12:18:47.068611+00:00
- actor: claude-code
  id: 01m93290a4b0c39pkab5dpcj48
  text: 'Discoveries: (1) GraphQL Int stops at 2^31 - 1. A file larger than 2 GiB gave no size, so File.size is a Float (exact up to 2^53). (2) TemporaryGitRepository removes its folder at release: a test must keep the repository until its end, else the root is gone and the PathGuard refuses each path. (3) A closure with typed throws inside compactMap crashed swift-frontend 6.4.2; an untyped closure works. (4) The FSEvents stream starts only at the first cursor or changes call, because the system limits the count of streams.'
  timestamp: 2026-12-05T12:18:47.236349+00:00
- actor: claude-code
  id: 01m93290h14y4xajk55s48c568
  text: |-
    ### implement — changed
    - evidence: swift test --filter 'FilesGraph|MultiToolGraphQLEndpointsTests|FilesCapabilityTests': 52 tests in 5 suites passed. Files: Sources/.../Files/FilesGraph.swift, FilesGraphSchema.swift, FilesGraphTree.swift, FilesGraphDiffs.swift, FilesGraphChanges.swift, FolderTreeWatch.swift, FilesCapability.swift; Tests/.../FilesGraphTests.swift, FilesGraphDiffsTests.swift, FilesGraphChangesTests.swift, Goldens/files.graphql
    - next: review
  timestamp: 2026-12-05T12:18:47.457687+00:00
position_column: doing
position_ordinal: '80'
title: 'MT-11: the files GraphQL endpoint (FilesGraph)'
---
From the TestudoApp coordinator (MT-11 of TestudoApp features/packages/foundationmodels-multitool.md; D82 (a), D83 (c), D115). Testudo roadmap Step 3: the Files view and the File inspector of Testudo must read the files of the session folder through the agent, over the GraphQL tunnel, and not from the disk in the app. Testudo task ^fb8n1bd (FileLibrary) uses this schema.

## What to do

- Add `FilesGraph` next to `FilesCapability`. It conforms to `GraphQLEndpoint`: name `files`, version 1, scope `sessionFolder`.
- Use the root set of the session and the `PathGuard` of `FilesCapability` (the same `FileContext`), so a client sees the same files that the model of the session can see, and no more.
- Read-only: queries and a subscription, no mutation (D83).
- Queries: the file tree (relative path and kind: file, folder or package; a package is one leaf), the text and the size of one file, the diffs of the work tree against HEAD (libgit2 in the process, no git child process), and the root query `cursor`.
- Subscription: `changes(after:)` with the D115 conventions (EXTRAS-9 rule 9): `cursor`, `at`, `added`, `changed`, `removed`, `RESYNC_REQUIRED` when a change after the cursor is lost.
- The name rewrite engine gets the alias tables of the endpoint (D86).
- `FilesCapability.graphQLEndpoints` gives the endpoint, so `runCode` (`MultiTool`) gives it in its `graphQLEndpoints`.
- The host (the ACPAgent tunnel) checks the folder of an external viewer (EXTRAS-9 rule 4).

## Acceptance

- [x] The conformance test of the Extras test kit passes with no exception.
- [x] The schema matches a golden file.
- [x] Unit tests: the tree, a package is one leaf, the text and size of a file, a binary file, a path outside the root, the diffs, the changes after a cursor, `runCode` gives the endpoint.
- [x] The related swift test filters pass.