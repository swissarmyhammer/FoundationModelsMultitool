---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n40k2zhr56cmx45dayrpmj
  text: |-
    Lane lane-paging, status of each box.
    1. search tools: DONE (commit 01618b54). `searchTools` takes limit and cursor, default 10, no maximum, a cursor that names the last function (a new function between two calls moves no function of the next page), a page cut by the budget with the cursor of the first cut function, INVALID_PAGE_SIZE / INVALID_CURSOR. Tests: SearchToolsPagesTests (default 10, a given count, a count over the page, cursor, a new function between two calls, the budget, below 1, a bad cursor, a cursor of another task). `MultiTool.nearestMatches` (the `.prefix(defaultSize)` of MultiTool.swift) is not a list: it is the "Did you mean" hint of an unknown `docs()` name, and it states how many it hides; it stays.
    2. FileNames.swift stale row/comment: NOT DONE, blocker. The row `Operation(verb: "list", toolVerb: "list", field: nil)` is not stale: `list files` is a live operation (ListFiles, exposure .both), the row feeds the synonym row of `files.list` (ls, dir, listDir, readDir, lsDir, listFolder, allFiles) and `aliasVerb`, and the comment is accurate (`Query.files` gives the tree below a folder, `list files` gives the entries of one folder). Removing the row makes `tools.files.listDir({path})` fail, a call from a real run (ContainedVerbCallTests), and breaks FileNamesTests and FilesAliasTests. Needs a decision: either the card means to remove the `list files` operation itself (a larger step, with its aliases and tests), or the box is dropped.
    3. mcpServers env shape: DONE as a stated exception (commit 01618b54): the endpoint descriptions say that each env value is an object with a name and a value and that the tool takes NAME=value text; a test adds one server through each form and compares the stored env. The group check has no shape check and passes.
    4. `read inbox` known issue: STAYS, with the reason. Card 11dp6ew is done only on the endpoint side: the coordinator decision D1 (2026-12-08) is that `read inbox` is an alias of the message read until ACPAgent and TestudoApp have moved, and that its removal then has its own card, which did not exist: it is now ^5w4gapn. The test comment and the known-issue text name that card.
  timestamp: 2026-12-12T12:35:28.479108+00:00
- actor: claude-code
  id: 01m9n4g2fdjgnhz1gpgzf74ngq
  text: |-
    ### implement - changed (with the box FileNames blocked)
    - evidence: commit 54f01568 (the id in the comment above, 01618b54, is from before a squash of a fixup). Full run of the final head e426e0e4: 5792 tests in 441 suites passed, 1 known issue (read inbox, stated), no warning of the package.
    - the open box: FileNames.swift row/comment, see the comment above (a decision is needed).
    - next: /review
  timestamp: 2026-12-12T12:43:55.757655+00:00
position_column: done
position_ordinal: ffffffffffff8880
title: search tools gives pages of 10 with a cursor; small leftovers of the sweep (stale files row, mcpServers env shape)
---
From the sweep of 2026-12-12 (cards 9w21dqj, 4kghy8r, 2cmph0n, jydbdhv).

- [ ] `search tools` (Discovery/SearchToolsTool.swift:125-131) takes limit and cursor and gives a page of 10 by default; MultiTool.swift:1829 only does a .prefix(defaultSize). Tests: default 10, a given count, cursor, a new item between two calls.
- [ ] FileNames.swift:40,48: the comment and the row `Operation(verb: "list", ..., field: nil)` are stale: remove.
- [ ] mcpServers: tool `env` is [String] and the endpoint `env` is {name value} objects (MCPServersGraphSchema.swift:324): fix or state it as an exception in the group check.
- [ ] `read inbox` known issue in SessionsConformanceTests.swift:35 (card 01M98NHYXFFSG17Z78911DP6EW): close it or say why it stays.

#sweep