---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9fvj3pnbrawdegszfszdqzw
  text: 'Waits for the step 5 lane: step5-old-surface edits GitGraph.swift, GitGraphSchema.swift and GitGraphTests.swift, the files of this card. Still real on origin/main a7a795e6: GitGraph.catalogGroup is a readOnlyGraph with no change feed, and GitGraphTests has the exception noChangeFeedCard.'
  timestamp: 2026-12-10T11:31:33.205405+00:00
position_column: todo
position_ordinal: ce80
title: 'The git group has no change feed: a watch source for the repository'
---
The git GraphQL endpoint (card 01M9ASB0J1XTC3VXXFH21CH58J, `GitGraph`) has no `changes` subscription, because Capabilities/Git has no source that watches the repository. The Extras endpoint conformance (rule 9) asks for one; the git endpoint uses an exception that names this card.
- [ ] Find a watch source: FolderWatch over `.git` (HEAD, refs, index), or the files endpoint's feed. Reuse it; make no copy.
- [ ] `changes(after:)` with the standard cursor, giving branch, HEAD, status and index changes.
- [ ] Remove the conformance exception. #unified-namespace #git