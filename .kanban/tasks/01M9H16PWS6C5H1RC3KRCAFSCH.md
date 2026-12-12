---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9h8w64p32b3k2cvk15w5ggy
  text: |-
    ### decision
    - coordinator: item 1 fix (in work); item 2 (a check with no id) accepted as it is; items 3, 4, 5 (hit counts, titles through inbox, ExternalSession.title and unreadCount) are holes of the same class: fix after the app line's lanes
  timestamp: 2026-12-11T00:43:29.302896+00:00
- actor: claude-code
  id: 01m9ha7zc65vkd68j8bvcdrbd4
  text: |-
    ### implement — changed (item 1 only)
    - evidence: main b718f52c (5563 passed, 1 known issue); unknownfacts-app 27dfb8e0 (only the known-state failures); independent review REVISE, findings fixed except the session-scoped one; no second review of the follow-ups
    - read session, export session, search sessions, read inbox are checked as read message/read session; a host must call checkingContentReads(with:) for direct tool calls
    - remaining: items 3-5; also open: a session-scoped rule misses a call with no session id; show/list sessions give the recap and summary without read session; a files read of an exported transcript is not seen
  timestamp: 2026-12-11T01:07:24.166181+00:00
- actor: claude-code
  id: 01m9ha9a0h217446maeyqr27mr
  text: |-
    ### decision (coordinator)
    - NOT accepted: a call with no session id (read inbox, read session with no id) acts on the caller's own session, so the check carries that id and a session-limited rule selects it. A search with @X in the query names a session the check cannot prove: a session-limited rule SELECTS the call (fail closed). Red tests for both.
    - the tool's show and list sessions need read session for the recap and last summary.
    - both after the app line's present lanes, with items 3-5.
  timestamp: 2026-12-11T01:08:07.825125+00:00
- actor: claude-code
  id: 01m9hjfvf5ydcjz3f6mxyk7z55
  text: |-
    ### implement — changed (all items)
    - evidence: main ac9ac4ea (5607 passed, 1 known issue); unknownfacts-app cbfc92e1 (only the known-state failures); one independent review of the first commit REVISE, its findings fixed; the fixes, the merge and the app port had no second review
    - critical, older, fixed: two fields with one response key read one session while the check saw another
    - open for the coordinator: Extras has the same duplicate-key hole; change mutations return the whole Session with only the change checked; the ambiguous-reference corrective lists titles; add share does not need read session
  timestamp: 2026-12-11T03:31:30.917988+00:00
position_column: done
position_ordinal: ffffffffffdf80
title: 'Rule gaps left by ^6ts85gz: read message only in GraphQL, a check with no id, titles and counts'
---
From the final report of ^6ts85gz.

- [ ] `read message` exists only in GraphQL: a rule on it does not stop the tool's read session or read inbox in a snippet, which give the same text.
- [ ] A check with no id does not force a denial: a judge still has to decide for a call that names no session.
- [ ] Search hit counts can reveal content without read session.
- [ ] A deny on show session does not stop session titles reached through inbox { to { title } }.
- [ ] ExternalSession.title and Session.unreadCount have no read of their own.
- [ ] Open in Extras: the gate gives a check no variable or argument defaults; the nested-id filter is only in Multitool's composed endpoint. #security #rules #sessions