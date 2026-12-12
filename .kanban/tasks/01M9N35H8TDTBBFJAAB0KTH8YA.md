---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n56gz61tqrwg6xdya7str7
  text: 'Lane lane-0kth8ya. Commits: 75484ea7 (sources), 4f166433 (tests), a fix for SnapshotError text, ff3a52cc (docs), plus a comment fix. Removed: FilesDeniedPaths, deniedPaths on FilesCapability/FilesTool/FileContext/PathGuard/GitContext/GitCapability/GitGraph/Builder.withFiles/withGit, PathViolation.Kind and PATH_DENIED (files and git endpoints), GrepSkipReason.denied, GlobResult.skipped, TouchedPaths/FileTouching/InnerCallPaths/UnreadablePaths, ReadReach/ReadQuestions and every note/require call, reachedPath, the path keys of InnerCallCheck, ProvenArgumentsCheck.reads, spelledPaths plumbing, trashFile null text/size, export session link refusal, the snapshot timeline reads, PersonRule folders, and the suites of the folder table. Kept: ReadAccess/FileReadAccess question about `read file` with the plain `path` argument (edit/patch refusal, progress event, snapshot diffs), GroupFolderCheck (session folder hook), PathGuard root boundary/additionalRoots/allowSymlinks/readOnly/excludePatterns. Note: the nested IntegrationTests package without a Package.resolved resolves a newer Extras and fails in GraphQLSchemaOnlyGroup.swift (executableSchema), unrelated; with the root Package.resolved and --force-resolved-versions it builds.'
  timestamp: 2026-12-12T12:56:11.494769+00:00
- actor: claude-code
  id: 01m9n5rgnh6erq5dwkcrpea99f
  text: |-
    ### implement — changed
    - evidence: lane-0kth8ya head 75447d53 (7 commits over 6ac8c8e9). Full run on that head: 5627 tests in 431 suites passed, 1 known issue (not mine), no warnings. Nested IntegrationTests builds with the root Package.resolved.
    - next: /review. The card stays in doing.
  timestamp: 2026-12-12T13:06:01.009420+00:00
position_column: done
position_ordinal: ffffffffffff8a80
title: 'Remove the folder-rule machinery: deniedPaths, TouchedPaths/readPaths, the path questions of the gates, the folder dimension of rule checks'
---
The user's decision (2026-12-12): "i never asked for or wanted 'rules' for folder paths ... i don't even think we need 'deniedPaths' -- looks we'll be running in the mac sandbox, or a container -- any additional 'file' mechanisms are just nonsense. let the OS protect itself". Confirmed by the user's dialog answer: "Remove `folders:` entirely (Recommended)". The design: rules hook SESSION LIFECYCLE EVENTS (a tool call is one of them; no other lifecycle hook is removed here), and the app runs under the App Store sandbox. No rule or check about folder paths.
Remove, with break and fix and no alias or compatibility step:
- [ ] `deniedPaths` / FilesDeniedPaths on FilesCapability, FilesTool, withFiles, PathGuard, GitContext.deniedPathCheck (git status/commit/changes leaving out denied paths), snapshots, grep/list/glob exclusion for denied paths, and the denied-path correctives.
- [ ] TouchedPaths.swift, `declaringTouchedPaths`, ReadReach / `readPaths` key and the second question of reads that reach files, ReadQuestions, FileReadAccess (hidden-content notes and the FILE_EDIT_NEEDS_READ uniform failure of kytx9nr: the path/folder part goes; decide with the inventory what remains of rules on the `read file` operation), the resolved-path helper (Capabilities/ResolvedPath.swift) if nothing else uses it.
- [ ] The folder dimension (`folders:`) of the test rule (PersonRule), the tests of the path table (LinkedFolderRuleTests, DefaultedPathRuleTests, deniedPaths tests, ChangeRuleSymlink...), docs/SECURITY.md sections on folders, docs/GUIDE.md.
- [ ] HELD for the user's reading of the inventory (not part of this card): the files capability's own PathGuard root boundary / allowSymlinks / readOnly / excludePatterns, and every other mechanism of the inventory.
- [ ] State every API break for ACPAgent, Rules and TestudoApp (withFiles(root:deniedPaths:folderWatch:) loses deniedPaths).
Ordering: start after the lanes of 2026-12-12 land or pause, to avoid conflicts. #files #break