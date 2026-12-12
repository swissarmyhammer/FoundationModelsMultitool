---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9fvj3pnbrawdegszfszdqzw
  text: 'Waits for the step 5 lane: step5-old-surface edits GitGraph.swift, GitGraphSchema.swift and GitGraphTests.swift, the files of this card. Still real on origin/main a7a795e6: GitGraph.catalogGroup is a readOnlyGraph with no change feed, and GitGraphTests has the exception noChangeFeedCard.'
  timestamp: 2026-12-10T11:31:33.205405+00:00
- actor: claude-code
  id: 01m9nhnca9eb0xpfgm2w9ap27g
  text: 'Design (lane-gitfeed). Source: the host''s one FolderWatcher (FilesFolderWatch reused, no copy): watches the repository work folder, plus the shared commondir when it is outside it (linked work tree / submodule). Feed compares GitRepositoryState (HEAD branch+commit, local branch tips, status entries with size+mtime) after each batch; ids: head, branch:<name>, status:<path> in added/changed/removed (rule 9 event is IDChange, so ids carry the kind). IDChangeLog (KeyedChangeLog, plain cursor). Batches coalesce (one waiting read). With .none (default of withGit) the schema/group stay static (schema-only group must equal live group), but cursor and changes refuse with NO_CHANGE_FEED; a watch that cannot start gives WATCH_NOT_STARTED + log record ''git watch not started''. withGit(root:folderWatch: = .none). Query.changes (files of a branch) is a different field from Subscription.changes; event type is GitRepositoryChange.'
  timestamp: 2026-12-12T16:34:01.161873+00:00
- actor: claude-code
  id: 01m9nj6ywpp8e4r7tjbm0yhdv1
  text: |-
    ### implement — changed
    - evidence: commit 25b67641 on lane-gitfeed + merge ba9b2a3f of origin/main (94b28bb0). Full run on the merged head: swift test via /tmp/sah-build-remote, 5125 tests in 399 suites passed, 1 known issue (existing SessionsConformanceTests expectation), exit 0. New suite GitGraphChangesTests (15 cases: new/deleted branch, commit, checkout, work-tree edit added/changed/removed, no-difference, cursor resume, foreign cursor RESYNC_REQUIRED, host watcher used, linked work tree watches the common dir, withGit gives the watcher, WATCH_NOT_STARTED + log, no watcher NO_CHANGE_FEED for cursor and changes, no repository GIT_FAILED). Conformance exception of rule 9 removed; git.graphql golden, GUIDE.md updated.
    - note: an earlier full run on the pre-merge tree (5095 tests) was also green; the merge (origin/main moved by one disjoint commit during that run) made a second full run necessary.
    - next: /review
  timestamp: 2026-12-12T16:43:37.238036+00:00
position_column: done
position_ordinal: ffffffffffff9c80
title: 'The git group has no change feed: a watch source for the repository'
---
The git GraphQL endpoint (card 01M9ASB0J1XTC3VXXFH21CH58J, `GitGraph`) has no `changes` subscription, because Capabilities/Git has no source that watches the repository. The Extras endpoint conformance (rule 9) asks for one; the git endpoint uses an exception that names this card.
- [ ] Find a watch source: FolderWatch over `.git` (HEAD, refs, index), or the files endpoint's feed. Reuse it; make no copy.
- [ ] `changes(after:)` with the standard cursor, giving branch, HEAD, status and index changes.
- [ ] Remove the conformance exception. #unified-namespace #git