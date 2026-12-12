---
comments:
- actor: wballard
  id: 01m9epaxqphfgsq5b3dma9wmpm
  text: 'Router part of the same window: Router branch extras-numbers 9faf2dd5 (on Extras 1e93f63). SessionConfiguration(...) and makeSession(instructions:...), makeGuidedSession, restoreSession, restoreSessionTree REQUIRE inlineSettleGrace: TimeInterval, correctiveRetryCap: Int? and personNoticeSink: any PersonNoticeSink (no nil; a test or a host with no person states DroppingPersonNoticeSink()). Our sites (at 5ec2651a): IntegrationTests Fixtures/IntegrationNestedGenerationTool.swift:141, Support/GatedAnswerScenario.swift:50, Support/ScenarioRunner.swift:173,922,1118, Support/ShellBackgroundRunner.swift:190; Tests BackgroundSettleGraceTests.swift:237,632, Fixtures/MailProbeFixtures.swift:316, Fixtures/StubRouterFixtures.swift:436. A test that used the old 6 s default states it with a named source (Extras'' removed ToolMount.defaultInlineSettleGrace).'
  timestamp: 2026-12-10T00:41:00.406298+00:00
- actor: wballard
  id: 01m9eqsxy2h2gjzvfspvqfbb28
  text: 'Extras numbers-required is now 2ba803a. One more line: GraphQLEndpoint requires nameHints: [String: String] with no default (each package endpoint gives its own hints, already built by GroupNameHints; the composed endpoint gives GraphQLCatalogGroup.composedNameHints(of:); [:] where none). MountSite also requires personNoticeSink:.'
  timestamp: 2026-12-10T01:06:40.706898+00:00
- actor: wballard
  id: 01m9etgsr865ashz6y0mdkr2p9
  text: 'Coordinator: ^zmfk1ey (ComposedGraphQLGate.init with no defaults for checks: and isChildRun:) is done INSIDE this lane, so ACPAgent and TestudoApp take one break.'
  timestamp: 2026-12-10T01:54:07.240782+00:00
- actor: wballard
  id: 01m9ewvqgk9sqx1bc77h0m65ah
  text: 'Done on main a4664b85 (Extras 2ba803a, Router 2bd824b8, CodeContext ef21885; full run 5234 tests; IntegrationTests built; review PASS). Each MountSite/ToolContext and each Router session states inlineSettleGrace, correctiveRetryCap and personNoticeSink (tests: FormerDefaults with named sources; DroppingPersonNoticeSink). One gate schema is kept on each endpoint; the composer passes each package''s built schema. nameHints on each endpoint. MultiToolConfiguration.defaultInlineSettleGrace = 6 s with source Extras c18a9aa (as ACPAgent''s 2026-12-09 decision), pinned by a test.'
  timestamp: 2026-12-10T02:35:02.547101+00:00
position_column: done
position_ordinal: ffffffffffa280
title: 'Extras numbers-required: the gate takes a built schema; ToolContext requires inlineSettleGrace and correctiveRetryCap (named break)'
---
Extras branch numbers-required 8a4fddc. Order of Extras windows: window, then safety-required (our ^xaft1hq), then numbers-required.
- GraphQLGate.check(…, schema:) is REQUIRED: each package endpoint builds GraphQLGateSchema(endpoint: self) ONE time at init and keeps it (PackageDoorGate); the composer passes GraphQLGateSchema(schema: composedSchema). The gate builds nothing per call (measured 2.48 s → 1.37 s per 1000).
- nameHints: at the composer's package document: write [:] on purpose (that document is made from a valid composed one).
- MountSite and the public ToolContext init require inlineSettleGrace: and correctiveRetryCap: (nil = no cap); state each value from its source, or nil.
- OperationTool lost retryCap: (it reads the host's cap from the ToolContext).
Prepare on a branch; merge at Extras' window. #break #extras