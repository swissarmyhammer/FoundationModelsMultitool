---
comments:
- actor: wballard
  id: 01m9e8thvk1z921krt4at0gsp9
  text: 'Done on main 7ff32563 (Extras 2dc506a; full run 5042 tests; review PASS; IntegrationTests built). An unknown caller (no viewer, no ToolContext) gets UNKNOWN_CALLER on every mutation of mcpServers, snapshots, files and sessions, through the composed and each package endpoint; nothing applied. A person keeps its rights (D72, D90): on the endpoint it never gets MISSING_CALLER; MISSING_CALLER stays only in the sessions TOOL with no caller session. Composed files with no session: SESSION_REQUIRED comes first (still refused).'
  timestamp: 2026-12-09T20:44:52.467530+00:00
position_column: done
position_ordinal: ffffffffff9780
title: 'Fail closed: each mutation refuses an unknown caller with UNKNOWN_CALLER (security)'
---
From ACPAgent's GateFailsClosedTests: a mutation with no ToolContext and no viewer was applied (mcpServers add) or reached the resolver (takeSnapshot). The user's rule: the gate fails closed. Extras main 2dc506a makes refusesUnknownCaller REQUIRED on GraphQLGate.check; our main breaks on a fresh resolve until this merges.
- [ ] The composer states refusesUnknownCaller: true (GroupPrePass.swift:97); the tests state false where they test another rule.
- [ ] Each mutation of mcpServers, snapshots, files and sessions refuses an unknown caller with UNKNOWN_CALLER, through the composed and the package endpoint.
- [ ] Sessions keeps MISSING_CALLER for a known person (a viewer) that asks for an operation that acts for a calling session.
- [ ] Tests: four origins (person, root model, child run, unknown) for each group; nothing is applied for an unknown caller.
Lane: branch fail-closed-caller. #security #gate