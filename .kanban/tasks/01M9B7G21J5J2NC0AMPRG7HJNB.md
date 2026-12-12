---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b7hddgxdc11msyktg11xa0
  text: 'Coordinator decision (2026-12-08): ONE typed source field REPLACES `source: String`, with no second field for the old form (the user''s rule). It is a named break of ACPAgent''s ElicitationAskerMeta and of AgentViewKit, so it goes on a BRANCH and merges when they are ready; the coordinator tells them at the release.'
  timestamp: 2026-12-08T16:24:41.136474+00:00
- actor: claude-code
  id: 01m9h5gz5w3ftvpwz4cyhqc65k
  text: |-
    ### review — clean
    - evidence: main 1cdfca38 (as-full: 5530 passed, 1 known issue); sah review e45db14c..1cdfca38: 0 findings
    - each question this package makes sets typedSource (MCP server, mcpServers approval, ask = .model)
    - open: replacing source: String needs one coordinated step with Extras, Router, ACPAgent, AgentViewKit
  timestamp: 2026-12-10T23:44:55.996382+00:00
position_column: done
position_ordinal: ffffffffffd480
title: 'Needs Input: a tool''s and an MCP server''s question carry their source'
---
Design: Extras SHARED-SURFACES, last section, "Needs Input" (main 9a1064b). HELD until the coordinator releases the design.
Today Extras has an untyped `source: String?` on `ElicitationRequest` (Elicitation.swift:45). Multitool sets `source: name` for MCP (MCPServer+Elicitation.swift:267–268 for form, :284 for url) and `source: toolName` for the mcpServers approval (MCPServersTool.swift:58–60). The test is MCPElicitationTests.swift:838–848.
- [ ] Extras (a card to create): a typed source (model | tool(name) | mcpServer(name) | host), and `ToolContext.elicit` defaults to `.tool(self.tool)` when there is none (ToolContext.swift:510–511). An inner `tools.*` call already has the inner tool's name (RunBinding.swift:~167). RECOMMEND a new field and keeping `source: String`, so that nothing breaks (ACPAgent ElicitationAskerMeta.swift:49 and AgentViewKit ElicitationWhoAsksLine read it).
- [ ] Multitool: set `.mcpServer(name)` at :268 and :284 explicitly, and `.tool(toolName)` at MCPServersTool.swift:60. Update MCPElicitationTests.swift:848. Add a test that a wrapped tool's question through runCode carries `.tool(<inner tool>)`. #needs-input