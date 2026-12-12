---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9czythdwg1140f5ww6m8x3d
  text: |-
    UNBLOCKED: Router ^jxb7pnx is on Router main 68fce5f0.
    API: `RouterSessionDirectory.messages(of id: ULID, after: UInt64? = nil, first: Int) async throws -> SessionMessagePage`, which gives `messages: [SessionMessage]` (each with `isRead` and `deliveryNumber`) and `hasMoreMessages: Bool`.
    - Read AND unread messages, in delivery-number order. `after` is an exclusive keyset on the delivery number.
    - `first` below 1 throws `PageError.pageSizeBelowOne`.
    - It marks nothing read.
    - An unknown id throws `SessionDirectoryError.unknownSession`.
    - It gives NO count, so `total` stays null unless a count is cheap.
    - The session directory protocol may need this method, or `Query.messages` must reach the Router directory; check how the sessions endpoint reads the inbox today.
  timestamp: 2026-12-09T08:50:40.813636+00:00
position_column: done
position_ordinal: ffffffffff8b80
title: Query.messages gives read and unread messages (after Router ^jxb7pnx)
---
After the Router's card ^jxb7pnx: a public page of a session's messages, read AND unread, in delivery-number order, with an `after` keyset and a count. Each item carries `isRead` and `deliveryNumber`, and it marks nothing read; it reads the ledger.
- [ ] Pin the Router commit that has it.
- [ ] `Query.messages` reads that page: read and unread, with the `isRead` key in the filter (for example `is:read`, `not:read`), and `total` from the Router count.
- [ ] The tests keep the cursor through a read mark and a new message; a page of read messages; the mark stays `read session`.
#sessions