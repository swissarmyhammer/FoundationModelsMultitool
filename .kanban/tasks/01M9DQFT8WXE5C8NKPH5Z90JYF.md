---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9dvmtkbs8wq9raffbhn5zea
  text: |-
    The held branch `sessions-list-page` is at 2665d848: full run 5002 tests, review PASS.
    - Old SDL: `recentSessions(limit: Int): [Session!]!`
    - New SDL: `recentSessions(first: Int = 10, after: String): SessionPage!`
    - The cursor is a keyset (the last use, then the id, both newest first).
    - A session used between pages moves before the cursor. No session repeats. A session from a LATER page that is used during a read is not in that read; a new read from the first page gives it first.
    - Accepted: with no stored list (no cache), no cursor can do better, and the sidebar reads again on the sessions change feed.
    It merges in TestudoApp's step B.
  timestamp: 2026-12-09T16:54:33.323339+00:00
position_column: done
position_ordinal: ffffffffff9080
title: recentSessions gives pages (first/after, nextCursor, total)
---
From the registry for TestudoApp ^72spvay (a decision of the coordinator): the app's sidebar Recent section reads pages by cursor, like each list. `Query.recentSessions(limit:)` (SessionsGraphUsage.swift) gives a plain list with no cursor; with no `limit` it gives every used, unpinned session.
- [ ] `recentSessions(first: Int = 10, after: String): <page>!`, the page standard (items, nextCursor, unknownKeys, total). The `limit:` argument goes, with no alias.
- [ ] It breaks TestudoApp, so it goes on the held branch `sessions-list-page` and merges in step B with the sessions list and Part B.
- [ ] Tests: pages in the recent order; the cursor holds when a session is used between pages (state the rule); the shared page codes.
#sessions