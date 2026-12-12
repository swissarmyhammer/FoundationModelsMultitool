---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9dj4a6hnt2vsy5z7a4d1qp7
  text: |-
    Done on BRANCH `drop-mark-copy` 0e15393a (pushed; full run 4971 tests on 4f19ac2d, then filtered runs; review CLEAN). Our copy of the selections is gone, and Extras 9fcac02 gives them.
    HELD for TestudoApp's step B: the Extras pin includes 08471c9, which refuses the old `EmptyTrashInput`. So the sessions `emptyTrash` input became `EmptyTrashSessionsInput`, a break of TestudoApp. It merges with `sessions-list-page` and Part B in that one window.
  timestamp: 2026-12-09T14:08:15.057025+00:00
position_column: done
position_ordinal: ffffffffff8e80
title: Drop our copy of the mcpServers update selections (Extras 9fcac02)
---
Extras main 9fcac02: `derivedFieldMarks` joins the contract's op strings to the tool's op strings by their words (`tag mcpServer` = `tag mcp server`), and builds the standard update selections (tag, untag, enable, disable) with the tool's own spelling. The keys are public: `GraphQLInputSelection.addTagsKey`, `.removeTagsKey`, `.enabledKey`.
- [ ] Pin Extras 9fcac02 or newer.
- [ ] Remove `MCPServersGraph.markSelections` (our copy) and the local key constants; the derived selections come by themselves. Sessions: use the public keys, if it still names them.
- [ ] The existing gate tests stay green, unchanged: a tag-only update carries change only, and enable carries change and network.
#mcp #gate