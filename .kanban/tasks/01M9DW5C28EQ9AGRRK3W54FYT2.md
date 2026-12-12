---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9dx66b7hzhzz6m3qjntgagr
  text: |-
    BLOCKED: CodeContext main 9d838bf does not build on Extras step4, so our package cannot build. I asked CodeContext for a step4 branch. The work so far is a WIP commit on `extras-step4` (not pushed):
    - 55 sites state `exposure:`; the values are not final yet;
    - the three old checks are removed; the tool-to-endpoint name check moves to `operationFieldProblems`.
    Decisions: Shell, Web and IntegrationNotes are `.tool`; the others come from the probe facts. Five step4 findings went to Extras (the descriptor default, unused parameters, stale docs, the NotesTool example, and `.both` with no field).
  timestamp: 2026-12-09T17:21:30.983109+00:00
- actor: claude-code
  id: 01m9dyh3en6hj1kw08gqt9g9rt
  text: 'At the window, pin CodeContext main 1d00151: the same API as d5c109e, with only a shared @Guide text refactor, 17fe10b. Pin Extras step4 5508d16, or its merge on main.'
  timestamp: 2026-12-09T17:44:57.045130+00:00
- actor: claude-code
  id: 01m9dyk47g24w70cj84vn4k4hk
  text: 'READY: branch `extras-step4` is at 0d7d35bd. It contains main c4387c7a. The full run passed 4999 tests (3 known issues), the IntegrationTests build passed, and the review gave PASS. Exposures: 44 `.both`, 11 `.tool`, and no new `.graphQL`. The three old checks are deleted; the group checks cover them. The pins are saved at scratchpad/extras-step4.Package.resolved. At the window: pin Extras'' step4 merge and CodeContext 1d00151, merge main, make one full run, and push.'
  timestamp: 2026-12-09T17:46:03.376076+00:00
- actor: wballard
  id: 01m9e6pet1632494rvgtsha9n8
  text: Done on main 0d7d35bd (Extras 96d8a91, CodeContext 1d00151; full run 4999 tests).
  timestamp: 2026-12-09T20:07:41.121411+00:00
position_column: done
position_ordinal: ffffffffff9480
title: 'Extras step 4: each @Operation names its exposure; the tool/endpoint check moves to the group check (named break)'
---
From Extras (step 4, Extras 95c33da on branch `step4`). This is a NAMED BREAK: merge only at the coordinator's window.
- `@Operation` REQUIRES `exposure:` (.graphQL, .tool or .both), and `OperationDefinition.exposure` has no default. Our 55 sites are in /tmp/sah-shared/extras-step4-breaks.md, section A "FoundationModelsMultitool" (sources and tests).
- `GraphQLCatalogConformance.problems(tool:endpoint:...)` is removed. Our uses: FilesConformanceTests:111, MCPServersCatalogTests:105 and SessionsConformanceTests:80. Move each check to the group check (`GraphQLCatalogGroupConformance`), or delete it when the group check already covers it.
- [ ] Choose each exposure from the facts: an operation that both the tool and the endpoint serve is `.both`; a declared GraphQL-only operation is `.graphQL`; a tool-only verb is `.tool`. State the rule in the commit.
- [ ] Pin Extras step4 95c33da (or newer) on the branch.
- [ ] The IntegrationTests package builds here.
#break #extras