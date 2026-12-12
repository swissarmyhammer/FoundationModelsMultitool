---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ay1sy30z27nc7dw9phz9y7
  text: 'Router answer (2026-12-08): `SessionMessage.deliveryNumber: UInt64`. It is per recipient session, starts at 1, and grows with each delivery. It is never reused, also after a restart or a read mark, and it can have gaps (use it only for order). Its order is the Router ledger''s order, which `markRead(.throughMessage(id))` uses, so "mark through the last listed one" is exact if the id of the last listed message is given. `SessionMessage` is an Extras type: the order is Extras, then the Router, then ACPAgent (it breaks ACPAgent''s memberwise init in three files), and it waits for the coordinator''s release. This card waits for all three.'
  timestamp: 2026-12-08T13:38:52.483765+00:00
- actor: claude-code
  id: 01m9ay1xre22f1p057cx9w8xpm
  text: The Router card for `deliveryNumber` is ^kps8gkh.
  timestamp: 2026-12-08T13:38:56.398138+00:00
- actor: claude-code
  id: 01m9bjjj3w3yshbkd2ryrm3bm0
  text: |-
    UNBLOCKED. Router main c44efdcc (card ^kps8gkh) with Extras main 5be1a06 has `SessionMessage.deliveryNumber: UInt64`.
    - Every message from `inbox(of:)`, `message(_:to:)` and the events carries its number, and `inbox(of:)` is in number order, so the keyset cursor can use it.
    - The router never gives the same number twice, also after a restart, a failed write or a refusal.
    - `messageQueued` comes only for a message that waits behind a running turn. For a target that is not live, it comes when that target's directory takes the file, which can be after the send returns.
    - When an idle target takes a message at once, the router sends only `messageDelivered`.
    Needs: pin Router c44efdcc and Extras 5be1a06 or later (see ^rx5m5xe: one-line test fix at SessionsToolTextLineTests.swift:145, `deliveryNumber: 1`).
  timestamp: 2026-12-08T19:37:33.052140+00:00
- actor: claude-code
  id: 01m9carj0r0f1qxvdc92s4azjk
  text: |-
    HELP CARD for foundationmodelsrouter-80 (it owns deliveryNumber). START after the marks lane ^54qhxkx is on main, because the new root field needs its mark in the same table. Branch `help/aqf5fh4`.
    Files: Capabilities/Sessions/SessionsGraph*.swift (a new `Query.messages`, a page in delivery order), the sessions golden (record it locally), and the tests.
    Acceptance:
    - `messages(sessionId, first, after)` is a page in deliveryNumber order;
    - its cursor survives a read mark and a new message;
    - the shared page codes are used;
    - `total`;
    - a mark (`read session` on the content, as the marks lane does);
    - the group check has no unmarked field.
  timestamp: 2026-12-09T02:40:15.384505+00:00
position_column: done
position_ordinal: ffffffffff8780
title: 'Query.messages: a page of messages in delivery order, with a cursor that survives a read mark'
---
From lane D (card 01M98NHYXFFSG17Z78911DP6EW, 2026-12-08). The list of messages needs delivery order AND a cursor that still works after a read mark between two pages. Today's Router API cannot give both:
- a keyset on `sentAt` is rounded to the millisecond, so two messages in one millisecond come in id order;
- an id cursor in delivery order is refused after its message is marked.
DECIDED (2026-12-08, under the 15-minute rule): the Router gives a delivery number for each message (a sequence of the inbox), and the list uses a keyset on that number with Extras ListPaging (`first`/`after`, default 10, no maximum).
DEPENDS ON: a Router card for the delivery number (asked of foundationmodelsrouter-80).
- [ ] `Query.messages(sessionId:, filter:, first:, after:) -> MessagePage`, GraphQL only (no tool verb).
- [ ] Filter: a small wrapper type for the registry's `SearchQuery.listPage`, as `MCPServerMetadata` does. Its keys are the field names of the `Message` type.
- [ ] Tests: a mark between two pages keeps the cursor; messages in one millisecond keep their delivery order. #sessions #unified-namespace