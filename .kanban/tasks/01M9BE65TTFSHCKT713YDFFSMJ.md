---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffe480
title: 'Pin the Extras golden window 99f06b8: short op names, nullable total, declared extra fields'
---
Extras main 99f06b8 (2026-12-08), "the golden window", in ONE commit with our goldens (the coordinator's exception: take it now).
- [ ] Pin Extras 99f06b8.
- [ ] (1) `ModelOperationName`: `OperationVerbTool.verbName` and the searchTools entry use `ModelOperationName.of(descriptors:inTool:)` (the collision-aware form). The op choices, op texts, correctives and fused texts of OperationTool now show the SHORT form, and the `op` field text changes. Record `Goldens/operation-tool-shared-parameters.txt` and each tool-description golden.
- [ ] (2) `Page.total: Int?`. Each HAND-BUILT page type adds `total: Int`, or the page check fails with "The field total of <Item>Page is not Int.": Git/GitGraphPage.swift:107, MCP/Registry/MCPServersGraphSchema.swift:209 and :233, Sessions/SessionsGraphPages.swift:126, SessionsGraphTranscript.swift:234, SessionsGraphExternal.swift:805. `total` is given only when the count is known with no extra work (registry search, mcpServers, sessions); otherwise null (files search, git commits, web).
- [ ] (3) and (4): `GraphQLCatalogGroup.declaredExtraFields` and the new rows of the group check. The mcpServers group (on main) states its extra fields in the declared form if it has any.
- [ ] BREAKS: the model forms and the `tools.<noun>.<verb>` paths of the sessions and mcpServers tools change to the short form (for example `tools.sessions.search` in place of `tools.sessions.searchSessions`; `sessions({ op: "read" })`). Send the old and new lines to ACPAgent and TestudoApp at the merge. The GraphQL `total` fields are added (no break). #unified-namespace #extras