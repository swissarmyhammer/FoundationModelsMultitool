---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9nf99qqy9jp45r3bxgnea6v
  text: 'Implemented on lane-find (commit 53f8836e). SearchNames (new) holds the shared verb/find constants. files: find removed from glob, added to the search row (glob keeps its own name); shell and web tables gain find; sessions keeps find and code mode gets the bare tools.sessions.find; mcpServers gets a VerbSynonyms row so tools.mcpServers.find works. Endpoint stays strict (searchSessions only; Extras GraphQLNameRules is untouched, as the lane brief scoped tool door and code mode). RED run before the change: shell/web find at the door gave nil, and code mode find === search was false for mcpServers, sessions, shell, web. Tests: FindAliasTests (door, no-search nouns, glob, code mode).'
  timestamp: 2026-12-12T15:52:28.151820+00:00
position_column: done
position_ordinal: ffffffffffff9180
title: find is an alias of search on each noun of Multitool
---
## Why
- Order of the user (2026-12-07): "find" is a universal alias for "search" on each noun. In the tool `find <nouns>` is `search <nouns>`, and in the endpoint `find<Nouns>` is `search<Nouns>`.
- This order replaces the decision of 2026-12-06 on card 01M95X10B89E0APB4TX7CWG7PE (done), which kept the two sides different. The comment at `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionNames.swift:28-40` says "Do not make the two sides the same". That text changes with this card.
- Verified on origin/main 4dca9278.

## The rows
Paths are below `Sources/FoundationModelsMultitool/Capabilities/`.
- sessions, tool: `find` is `search sessions` (`Sessions/SessionNames.swift:41`). Correct now.
- sessions, endpoint: `findSessions` is the list `sessions`, because FoundationModelsExtras reads `find` as a general list verb (`Sources/FoundationModelsExtras/GraphQL/GraphQLNameRules.swift:45`, `"find": .plural`) before the aliases of the endpoint. It must be `searchSessions`. This needs a change in Extras: the main session sends it to the Extras peer, and this card waits for it.
- files, tool: `find` is `glob` (`Files/FileNames.swift:66`), and `search` is `grep` (`:69`). The files have no search of the contract (`:102-112`). The main session decides: `find` goes to `grep` (the search of the files), or the files are a stated exception.
- mcpServers and snapshots: no search. The main session decides if the order needs a search there, or if `find` gives a corrective that names the list.
- New endpoints: `tools.shell.grepHistory` and `tools.web.search` are searches. Each gets `find` in the tool and in the endpoint (shell card and web card).
- Discovery: `Sources/FoundationModelsMultitool/Discovery/VerbSynonyms.swift:68` has `find` with `search`. Verify that it agrees.

## Siblings that read this
- FoundationModelsExtras: `GraphQLNameRules.swift:45` (the change), and the other packages that use it (Agents has `findAgents` as an alias of the list, per the audit).
- No file on origin/main of a sibling sends `findSessions` (git grep, 2026-12-07). Thus the change of its meaning breaks no caller.

## Work
- [ ] Send the decisions to the main session: the files, mcpServers and snapshots. Wait for the answer.
- [ ] Send the Extras change through the main session. Write the id of the Extras card here.
- [ ] Make `find` an alias of `search` in each alias table of Multitool, on the two sides.
- [ ] Change the comment of `SessionNames.swift:28-40`.
- [ ] Add a test over each noun: `find` and `search` give the same result in the tool and in the endpoint.

## Acceptance
- [ ] On each noun with a search, `find` in the tool and `find<Nouns>` in the endpoint give the same result as the search.
- [ ] Each noun with no search has a stated decision of the main session.
- [ ] A test fails when a new search has no `find`.