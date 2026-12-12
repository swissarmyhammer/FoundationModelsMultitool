---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bah1zdezzc3k3yc5k8nz59
  text: 'The sessions group is HELD for Extras card ^z9vrm1n (design part 4, main 9f6710a): `GraphQLCatalogGroup` gets a declared extra-field form (packageField, verb, noun), and the short name comes from `ModelOperationName.of`. It builds on Extras'' branch model-op-name and comes in the golden window with ModelOperationName (^d2kb9zx). The sessions tests are saved as a patch: /private/tmp/claude-501/-Users-wballard-github-swissarmyhammer-FoundationModelsMultitool/b1f51bbc-1ed3-4d80-9608-d1c55844b4e4/scratchpad/sessions-group-tests-held.patch. Change its extra-field test to the final rule when it resumes.'
  timestamp: 2026-12-08T17:16:55.149744+00:00
- actor: claude-code
  id: 01m9bba6xw8p01xpcj52p7yz2p
  text: 'The mcpServers half is MERGED: main 25cdfa60 (0f002c01 + a merge of main 03947284). The local full run: 4382 tests in 348 suites passed, with 7 known issues (the 6 old ones and the named issue of searchMCPServers'' filter). The step3a worktree is removed. The sessions half stays HELD for Extras ^z9vrm1n; its tests are in the scratchpad patch. This card stays open for the sessions half.'
  timestamp: 2026-12-08T17:30:39.420941+00:00
position_column: done
position_ordinal: ffffffffff8580
title: 'Step 3a, sessions half: the sessions GraphQLCatalogGroup, for the sah composition'
---
The mcpServers half is merged. NOW the sessions half, which ACPAgent asked for (2026-12-08) so that `sessions` joins the session's `sah` composition.
- [ ] A `GraphQLCatalogGroup` for sessions (owner "FoundationModelsMultitool"), from the sessions endpoint. Use the standard fields and `declaredExtraFields` (Extras has them) for send message, reply message, read inbox, the shares, fork, export and the external sessions.
- [ ] Its `fieldMarks` come from the marks lane ^54qhxkx (derived, declared GraphQL-only, nested, feeds), with no unmarked field.
- [ ] The group check gives no problem (Trash identity `.itemID`); `Capability.graphQLGroups` gives it, so the composer mounts it.
- [ ] Tests: the group composes into `sah`; `sah { sessions { list { … } } }` runs; the gate denies a marked field.
- [ ] Do not touch the search files (^tkp74wr Part B is ordered there).
START after ^54qhxkx is on main.
#sessions #graphql