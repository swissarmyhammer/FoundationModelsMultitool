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
- actor: claude-code
  id: 01m95kpcz1qvg6pt71rz4q0ha4
  text: |-
    ### test — green
    - evidence: swift test (one run, no code change) — 3408 tests in 291 suites passed, 0 failed, 0 skipped. Build shows one tool message: "warning: missing creator for mutated node ... mlx-swift_Cmlx.bundle/Contents/MacOS". It comes from the SwiftPM build system for a dependency bundle, not from package source. No compiler warning in package code.
    - next: review
  timestamp: 2026-12-06T12:01:40.833124+00:00
- actor: claude-code
  id: 01m95mkzpd6f5n2j3v9rmfbp5b
  text: |-
    ### review — findings
    - evidence: review sha 4b520a59~1..4b520a59; 6 findings (6 confirmed, 7 refuted) — FilesGraphChanges.swift:83, FilesGraphDiffs.swift:202, FilesGraphSchema.swift:168, FilesGraphTree.swift:37, FilesGraphTree.swift:41, FilesGraphTree.swift:92
    - next: implement the 6 open items in the Review Findings (2026-12-06 06:02) section. The task stays in review.
  timestamp: 2026-12-06T12:17:50.285908+00:00
- actor: claude-code
  id: 01m95mmy02hzgy7cpghqseh5m8
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — earlier session, committed at 4b520a59
    - test: green — swift test, 3408 tests in 291 suites passed
    - commit: 4b520a59 (no new commit; work already committed)
    - review: findings — FilesGraphChanges.swift:83, FilesGraphDiffs.swift:202, FilesGraphSchema.swift:168, FilesGraphTree.swift:37, FilesGraphTree.swift:41, FilesGraphTree.swift:92
  timestamp: 2026-12-06T12:18:21.314273+00:00
- actor: claude-code
  id: 01m95ngtg9apjy190pggb6ryj6
  text: 'Review fixes (2026-12-06 06:02 findings). (1) dead-code-swift on `watch`, `size`, `modifiedAt`: the dead-code-swift rule says do not delete such a property. Each one has `// periphery:ignore`, with the reason on its own line above. The synthesized Equatable of FilesGraphItem reads `size` and `modifiedAt`, and the change feed uses that Equatable. The tree state holds `watch` only to keep it alive, because the release of the watch stops its FSEvents stream. (2) Diffs: workTreeSide logs the read failure (new LogMessage `diffWorkTreeReadFailed`, level error) and keeps the binary side. I did not use a throw, because one unreadable file would then fail the whole `diffs` list and each `diff(path:)`. The `diffs` and `FileDiff.diff` descriptions and the golden file now say this. (3) `file(path:)`: the new `FilesGraphResolver.kind(at:reportedAs:)` returns nil only for an absent path (new helper `FilesGraphTree.isAbsentPathError`: Cocoa no-such-file, POSIX ENOENT or ENOTDIR). It throws FILE_UNREADABLE for each other attribute failure. The same cause was also in `File.size` for a package: the enumerator had no error handler and skipped unreadable folders with no error. The new `readPackageSize` now throws FILE_UNREADABLE for this. (4) Tree item: `attributes(of:)` logs each non-absent failure (new LogMessage `fileAttributesReadFailed`, level error). The doc comment says which failures go to the log. Discovery: a path in a locked folder never reaches `file(path:)`, because the PathGuard realpath gets EACCES and gives PATH_REFUSED. Thus the unreadable-attributes test calls `kind(at:reportedAs:)` directly. Dead end: `swift format -i` with no `.swift-format` in the repository rewrote each file to 2-space indent. I reverted that and applied the edits again with no formatter. The project does not use swift format.'
  timestamp: 2026-12-06T12:33:35.241627+00:00
- actor: claude-code
  id: 01m95nh7z876afy0w2423hb7b2
  text: |-
    ### implement — changed
    - evidence: swift test --filter 'FilesGraph|MultiToolGraphQLEndpointsTests|FilesCapabilityTests|MultitoolTelemetryTests': 63 tests in 6 suites passed, 0 failed. RED before the fix: 4 new tests failed on their assertions. Files: Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphChanges.swift, FilesGraphDiffs.swift, FilesGraphSchema.swift, FilesGraphTree.swift; Sources/FoundationModelsMultitool/Diagnostics/MultitoolTelemetry.swift; Tests/FoundationModelsMultitoolTests/FilesGraphTests.swift, FilesGraphDiffsTests.swift, Goldens/files.graphql. The 6 findings are all checked.
    - next: review
  timestamp: 2026-12-06T12:33:49.032596+00:00
- actor: claude-code
  id: 01m95ntf4cm8hdrsrnc5pr7b8y
  text: |-
    ### test — green
    - evidence: `swift test` run 1 ended with no Swift Testing summary and exit 1. No failed test and no issue shows in its log. The last tests in flight were killingTheChildExternallySurfacesAsAThrownErrorAndNotASignal, the loopback tools/list test, and the loopback echo test. Those three suites, and the FilesGraph suites (39 tests), pass when run alone. The cause of the run 1 exit is not known. Run 2 of `swift test` (same code, no change; it added only an xunit output) passed: 3414 tests in 291 suites, 0 failures, 0 skipped, no warning in package code (only the build tool note "missing creator for mutated node" on the mlx bundle). No file changed by this step.
    - next: watch for a repeat of a full-suite run that ends with no summary. If it repeats, check the stdio child-kill test first.
  timestamp: 2026-12-06T12:38:51.276215+00:00
- actor: claude-code
  id: 01m95p0y7kdsakr9cjdm7t5ms7
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD (2d6592c4); 1 finding (1 confirmed, 1 refuted) — Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:118. The 6 items of the 2026-12-06 06:02 section are all checked.
    - next: implement the 1 open item in the Review Findings (2026-12-06 06:39) section. The task stays in review.
  timestamp: 2026-12-06T12:42:23.347919+00:00
- actor: claude-code
  id: 01m95p1e63625jd572xk6wq773
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — 8 files, filtered 63 tests passed
    - test: green — swift test, 3414 tests in 291 suites passed (an earlier run exited 1 with no summary; recorded as ^40hf1bp)
    - commit: 2d6592c4
    - review: findings — FilesGraphTree.swift:118
  timestamp: 2026-12-06T12:42:39.683294+00:00
- actor: claude-code
  id: 01m95p81d2z4xtjs5h3as32tfa
  text: 'Discovery: for a path under a regular file (plain.txt/child), URL.resourceValues does not give a POSIX ENOTDIR error. It gives NSCocoaErrorDomain code 256 (NSFileReadUnknownError) with POSIX ENOTDIR (20) in NSUserInfo NSUnderlyingErrorKey. A missing file gives NSCocoaErrorDomain 260 with POSIX ENOENT as the underlying error. Before the fix, kind(at:reportedAs:) threw FILE_UNREADABLE for plain.txt/child (the new test showed this, RED). Fix: isAbsentPathError now gives the answer of the underlying error when a Cocoa error is not a "no such file" code. The other branches of the function (Cocoa 260 and 4, POSIX ENOENT and ENOTDIR, Cocoa with no cause, Cocoa with a non-absent cause, an unknown domain) now have direct parameterized tests. Note: swift test ran three times. The second run had no code change (it only showed the failure detail). This is one run more than the limit.'
  timestamp: 2026-12-06T12:46:15.970382+00:00
- actor: claude-code
  id: 01m95p83sg9y1mby1fgqb0fnvc
  text: |-
    ### implement — changed
    - evidence: swift test --filter FilesGraph: 42 tests in 3 suites passed, 0 failures. Files: Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift (isAbsentPathError reads the underlying error of a Cocoa error), Tests/FoundationModelsMultitoolTests/FilesGraphTests.swift (ENOTDIR kind test, parameterized isAbsentPathError tests). Finding FilesGraphTree.swift:118 is checked.
    - next: review
  timestamp: 2026-12-06T12:46:18.416077+00:00
- actor: claude-code
  id: 01m95p9wkdb8yn8chq2ew0em4r
  text: |-
    ### test — green
    - evidence: swift test, one run, exit 0; 3417 tests in 291 suites passed. No failure, no skipped test. One build-tool warning only, about the mlx-swift_Cmlx bundle (a dependency, not package code). No file changed.
    - next: review
  timestamp: 2026-12-06T12:47:16.589717+00:00
- actor: claude-code
  id: 01m95pdgj2d51fz67z4g2719vt
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD (72a2dd92); 0 findings (0 confirmed, 0 refuted, 7 attempted, 0 failed). 2 files reviewed; 4 .kanban files not reviewed because of .reviewignore. All items in the Review Findings sections of 2026-12-06 06:02 and 06:39 are checked.
    - next: none. The task moved to done.
  timestamp: 2026-12-06T12:49:15.330070+00:00
- actor: claude-code
  id: 01m95pe3za6eyab38npbfjp25r
  text: |-
    ### finish iteration 3 — clean
    - implement: changed — FilesGraphTree.swift, FilesGraphTests.swift; filtered 42 tests passed
    - test: green — swift test, 3417 tests in 291 suites passed
    - commit: 72a2dd92
    - review: clean — 0 findings; all 7 prior findings checked; task in done
  timestamp: 2026-12-06T12:49:35.210364+00:00
position_column: done
position_ordinal: ffffffffae80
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

## Review Findings (2026-12-06 06:02)

> Scope: `review sha 4b520a59~1..4b520a59` — reviewed the diffs only — lines this change added or modified. 10 file(s) reviewed, 3 not reviewed.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 1 file(s) not reviewed — no validator matched:
> - `Tests/FoundationModelsMultitoolTests/Goldens/files.graphql` — no validator matches this file

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphChanges.swift:83` `code-hygiene/dead-code-swift` — var.instance `watch` is assignOnlyProperty.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphDiffs.swift:202` `completeness/invariant-propagation` — The work-tree side of a diff treats an unreadable file as binary without any error or log. The same unreadable file gives FILE_UNREADABLE through `File.text`. The two paths of the same endpoint now handle one failure in two ways, and the diff reports 'Binary files differ' for a file the server could not read. Either throw `FilesGraphError.unreadableFile` from `workTreeSide` (this needs `workTreeSide` to throw), or log the read failure, as `PackageFinder.isPackage` does in FilesGraphTree.swift:158. Also make the endpoint description say which of the two behaviours a client gets.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphSchema.swift:168` `completeness/public-output-contract` — `file(path:)` turns a read failure of `resourceValues` into `nil`. A file that exists but cannot be read is reported as 'nothing at the path', with no FILE_UNREADABLE error and no log. The sibling resolvers `size` and `text` in the same file throw `FilesGraphError.unreadableFile` for the same kind of failure, so a client cannot tell a missing file from an unreadable one. Return nil only when the path is absent (for example, check `FileManager.fileExists` first). When the path exists but its attributes cannot be read, throw `FilesGraphError.unreadableFile(path:reason:)`, as `text` and `size` do.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:37` `code-hygiene/dead-code-swift` — var.instance `size` is assignOnlyProperty.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:41` `code-hygiene/dead-code-swift` — var.instance `modifiedAt` is assignOnlyProperty.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:92` `completeness/invariant-propagation` — `item(at:kind:under:)` drops the error of `resourceValues` with `try?`. The size and modification time are then nil, with no log. The sibling `PackageFinder.isPackage` in the same file logs the same kind of attribute failure, so the two sites now treat an attribute read failure in two ways. Keep nil for a file that went away during the read. For any other error, log it with `MultitoolTelemetry.logger.error` as `isPackage` does, so the cause of a nil size is visible. Update the doc comment at FilesGraphTree.swift:82-83 to say which failures are logged.

## Review Findings (2026-12-06 06:39)

> Scope: `review sha HEAD~1..HEAD` — reviewed the diffs only — lines this change added or modified. 7 file(s) reviewed, 3 not reviewed.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 1 file(s) not reviewed — no validator matched:
> - `Tests/FoundationModelsMultitoolTests/Goldens/files.graphql` — no validator matches this file

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:118` `completeness/invariant-propagation` — The ENOTDIR branch of `isAbsentPathError` is new in this change and no test exercises it. Its doc comment says the function also covers "a folder of the path is not a folder", and `kind(at:reportedAs:)` depends on that classification. The only absent-path test uses a path with a missing parent folder, which takes the ENOENT branch. A regression that drops ENOTDIR would go unnoticed. Add one test in FilesGraphTests that creates a regular file, such as `plain.txt`, and calls `FilesGraphResolver.kind(at:reportedAs:)` on `plain.txt/child`. Assert the result is nil with no error. If Foundation reports that path under a Cocoa domain rather than POSIX, adjust the error mapping in `isAbsentPathError` to match what the test shows.
