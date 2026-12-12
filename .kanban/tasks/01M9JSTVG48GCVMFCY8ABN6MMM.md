---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n3akpd99cn1ec9d9s2hntq
  text: |-
    ### implement — changed
    - evidence: commit 43b221b2 on lane-callerid. Full run on that head: 5777 tests in 440 suites passed, 1 pre-existing known issue (SessionsConformanceTests "read inbox"), 0 failures, 0 warnings. New suite SessionsCallerSessionTests (4 mutations x 2 doors, rules on caller and on another session, fork cut, no-caller MISSING_CALLER, check-argument units).
    - ACPAgent: no change needed. The launcher already handles SessionForkCut.callingToolCall (toolForkHistory); the mutation now sends the same SessionForkRequest as `fork session` of the tool.
    - next: review
  timestamp: 2026-12-12T12:23:28.205107+00:00
position_column: done
position_ordinal: ffffffffffff8580
title: 'sessions: an absent id means the caller session (fork "from here", addShare, updateShare, removeShare)'
---
Asked by ACPAgent after the step 5 move (2026-12-11). Not blocking.

1. A model cannot fork "from here": `fork session` is in GraphQL only and `Mutation.fork` cuts at the last completed turn. `ForkSessionInput.id` becomes optional; with no id, the caller session is cut at the calling tool call (the ACPAgent launcher still handles that cut).
2. A model cannot name its own session: fork, addShare, updateShare, removeShare need an `id` and nothing gives the model its id. An absent id means the caller session.

Security: each check (field check and inner-call check) must get the caller session as the session of the call before it runs, so a rule on one session, and the transcript read rules of fork and addShare, still apply. A call with no caller session and no id is refused.

- [ ] Red tests for each of the four mutations with no id, with a rule on the caller session.
- [ ] Fork with no id cuts at the calling tool call.
- [ ] Send ACPAgent the main id.

#sessions