---
comments:
- actor: wballard
  id: 01m9er930c4rnbm718hs5rdqd7
  text: Done on main b6de1e79 (full run 5179 tests; review PASS). The sessions and mcpServers tool ops (also in runCode) give the same notices as the resolvers; continue external session gives added in both doors. Each change notes one time after its write; the composer and tools.graphql post nothing. A one-field selection gives the field path (two aliases of one field count as one).
  timestamp: 2026-12-10T01:14:57.420210+00:00
position_column: done
position_ordinal: ffffffffff9f80
title: The sessions and mcpServers TOOL ops make no person notice (only the GraphQL resolvers do)
---
From the notice lane (4b347ac6): a model's change through tools.sessions.* or the mcpServers tool ops (not graphql) makes NO PersonNotice; D78 (c) wants a notice for each model change. Call ResolverNotices.noteModelChange (or post to ToolContext.personNoticeSink) in the tool ops too, one time per change, with no double post when a tool op runs through the GraphQL resolver. Also: use the FIELD group path (mutation.sessions.trash) when a selection has exactly one field (Extras' doc example); the group path otherwise. #notice #security