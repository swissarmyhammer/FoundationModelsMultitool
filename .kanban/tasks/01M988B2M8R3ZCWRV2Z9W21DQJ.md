---
assignees:
- claude-code
position_column: todo
position_ordinal: '9480'
title: Each list gives pages of 10 with a cursor
---
## Why
A decision of the user (2026-12-07): "these gets should all be in nice normal pages of 10 with a cursor, like the whole universe works". It is in the contract, TestudoApp 83eb5bfb, the search section.

## The rule
- Each operation that gives a list to a model or a client gives pages of 10 items with a cursor: a list, a search, a log, a history.
- In the tool, `limit` is optional, with the default 10. The result has `nextCursor` when more items exist. A caller can give another count.
- In a GraphQL endpoint, `first` is optional, with the default 10.
- No operation gives each item, or what fits the text budget, when the call gives no `limit`.
- When a page of 10 does not fit the text budget, the one cut function applies, and the cursor is for the first item that was cut.
- A cursor is stable, and not a place number: a new item between two calls does not move a page.
- An internal Swift query (`SessionQuery.limit` nil, `ExternalSessionQuery.limit` nil) does not change.
- Not pages: the 2 context lines of `grep`, the maximum values, the attempts of the sample snippet. They stay on 01M977X9QNC5DKNCXR9WR2QBRD.

## The operations (main 498be0c5, from a read; each implementer verifies)
- `git.log`: 20 with `isCapped`, maximum 200. Branch log-skip.
- `git.commit` (its list of files): 200 with `isCapped`. Branch log-skip.
- `shell.grepHistory`: 10 with `total`, no cursor. After 01M96QQ7SVPME2E8FAPBANQVPB.
- `shell.listCommands`: to verify.
- `files.glob`: 10000 with `capped`; `files.grep`: each hit; `files.list`: each item. After the push of the other-root part of 01M96RS7X5DPXZJSSFCP0JMSGX.
- `list sessions` and `list external sessions`, tool and endpoint: each item since 2f7a4801. This part changes back to a default of 10.
- `search sessions`: 20, maximum 20.
- `list mcp servers`: each server.
- `web.search`: to verify.
- `search tools` of the discovery: each entry.

## Not lists (text in lines, to confirm)
- `files.read`, `git.show` and `git.blame` give the lines of one text. They keep their own offset and limit.

## Acceptance
- [ ] Each operation above follows the rule, with a test for the default 10, a given count, the cursor of the next page, a new item between two calls, and a page that the budget cuts.
- [ ] The goldens, the guide and the descriptions say the rule.
- [ ] The siblings that read these results are checked before a push.