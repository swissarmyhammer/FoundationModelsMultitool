---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9h4vn30vkz721hqfjexhnbg
  text: |-
    ### review — clean
    - evidence: main e45db14c (5527 passed, 1 known issue); unknownfacts-app c2820cc4 (5093; only the known-state failures); security review REVISE with 5 findings, all fixed red first; no second review of the fixes
    - how: the engine records the files a read reaches or depends on; each host check is asked again with readPaths; READ_NOT_CHECKED when it cannot be asked (Invocation/ReadReach.swift, docs/SECURITY.md)
    - hosts must use Rules at or after 23ec378
    - open decisions sent to the coordinator: git status etc. denied in a repo with a denied folder; a second judge call per read; names-only results unchecked; text returned earlier (fullText, shell history, transcripts) and outside tools unchecked
  timestamp: 2026-12-10T23:33:17.536389+00:00
position_column: done
position_ordinal: ffffffffffd380
title: 'SECURITY: a folder deny rule on read does not stop files grep, list or diffs through graphql'
---
From the whole-diff review of unknownfacts-app (older than 0d7d35bd). A Rules deny with folders: [secrets] + read does not stop:
- graphql { files { grep(pattern: ".") { matches { file text } } } }
- files { list(filter: "under:secrets") { items { text } } }
- files { diffs { path diff } }
The check gets only the root arguments, which name no file that is read, and Rules drops the rule with no judge (FileContentMarks; Rules HintFilter.arePaths).

- [ ] Red tests: each of the three with a folder deny rule.
- [ ] Fail closed: a read whose files are not named by the arguments must be checked against the files it gives (or the rule selects it).
- [ ] Find the same shape in other groups (git content, snapshots changes, search).
- [ ] main and unknownfacts-app. #security #rules #files