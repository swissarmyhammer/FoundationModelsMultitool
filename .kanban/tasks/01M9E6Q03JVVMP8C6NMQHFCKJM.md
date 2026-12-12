---
comments:
- actor: wballard
  id: 01m9e6r4j6ektrs8j9nzydashx
  text: 'Coordinator decision: the TEXT is right; the BEHAVIOUR is the defect. A disable disconnects (it ends the process of a stdio server) and removes its tools from running sessions at the next submission boundary. An enable connects again. Tests: after a disable the connection count is 0, and a call of one of its tools is refused. State what a session in the middle of a call of that server gets. Priority right after ^wthcrjb. New sessions: ACPAgent MCPComposition.swift:482 mounts only enabled entries; verify it.'
  timestamp: 2026-12-09T20:08:36.166362+00:00
- actor: wballard
  id: 01m9ed4sbgeysqmnmxt9661h80
  text: 'Done in Multitool on main 294b9591 (full run 5063 tests; review PASS). With a live-session port (new MCPSessionConnections), a disable disconnects each running session''s server: the stdio process is reaped, http closes, and the tools leave at the next submission boundary. Later calls get MCP_SERVER_DISABLED; a call in flight ends .lost with the reason. An enable reconnects. disable has [.change, .network]. New sessions mount only enabled servers (ACPAgent MCPComposition). RUNNING APP SESSIONS need ACPAgent to attach its sessions to MCPSessionConnections (sent).'
  timestamp: 2026-12-09T22:00:22.128988+00:00
position_column: done
position_ordinal: ffffffffff9880
title: The disable mcp server text says it disconnects; it only saves the change for later sessions
---
From the change-verb-facts review: the description of disable mcp server says Turn off and disconnect one MCP server, but updateNow disconnects nothing, and the answer says the change applies only to later sessions. Make the text true (or make the disable disconnect the running server, and then it takes the network fact). Decide which from the user's intent. #mcp