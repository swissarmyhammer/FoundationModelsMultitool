---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9nj4tfdg780gs4jekbc2stv
  text: |-
    ### implement — changed
    Removed tool op `read inbox` (ReadInbox), its noun table, Query.inbox + args, group field, text (emptyInbox, inbox(of:)->messages(of:)), skill/GUIDE/goldens text, SessionsConformanceTests known issue, SessionsPageSizeTests inbox exception. A call of `read inbox` gets a corrective (retired op in SessionsPayloadReader) naming `messages` with `not:read` and `edit message` (updateMessage) with `upTo`; it reads/marks nothing. Correctives for unknown message ids now name the `messages` field. ACPAgent/TestudoApp must: read via graphql `{ sessions { messages(sessionId:, filter: "not:read", first: 10, after:) { items {..} nextCursor } } }` and mark via `mutation { sessions { updateMessage(input:{id, sessionId, read:true, upTo:true}) { id } } }` (endpoint: Query.messages(filter:"not:read", first:, after:) + updateMessage); no call of `inbox` / `read inbox` / tools.sessions.readInbox. Commit 12911657. Full run on merged head: 5099 tests, 398 suites, passed.
    step: implement
    outcome: changed
  timestamp: 2026-12-12T16:42:27.181531+00:00
position_column: done
position_ordinal: ffffffffffff9a80
title: Remove `read inbox` and `Query.inbox` when ACPAgent and TestudoApp have moved to `messages` (pages of 10 with `not:read`)
---
From the lane of ^7pwgsht (2026-12-12). The decision of the coordinator on card ^11dp6ew (2026-12-08, D1): `read inbox` stays an alias of the message read until ACPAgent and TestudoApp have moved; then it goes on its own card, and no old form stays. This is that card.

- [ ] ACPAgent and TestudoApp read the unread messages through `Query.messages(filter: "not:read", first:, after:)` (pages of 10 with a cursor) and mark through `updateMessage`; no call of `inbox`.
- [ ] Remove the tool op `read inbox` (`ReadInbox`) and `Query.inbox`; a call of `read inbox` gets a corrective that names `messages` with `not:read` and `edit message` with `upTo`.
- [ ] Remove the known issue `SessionsConformanceTests.readInboxIsAStatedName` and the stated exceptions of `inbox` (no default size) in `SessionsPageSizeTests`.
- [ ] The texts that name `readInbox` and the field marks of `Query.inbox`.

Why `read inbox` and `Query.inbox` give each unread message today: `read inbox` reads and marks the whole inbox, so a page of 10 would mark messages that the caller did not see; `Query.inbox` is its non-marking mirror. The pages are `Query.messages`. #tool-consistency #break