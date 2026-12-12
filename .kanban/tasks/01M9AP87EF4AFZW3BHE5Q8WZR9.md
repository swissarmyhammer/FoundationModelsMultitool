---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9fxn6pw1szj8r6pxjmgm2fn
  text: 'BLOCKER for the step 5 lane (branch step5-old-surface edits this file). Review finding, word for word: Sources/FoundationModelsMultitool/Resources/skills/sessions/SKILL.md:165, 187, 228, 239, 242 each say "The default is 10." for the limit / turns parameters, which SessionsToolInput.defaultPageSize (= ListPaging.defaultSize) backs. This is an own copy of the number. The step 5 lane must fix it. Also open, on branch sessions-search-b2 (B2 removes them): SessionSearchRequestReader.defaultSearchLimit = 20 and ExternalSessionSearchResult.maximumCount = 20. Branch card-5q8wzr9 (9433dbc7) does the rest; review PASS for the code.'
  timestamp: 2026-12-10T12:08:11.740866+00:00
- actor: wballard
  id: 01m9g2twbnvdym7y48w79z07c0
  text: 'The ListPaging.defaultSize part is on main aa8d3c99 (full run 5338). Left: the SKILL.md copies of 10 (step 5 lane edits that file) and defaultSearchLimit/maximumCount (gone on sessions-search-b2).'
  timestamp: 2026-12-10T13:38:40.629292+00:00
position_column: doing
position_ordinal: '9580'
title: Each list takes the one standard page parameters of Extras ListPaging (default 10, no maximum)
---
User rule (2026-12-08, through the coordinator): "remember pagination is a parameter and should be standardized. ten was suggested as a default, not a fixed number so agents can ask for more."

The standard is Extras `ListPaging` (Sources/FoundationModelsExtras/Paging/ListPaging.swift) and `GraphQLPage`: a tool takes `limit` and `cursor`; GraphQL takes `first` and `after`; the default is `ListPaging.defaultSize` (10); a caller can ask for more; there is no maximum of our own; a size below 1 gives the shared corrective.

Places on main e801a556 that differ:
- [ ] `SessionSearchRequestReader.defaultSearchLimit = 20` (Capabilities/Sessions/SessionSearchRequestReader.swift:83): use ListPaging.defaultSize.
- [ ] `SessionsToolInput.defaultPageSize = 10` (SessionsToolInput.swift:348), `Git/Commit.swift:172` and `Git/Log.swift:172` `defaultLimit = 10`, `ShellState.defaultGrepResultLimit = 10`: our own copies of the number; use ListPaging.defaultSize.
- [ ] The files GraphQL list takes `limit` (FilesGraphSchema.swift) and the sessions GraphQL list takes `limit` (SessionsGraphSchema.swift): use `first` and `after` (GraphQLPage). The pages of Query.files and Query.sessions are cards 01M98QZ8DYPXPNPG8R693TYABS and lane E; do it there if they come first.
- [ ] Check each list for a cap of our own (a `min(…, max)`) and remove it.
- [ ] Each break goes to ACPAgent and TestudoApp with its old and new line. #tool-consistency