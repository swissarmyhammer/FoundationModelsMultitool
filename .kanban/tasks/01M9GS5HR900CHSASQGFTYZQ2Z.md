---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9gxc6w96gh5tj6q0b4pdca4
  text: |-
    ### review — clean on main; app branch in work
    - evidence: main bb23c247 (full run fg-full: 5432 passed, 1 known issue); security review answered yes to all items; the two fixes it found are in; the lead read the InnerCallCheck diff
    - app branch: the lane now puts it on unknownfacts-app
    - open, before this branch, sent to the coordinator: MCP server add/edit/enable runs a program with only part of the facts; sandbox globals status/cancel/notify/progress/fullText have no check; ask operations send text without send; send/reply/empty trash have no change; a GraphQL query counts as read only
  timestamp: 2026-12-10T21:22:31.433109+00:00
- actor: claude-code
  id: 01m9gzrmebdwnetggtpfmaq5cm
  text: |-
    ### implement — changed (app branch)
    - evidence: unknownfacts-app acfe050c (fgapp-full 5040; only the known-state INVALID_QUERY failures); holds the items plus fixes for review findings 4 (a changing operation with no facts gets every fact), 5 (changes subscription leaves out not-available sessions), 6 (replaced Router id)
    - open: main needs finding 4, maybe 5 and 6 (moved to ^cw9cwjp); finding 2 (a not-available caller can name a healthy session) is a decision; finding 3 needs Hooks; the app branch's whole-diff review is still to come
  timestamp: 2026-12-10T22:04:15.691593+00:00
position_column: done
position_ordinal: ffffffffffcf80
title: 'Inner-call facts: close the gaps the ^7m8teby security review left open'
---
From the review of c78e0258. Waits for the coordinator's choice on each:
- [ ] An MCP tool with some hint never gets `send` or `delegate` (MCP has no hint for them).
- [ ] Contradictory hints (readOnlyHint true with destructiveHint true) lose the destructive claim.
- [ ] readOnlyHint true drops change and delete; destructiveHint false drops delete; openWorldHint false drops network.
- [ ] first-read needs an "unresolved" marker on InnerCall and a Rules change.
- [ ] WebTool declares no facts, so a network rule misses tools.web.search.
- [ ] Edit and Patch carry no read, although an edit outcome shows file lines.
- [ ] No test covers a wrapped tool inside runCode. #security #rules