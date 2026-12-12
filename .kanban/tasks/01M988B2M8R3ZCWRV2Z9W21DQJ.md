---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98a9bhfxyqm501yjqmfbj85
  text: |-
    Pagination audit of 2026-12-07 (Multitool 80cbc5be, verified on origin/main 4dca9278). The order of the user of 2026-12-07 is in the contract, TestudoApp f06aadeb: in the tool `limit` and `cursor`, `nextCursor`, the one cursor form of Extras, `INVALID_CURSOR` for a bad cursor, one code for a bad count.
    - The endpoint side of each list and search is now card 01M98A8HVE0Z6WPPV6E1FF5WEC. That card has the 34 rows with file and line. The tool rows of this card are its rows 1, 2, 3, 4, 18, 21, 26 to 37.
    - Rows not in the list of this card: `read inbox` (each unread message, `Capabilities/Sessions/SessionsToolOperations.swift:194-217`), `tools.snapshots.list` (`Capabilities/Snapshots/ListSnapshots.swift:51-55`), `tools.git.status`, `tools.git.branches`, `tools.git.changes`, `tools.environment.variables`.
    - `tools.shell.grepHistory`: the default 10 is at `Capabilities/Shell/ShellState.swift:756` (used at `:782`). A `limit` below 1 gives no match and the true `total`, with no error.
    - `tools.web.search`: the audit did not decide if the providers permit a cursor.
    - A bad count has five different results today (an error code, a clamp, an empty result, a corrective text, a `correction`). The order wants one code.
    - The verbs with no endpoint (git, shell, web, environment, list files) get the endpoint page on cards 01M98A3KTCYXXTF03860W0TJ81, 01M98A4AH77WS3VATNHZ36S2CR, 01M98A4N37WCJ03QF9BYTTFSW1, 01M98A50TKEVK15XPJF2TVP20W and 01M98A6YXKC8Z8RDCRG4KGHY8R.
  timestamp: 2026-12-07T13:14:59.503140+00:00
- actor: claude-code
  id: 01m98ecxykqpazxrp6k856vnjf
  text: |-
    ### Orders of the user (2026-12-07): the page size is a parameter
    - "git and shell -- the number to include in a page -- make sure it is a parameter with the default 10".
    - "same for search really -- the page size is a parameter with a default in all cases so an agent can ask for a bigger page if it wants it".
    - Rule: each list and search has `limit` (alias `first` in a tool, `first` in an endpoint) with the default ListPaging.defaultSize of Extras (10); no maximum, no clamp; a size below 1 is INVALID_PAGE_SIZE. The one exception is web.search (a count, no cursor).
    - Places that break the rule on main 7c6a378f: Log.defaultLimit and Commit.defaultLimit (own 10s, no alias first, a correction in place of INVALID_PAGE_SIZE); git.branches, git.status, git.changes and git.diff (no pages); shell grepHistory defaultGrepResultLimit (own 10, no cursor); listCommands (to verify); the endpoint searchSessions default 20 (SessionsGraphSearch.swift:299) and SessionTranscriptSearcher.maximumCount 20 (a clamp, public); searchTools with no limit gives each entry (SearchToolsTool.swift:183, :235); files glob cap 10000, grep and list with no page.
    - In work: git and shell on shell-pages. Next: the endpoint search and maximumCount, searchTools, then files.
  timestamp: 2026-12-07T14:26:50.963143+00:00
- actor: claude-code
  id: 01m9dyk224s02n6eecrdkmtsqt
  text: Extras step 4 (our branch `extras-step4` 0d7d35bd) removes `GraphQLCatalogConformance.problems(tool:endpoint:)`, so the known issue "limit takes no first" is no longer in a test after the step-4 window. This card stays open; the fix needs its own test.
  timestamp: 2026-12-09T17:46:01.156211+00:00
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