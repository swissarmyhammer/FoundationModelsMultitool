---
comments:
- actor: wballard
  id: 01m9ed87dhbskmsbd775c4gfp7
  text: 'Coordinator: FIRST, before the hints. A Move to Trash disconnects at once; a Put Back reconnects only if the server was enabled; a call in flight ends as for a disable with its own reason; a test shows the trashed server''s secret (a header, an env value) is not held by a live connection object after the disconnect.'
  timestamp: 2026-12-09T22:02:14.833372+00:00
- actor: wballard
  id: 01m9eg63p99xcw8rx14bd24dqq
  text: 'Done on main 978e008f (full run 5084 tests on 9e389397, the last commit is one test; review PASS). A trash disconnects at once (process reaped, http closed, tools leave at the next boundary). Later calls get MCP_SERVER_TRASHED; in flight .lost, ''is in the Trash''. A restore reconnects only the servers that this record''s trash disconnected, and only if enabled. A new server of the same name never revives a trashed one. Secret test: the transport (holding the header) is released, by an event.'
  timestamp: 2026-12-09T22:53:31.209302+00:00
position_column: done
position_ordinal: ffffffffff9980
title: trash mcp server leaves the server connected in running sessions
---
From the disable lane: trash mcp server answers 'Sessions that run now do not change.' A trashed server keeps its process, connection and tools in running sessions: the same defect as the disable (^qhfckjm, fixed on 294b9591). Use the same MCPSessionConnections port: a trash disconnects with refusal MCP_SERVER_DISABLED (or a trash code), a restore of an enabled server reconnects. Tests as in MCPServerDisableTests. #mcp #security