---
comments:
- actor: wballard
  id: 01m9g0a5mvsx5ckxzgdjmz7et0
  text: 'Router part of the same window: Router branch working-directory b64fd89e (on Router main b39f5db4, Extras c4d09aa). SessionConfiguration(workingDirectory:), makeSession(instructions:workingDirectory:...) and makeGuidedSession(...workingDirectory:...) REQUIRE workingDirectory: URL? (no default; nil on purpose). Our sites (at a7a795e6): Tests BackgroundSettleGraceTests.swift:238, Fixtures/StubRouterFixtures.swift:440, Fixtures/MailProbeFixtures.swift:316; IntegrationTests Support/ScenarioRunner.swift:175,927,1126, Support/ShellBackgroundRunner.swift:191, Support/GatedAnswerScenario.swift:52, Fixtures/IntegrationNestedGenerationTool.swift:144. One branch for Extras c4d09aa and Router b64fd89e.'
  timestamp: 2026-12-10T12:54:35.931897+00:00
- actor: wballard
  id: 01m9g7mrz9r0p699581pcznf37
  text: Done on main b42f48db (Extras 7589cd8, Router f67477db; full run 5291 on the final commit; IntegrationTests built). No Sources call the changed inits; tests state each workingDirectory from its true source (files root, git root, shell default folder, session working folder), nil with a reason where none exists.
  timestamp: 2026-12-10T15:02:43.433800+00:00
position_column: done
position_ordinal: ffffffffffbd80
title: 'Extras working-directory break: MountSite, ToolContext and childSite state workingDirectory (named break, held)'
---
Extras branch working-directory c4d09aa, held for the coordinator's window. workingDirectory: URL? is REQUIRED (no default) on MountSite's public inits, ToolContext(sessionID:...) (after personNoticeSink:) and childSite (the child's own folder). Our lines: /tmp/sah-shared/extras-working-directory-breaks.md, section FoundationModelsMultitool.
- [ ] State each value from its source: the session's root (the files capability root, or the session's working directory) for a session mount; the child's own folder for a child; nil only where no folder exists (and say why).
- [ ] Prepare on a branch; merge at the window. #break #extras