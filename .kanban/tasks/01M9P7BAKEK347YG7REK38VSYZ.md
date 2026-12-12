---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9p80vxgzexgepyxy8he4a58
  text: 'Discoveries: (1) Extras OperationTool.call already runs the model view only (modelOperations); hasModelOperations says whether to mount. (2) shell/web/files/snapshots tools are OperationDescribing with .tool/.both ops, so a generic "every OperationDescribing" rule would mount them directly; decided: only OperationToolCapability registrations (withOperationTool, withSessions, withAsk) are direct tools, the capabilities of this package stay runCode-only. (3) A direct call: ACPAgent RuleGateHook.pre(PreToolUse) gates every mounted tool call as one event and finds the operation with OperationLookup over the mounted tools; the graphql door is checked the same way and does not ask InnerCallCheck. So the direct tool must NOT ask InnerCallCheck (would be two events). (4) Mount list is stable per mount (names cannot change mid-session); a staged registry is rebuilt from the same registrations. (5) Risk for ACPAgent: any withOperationTool noun with tool-exposed ops becomes direct, e.g. the code noun and settings if they state .both/.tool.'
  timestamp: 2026-12-12T23:04:46.256656+00:00
- actor: claude-code
  id: 01m9p87c2c4pgts82g20m1jqe2
  text: |-
    ### implement — changed
    - evidence: full run on final head: 5179 tests in 406 suites passed, 0 failures (swift test --force-resolved-versions via sah-build-remote). Files: MultiTool.swift, Surface/RegistrySource.swift, Surface/RegistrySource+DirectTools.swift (new), Surface/MultiToolBuilder+Capabilities.swift, Capabilities/Ask/AskTool.swift, Capabilities/Sessions/SessionsTool.swift, docs/GUIDE.md, Tests DirectToolsMountTests.swift (new), ExposureOperationToolFixtures.swift, ToolParameterDescriptionTests.swift.
    - next: push HEAD:main, move to done.
  timestamp: 2026-12-12T23:08:19.404085+00:00
position_column: done
position_ordinal: ffffffffffffa580
title: 'One tool mount: makeSessionToolsAndStaging also returns the direct tool of each registered noun with tool-exposed operations'
---
From ACPAgent card 3q2q8t8. Today makeSessionToolsAndStaging returns only searchTools, runCode, graphql; ACPAgent keeps five hand-made direct tools (skills, agents, sessions, mcpServers, ask). Extras OperationExposure (.graphQL/.tool/.both, includesTool) says which operations a noun's DIRECT tool has. Build: for each registered noun tool (withOperationTool, withSessions, withMCPServers, withAsk, ...) with at least one operation where exposure.includesTool, makeSessionToolsAndStaging returns its direct tool after the three doors, with the model view only (operations with includesTool), same instance bound for tools.<noun> where the snippet view applies; nouns with no tool-exposed operation add no tool. Direct calls go through the same rule/check path as the snippet and graphql doors (one event per call). The tool list reflects registry swaps (RegistryHolder) or is stable per mount - decide and document. Tests: sessions/mcpServers/ask appear as direct tools, a noun with only graphQL ops does not, names of the three doors unchanged, order. Send names and sha to ACPAgent (alwaysOnToolNames can then be the doors) and the coordinator.