---
assignees:
- claude-code
position_column: todo
position_ordinal: ff8880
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