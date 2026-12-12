---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9fvj762ckkpy1n5jj4d1jda
  text: 'BLOCKED on the ask lane, card a77qcwe: its branch ask-noun-tool (b49ce901, 6 commits) is not on origin/main a7a795e6. The card also says HELD until the design (Extras SHARED-SURFACES Needs Input part 4) is released.'
  timestamp: 2026-12-10T11:31:36.770819+00:00
- actor: wballard
  id: 01m9g5tr3y4g27ybeqj3aknz1z
  text: 'From the ask lane (984ead5b): covered: the host decides to mount ask; a headless tools.ask call gets the no-user hint. Missing: a test that a headless direct ask call emits NO elicitation event; the doc of MCPServer.userPresence must say the value belongs to the server actor and that a bound context still cancels an interactive server in a headless session.'
  timestamp: 2026-12-10T14:31:02.014494+00:00
- actor: wballard
  id: 01m9gq21s6j45ff8m6tft4shwj
  text: 'Done on main 7ae867af (full run 5412; review PASS). The product already did it; tests pin it: a headless ask call cancels with RunPlane.noUserPresentReason, posts no elicitation event, opens no Needs Input item; an interactive MCP server under a headless context does the same. A mutation check showed the 4 new tests fail with no hang. userPresence doc states the rule.'
  timestamp: 2026-12-10T19:32:07.078330+00:00
depends_on:
- 01M9B717B7YN4WW4D01A77QCWE
position_column: done
position_ordinal: ffffffffffc980
title: 'Needs Input: no person present gives no ask tool and no item'
---
Design: Extras SHARED-SURFACES "Needs Input" part 4 (headless: no event, never an item). HELD until the design is released. DEPENDS ON: the ask lane (01M9B717B7YN4WW4D01A77QCWE).
Today this matches: Extras `ToolContext.elicit` gives a cancel with `noUserPresentReason` at once, with no event (ToolContext.swift:480–483); the sandbox has no `elicit` when headless (MultiTool+SandboxGlobals.swift:209–211); a headless MCPServer does not advertise elicitation and cancels each request (MCPServer.swift:113–119; MCPServer+Elicitation.swift:253–257).
- [ ] `ask` is not mounted when headless (the host decides), and `noUserPresentHint` stays for a `tools.ask` call in a headless run.
- [ ] Tests: a headless tool `elicit` and a headless MCP question give NO elicitation event.
- [ ] Doc: `MCPServer.userPresence` belongs to the server actor (MCPServer.swift:193), not to the session. An interactive server in a headless session is still cancelled through the bound context, with the same outcome. #needs-input