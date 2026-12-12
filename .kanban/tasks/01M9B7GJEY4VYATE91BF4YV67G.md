---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b7hervfh1qqzee006mqt65
  text: 'Coordinator decisions (2026-12-08): REMOVE the bare-session `elicitationHandler` of MCPServer (MCPServer.swift:186, :481; MCPServer+Elicitation.swift:335–338). No host uses it, and no question may go to a person by a way that the list does not see. The URL gap is closed by the ask form having no url.'
  timestamp: 2026-12-08T16:24:42.523276+00:00
- actor: claude-code
  id: 01m9hc1nvx73dsxs8gxrpzaet7
  text: |-
    ### review — clean
    - evidence: main 539c286a (5553 passed, 1 known issue); sah review 7d12439f..HEAD: 0 findings
    - every item done or already covered (new tests pin URL flow, non-sensitive MCP form, cancel paths); BREAK: MCPServer.ElicitationHandler and the elicitationHandler: init argument are removed; a question no run can answer gets cancel
    - IntegrationTests/.../MCPElicitationBareSessionTests.swift deleted; IntegrationTests not built
    - open question (D101): ask form sensitive: true still returns the typed answer to the model
  timestamp: 2026-12-11T01:38:54.973891+00:00
position_column: done
position_ordinal: ffffffffffda80
title: 'Needs Input: URL flow, sensitive in the MCP relay, cancel paths, the bare handler, directory events'
---
Design: Extras SHARED-SURFACES "Needs Input" (main 9a1064b). HELD until the design is released.
- [ ] URL flow: an MCP URL flow posts `elicitation`, then `elicitationCompleted` (MCPServer+Elicitation.swift:817–830); add a test of that order. DESIGN GAP for the coordinator: the ask `form` op's `url?` (MultiTool+ElicitationHelpers.swift:452–453) has no server to complete it, so the item waits for ever. Either `answer` gets a completion action, or `form` drops `url`.
- [ ] sensitive: an MCP form question is never sensitive (the MCP spec forbids secrets in form mode); write a comment at :267 and test the default false. Test that the content of an accepted answer never reaches a log record (the records at :279–281, :441–445, :539–560, :741–743 carry only ids and counts).
- [ ] Cancel paths: test the event (or none) for each one: `cancel()` → RunPlane.cancel; a server cancel → handlerCancelledReason (:578–598); the connection ends or a newer flow replaces one (:905–916); and no item for headless, an old connection, a schema outside the subset, an invalid URL, or no answerer (:253–260, :272–282, :434–446).
- [ ] The bare-session `elicitationHandler` (:335–338; MCPServer.swift:186, :481) goes around the list. Coordinator: deprecate or remove it, or document it as outside Needs Input. ACPAgent leaves it nil; TestudoApp does not use it.
- [ ] Directory events: if Extras adds `elicitationOpened`/`elicitationClosed` to `SessionDirectoryEvent`, map both to `(sessionID, .changed)` at SessionsGraphChanges.swift:71–80. If `SessionDirectory` gets `openElicitations()`/`respond` with no default, fix the fixture ForwardingSessionDirectory.swift:41. #needs-input