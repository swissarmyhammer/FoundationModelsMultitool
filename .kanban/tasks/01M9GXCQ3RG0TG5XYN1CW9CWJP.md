---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9gzrrwn7g066df0y540tag6
  text: |-
    ### also
    - from the app-line review of ^ftyzq2z (fixed on unknownfacts-app by f2ef8895), check and fix on main: (4) a host operation that changes and declares no facts gets only change: give every fact; (5) a changes subscription with no session delivers events of not-available sessions; (6) snapshots(sessionId:) with a replaced Router id skips the host session's availability check
  timestamp: 2026-12-10T22:04:20.245526+00:00
- actor: claude-code
  id: 01m9h398ys2pyb49dcsgkppz6h
  text: |-
    ### review — clean
    - evidence: main dcdeafb8 (fh-full3: 5506 passed, 1 known issue); unknownfacts-app 5af928d7 (fhapp-full 5069; only the known-state failures); security review on main and of the app branch's whole diff, findings fixed
    - open, moved to a new card: on the app line the host check gets raw arguments, so a secret value reaches it before the refusal
  timestamp: 2026-12-10T23:05:46.713558+00:00
position_column: done
position_ordinal: ffffffffffd280
title: 'SECURITY: five older rule-gate holes: MCP server changes, sandbox globals, ask, message/trash facts, GraphQL network'
---
Decided by the coordinator (fail closed; the facts say what a call CAN do), from the ^ftyzq2z review.

- [ ] mcpServers add, edit, enable, restore get every fact (they can start an arbitrary program).
- [ ] The sandbox globals status, cancel, notify, progress, fullText go through the gate; state the facts of each (fullText: read; notify: send).
- [ ] The ask operations get read and send.
- [ ] send message, reply message and empty trash get change; empty trash also delete.
- [ ] A GraphQL query on a host endpoint that uses the network gets network.
- [ ] Red tests first. main, then unknownfacts-app where 0d7d35bd has the code, then a security review of that branch's whole diff from 0d7d35bd. #security #rules