---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9awej3epexny2m2w5k427ga
  text: 'ORDER (coordinator, 2026-12-08): do NOT start before Extras says by name that its A0 is on main. Today the Extras catalog conformance requires each mutation to refuse an external client, and `GraphQLFieldMark(externalViewer:)` and `GraphQLViewer(trust:)` are required arguments; A0 removes that first. The new git and environment groups pass today''s check with the value in ONE place, each marked "goes at Extras A0, card 01M9AWD0DN2VKV9MWJWGAP81SS".'
  timestamp: 2026-12-08T13:10:53.294928+00:00
- actor: claude-code
  id: 01m9awkbvbegkfxpbs7vrz3j4j
  text: 'Extras A0 is on main at 25d493e (2026-12-08). Use `GraphQLFieldMark(operation:)` in place of `init(externalViewer:operation:)`, and `GraphQLViewer(clientId:…)` with no `trust`. The conformance no longer sends a mutation as an external client. The gate keeps its rule until Extras B, so remove the tests that expect the refusal in this card. BLOCKED: 25d493e is after Extras 5bf1fa5, and Router main 3df8ee37 does not compile with 5bf1fa5. This card waits for the Router''s `trash-sessions` merge. Take it in the same pin move as K2 (67aeb60; the exact texts are on card 01M99XNA2PBHYEF6E90H80HSBY''s thread) and the session Trash.'
  timestamp: 2026-12-08T13:13:30.731665+00:00
- actor: claude-code
  id: 01m9aztbezvdhfsbqzh0atn0tr
  text: 'Correction (2026-12-08): the owner and starter scoping of rows (SessionsVisibility, `admits { isOwnerOrStarter }`, SnapshotsGraphSchema, SessionsToolSearchOperation, `GraphQLClient.viewer`) applies ONLY to an external client (`GraphQLViewerSessions.externalClient`, trust == .external). So it goes with the concept, by the user''s rule "a valid token has full access". The write rules (tag, untag, rename, send, reply need the owner) go, and so do the start, continue and rebuild refusals. The earlier line "KEEP each test of the owner or starter scoping" is withdrawn. Tests that check a behavior still true for every caller stay, with a viewer that has no trust.'
  timestamp: 2026-12-08T14:09:45.439042+00:00
position_column: done
position_ordinal: ffffffffdf80
title: 'Remove the "external client" concept: each .external/trust check, test and golden (step A)'
---
USER DECISION (2026-12-08, through the coordinator): the "external client" concept GOES ("that's a nonsense concept, and a nonsense rule"). There is one kind of connection: a valid token has full access. Step A: now, breaking none. The Extras type stays until each package is done. No alias, no migration.
- [ ] Remove each check of an external or untrusted viewer, and each `EXTERNAL_CLIENT_*` refusal, in our sources. Places on main e801a556 to check: Capabilities/Files/FilesGraphMutations.swift, Capabilities/GraphQLViewerSessions.swift, Capabilities/SessionAccessSource.swift, Capabilities/Sessions/SessionsGraphMutations.swift, Capabilities/Sessions/SessionsRefusal.swift, Capabilities/MCP/Registry/MCPServersGraph.swift, and the field marks of each endpoint.
- [ ] CAREFUL: "external sessions" (Claude Code and Codex sessions, SessionsGraphExternal.swift) are a DIFFERENT concept, and they stay. Remove only the external-CLIENT viewer rule.
- [ ] Remove the tests and the golden lines of the rule: Goldens/files.graphql, SessionsSearchPortTests, SessionsPageCostTests, SessionsGraphMutationTests, MCPServersCatalogTests, GuideNamesTests, Fixtures/GraphQLViewerFixtures.swift, FilesGraphMutationTests, MCPServersGraphTests, GraphQLViewerScopingTests, Fixtures/ChangingSessionAccess.swift. Keep each test of the owner or starter scoping of rows, which is not this rule.
- [ ] The new environment and git groups get no mark for it.
- [ ] Then tell foundationmodelsextras-4c by name: "Multitool has no use left of the external-client type". #unified-namespace