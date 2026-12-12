---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9az4njrapvsk7zd2zmrhmyj
  text: 'At step 5, when the old snapshots verbs go: the corrections of the snapshots noun tool (`SnapshotsTool`, 71ae9084) still point at `tools.snapshots.list`. Point them at the `snapshots` GraphQL group (`snapshots { list }`).'
  timestamp: 2026-12-08T13:57:54.904356+00:00
- actor: claude-code
  id: 01m9ckxd0psxdvydth9zkw6mqf
  text: |-
    Step 5 must also take CodeContext's `code` noun tool. It is on CodeContext BRANCH `code-tool` at b971899 (commits 882b74e and 7c03445), not on its main.
    - Mount the public `CodeTool`: `CodeTool.make(context:)` gives `any OperationDescribing`, for `withOperationTool(noun: "code", tool:)`.
    - Ops: `search code` (snippet `search`), `search symbols` (`searchSymbols`; the singular also resolves), `detect projects` (`detectProjects`). They give standard pages; `search code` has no `total`.
    - Its branch also changes the MOUNTED `code_context` tools: `searchSymbol` becomes `searchSymbols`, results become pages, and `limit` is the page size.
    - So in the same window, update `MultiTool+ForgivingBindings.swift` `resultShapes` (`code_context.searchSymbol` → `symbols`, `searchCode` → `hits`, `getSymbol` → `symbols`), remove the old tools, and tell CodeContext that we are ready.
  timestamp: 2026-12-09T05:20:11.286395+00:00
- actor: claude-code
  id: 01m9cnbz2wg57de1rs8hr87f6v
  text: CodeContext's `code-tool` branch is now 4416021, rebased onto its main 88853c2 (1349 unit and 23 integration tests green). `CodeTool` is unchanged. Its main gained the `codeContext` fields `File.diagnostics`, `Position.codeActions` and `Position.renameEdits` (5bb0237); they need marks in our composition when we pin that main.
  timestamp: 2026-12-09T05:45:37.116877+00:00
- actor: claude-code
  id: 01m9cqv99fg4njr2wce0q2g314
  text: 'CodeContext `code-tool` is now 95078aa, rebased onto its main 990fbdf (1365 unit and 23 integration tests green). Its main also gives the public `code` GraphQL group: `code_search` offers it through `GraphQLCatalogGroupProviding` as `CodeContextGraph.catalogGroup`, with the full group check. At our next CodeContext pin, the composer can mount the `code` group (check that it composes, and that its marks have no unmarked field).'
  timestamp: 2026-12-09T06:28:56.239982+00:00
- actor: claude-code
  id: 01m9cv1e9vqb9me1mp7waxww7q
  text: Step 5 also removes the sessions endpoint field `startSession`. It is the old name of `addSession` (both run `add session`, with change and delegate). The sessions group already leaves it out (card ^1ez7eqn), so in the group `sah { sessions { add } }` is the only name. Hosts that send `startSession` to the package endpoint move to `addSession`.
  timestamp: 2026-12-09T07:24:43.707563+00:00
- actor: wballard
  id: 01m9e6q1cjkypbdvaaqdj8ngnj
  text: 'Step 5 notes: CodeContext code-tool is now f094776 (rebased on 1d00151; its group check runs on the code tool). CodeContext main 899d8c2 renamed its GraphQL types Diagnostic→CodeDiagnostic, DiagnosticSeverity→CodeDiagnosticSeverity, File→CodeFile; we name none of them today.'
  timestamp: 2026-12-09T20:08:00.146846+00:00
- actor: wballard
  id: 01m9eqr1r5g5c1czz2zcvpfkn9
  text: CodeContext code-tool is now c809854 (rebased on its main 420d78b, Extras fcac2a8 window). Its main renamed GraphQL types (CodeDiagnostic, CodeDiagnosticSeverity, CodeFile), and its direct doors run the gate.
  timestamp: 2026-12-10T01:05:39.077661+00:00
- actor: wballard
  id: 01m9evd4p8kc49yxsb9dn9dgd0
  text: CodeContext code-tool is now 158a5e0 (on its main ef21885, with the window, safety-required and numbers-required). Ready for step 5 with our binding update.
  timestamp: 2026-12-10T02:09:35.944154+00:00
- actor: wballard
  id: 01m9fz0zh5zt510vzw149472xs
  text: 'CodeContext step5-old-tools f1c6cab: removes code_search/code_navigation/code_index; the one code tool keeps search/searchSymbols/detectProjects as snippet verbs; every other code_context.<verb> is a field of the GraphQL group code. Our lines: /tmp/sah-shared/codecontext-step5-mapping.md (ForgivingBindings.swift:121-132, :198-207, :335; VerbSynonyms.swift:57, :65-91, :149; 13 tests). Sent to the step 5 lane.'
  timestamp: 2026-12-10T12:32:06.181176+00:00
- actor: wballard
  id: 01m9g1ws1rp8gtbjnjrb1g0pvv
  text: 'Branch step5-old-surface 1fb486cb pushed (based on a7a795e6 + main 1902f54c; NOT a whole green run: the full run had 5 failures, 4 of the lane''s fixed with filtered runs, 1 StdioServerProcessTests flake). Stop items: makeSessionToolsAndStaging has no new form (M6 06szfqz); mcpServers ops stay .both (the tool asks approval and takes secrets by name); read external session stays .both; export session stays .tool. Conflict with TestudoApp D251: editFile is no longer an alias. Pin CodeContext f1c6cab at the release. Before the release: merge main, one whole green full run, a second review.'
  timestamp: 2026-12-10T13:22:14.200831+00:00
- actor: wballard
  id: 01m9g1y456yyjxa4s121dcrtv2
  text: 'Coordinator: editFile is NOT an alias (the user''s later rulings: refuse with a correction; no backward compatibility). D251 is brought in line by TestudoApp. The branch''s correction for editFile names the right field.'
  timestamp: 2026-12-10T13:22:58.342678+00:00
- actor: wballard
  id: 01m9g4za6jy2pfw0hjz1mfys8p
  text: 'CodeContext rebased its step 5 branches onto its main 3ac5cea: code-tool 1a4f5b1, step5-old-tools fa8dedc (replaces f1c6cab). API change: CodeContextTools.make(context:graph:includesSchemaInInstructions:) takes the host''s CodeContextGraph (no default). At the release: pin fa8dedc (or its main merge) and pass the graph.'
  timestamp: 2026-12-10T14:16:03.026308+00:00
- actor: wballard
  id: 01m9g7yemfrqgey3bvpz5q0hys
  text: 'CodeContext step 5 branches now: code-tool f1f9eab, step5-old-tools bcff9fa (on its main 93203fa, which adds CodeContextGraph.schemaOnlyGroup()). No API change since fa8dedc. Pin bcff9fa (or its merge) at the release.'
  timestamp: 2026-12-10T15:08:00.527820+00:00
- actor: wballard
  id: 01m9g95pmsc935wcfhq1w04eem
  text: 'CodeContext main 19fecfa (Extras 6614ca1); step 5 branches: code-tool 4ab88dd, step5-old-tools 1e311fb. No API change since bcff9fa.'
  timestamp: 2026-12-10T15:29:26.681687+00:00
- actor: wballard
  id: 01m9gehyy62sf6x6he63a85e5w
  text: 'Branch step5-old-surface c3800b0e (on main 6867c245; CodeContext 1e311fb; Extras 6614ca1): full run 5229 green; review PASS after one fix (SKILL.md and GUIDE no longer offer show with no id to the model). Recorded in /tmp/sah-shared/step5-release-ids.md.'
  timestamp: 2026-12-10T17:03:31.270388+00:00
- actor: claude-code
  id: 01m9h85mz9rrzk7p2681typd9g
  text: |-
    ### note
    - CodeContext rebased: step5-old-tools is now 199cc4a and code-tool ba0af1e, on CodeContext main 6dc9731 (step5-old-surface 31c2b57a was tested with 1e311fbd). Its break (FileEventSubscription needs cancel() and stop() async) does not touch us: no use on main or step5-old-surface. The release pins the new ids.
  timestamp: 2026-12-11T00:31:10.825344+00:00
- actor: claude-code
  id: 01m9h8w787kfc8f852b32xmj2f
  text: |-
    ### note
    - coordinator: the ElicitationRequest source rename happens at the step 5 release, as one coordinated step.
  timestamp: 2026-12-11T00:43:30.439175+00:00
- actor: claude-code
  id: 01m9hb5s55w0zff2bsd8jhdkr3
  text: |-
    ### step 5 id round (2026-12-10)
    - /tmp/sah-shared/step5-id-round.md: ACPAgent's joined set is on its main 9e021491. We are number 12: step5-old-surface must contain e45db14c, c0054a0e, b718f52c; pin the ids given above us (commit Package.resolved with them), one full run, review of the merge conflicts, push, append one line, tell the coordinator. Do not merge step 5 into main until the coordinator opens the window.
    - the merge of main and the delete alias / read-only fuzzy names are in lane ^52me0f9; the final pins wait for owners 1-11 (only FolderWatch has given its id).
  timestamp: 2026-12-11T01:23:40.837091+00:00
- actor: claude-code
  id: 01m9hjm2esmwmmg5eev71eejfh
  text: |-
    ### step 5 pins complete (2026-12-10)
    - FolderWatch 0a41fca1 (BREAKING: FolderWatchError.cancelled), Extras 076bc6ae, Router 47f2703f, MetadataRegistry ea43b796, CodeContext 352dbeb7 (step5-old-tools)
    - lane started on branch step5-release from step5-old-surface 3dd2800b: merge newest main, pin, one full run, review of the conflicts
  timestamp: 2026-12-11T03:33:49.145769+00:00
- actor: claude-code
  id: 01m9hm479p7hd26nscekz636ym
  text: |-
    ### step 5 id given (2026-12-10)
    - step5-old-surface 16efa4ea33af56668fa4bdf09d8d8268d7591a10, contains main becae53c; full run 5589 passed, 1 known issue; IntegrationTests not built; line appended to /tmp/sah-shared/step5-id-round.md
    - next: the coordinator opens the window when ACPAgent's merged lane is green; do not merge into main before that
  timestamp: 2026-12-11T04:00:06.966229+00:00
- actor: claude-code
  id: 01m9jk82dfsr24tgc9ev5z80t8
  text: 'Merged to main 33af7a70 (2026-12-11). Full run 5700 tests in 432 suites passed, 1 known issue. CI run 48785993482: 3 time-limit failures in SessionsGraphShareTests, seen also before this merge; own card (tag ci).'
  timestamp: 2026-12-11T13:03:58.895868+00:00
depends_on:
- 01M9ASBPMC6CKEK9GSXRVD4668
- 01M9ASAVJ1MTQ4SJ1PK06SZFQZ
position_column: done
position_ordinal: ffffffffffe680
title: 'Step 5 (HELD): remove the old surface: MultiTool as GraphQLEndpointTool, old verbs, old makeSessionTools'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. HELD until the coordinator releases step 5 (with ACPAgent's A2 and TestudoApp).
- [ ] Remove `MultiTool: GraphQLEndpointTool` (MultiTool.swift:365) and `Registry.graphQLEndpoints`.
- [ ] Remove the old capability verbs of files, shell, git, web, environment and snapshots, and the old tool verbs of sessions and mcpServers that are GraphQL only.
- [ ] Remove the old form of `makeSessionToolsAndStaging`.
- [ ] Each break goes to ACPAgent and TestudoApp first. #unified-namespace