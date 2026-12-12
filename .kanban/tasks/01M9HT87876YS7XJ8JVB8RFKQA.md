---
comments:
- actor: wballard
  id: 01m9hwmmh73qk6js5xy17bw9rd
  text: 'Verified true and fixed on unknownfacts-app d448632d (5358; only the known state): files, snapshots, sessions and mcpServers now give the gate the name rules they run with (public nameRules). main does not have it: no name rewrite, and a test of 7 alias calls got GRAPHQL_VALIDATION_FAILED (3b8b8205).'
  timestamp: 2026-12-11T06:28:53.415791+00:00
position_column: done
position_ordinal: ffffffffffe580
title: 'SECURITY (app): does the gate check a different document than the engine runs (name rules)?'
---
From Kanban's security work, via the coordinator (by reading; verify red first). Kanban ran queries with its own name rules but declared none to GraphQLGate, which rewrote with .standard and checked a different document. Kanban reads the same in FilesGraph, SnapshotsGraph, SessionsGraph, MCPServersGraph at 0d7d35bd.
- [ ] Per group, one test per short or alias name that the rewrite accepts: a deny rule on the operation behind it refuses the call written with that name (query, mutation, argument alias).
- [ ] Say per group: declares its rules / runs with .standard / differs. Also check the composed endpoint.
- [ ] If one differs: the group gives its real rules to the gate, and a caller document with a reserved rewrite prefix is refused.
- [ ] unknownfacts-app, and main if main has the same code. #security #graphql #rules