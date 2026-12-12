---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99crtnrfty0m850nwpnx2r4
  text: |-
    ### The fix is in Multitool, lane E (2026-12-07, Router session through the coordinator)
    - The cursor of external sessions is position-based in OUR code: `Capabilities/Sessions/SessionsGraphExternal.swift` and `SessionsToolExternalOperations.swift`. Make it a key cursor with the list identity of Extras 0931d31 (`PageList`, `PageCursor(id:orderValue:list:)`), as the other pages: the order value is `displayDate`, the id is the path of the row.
    - This card is now in lane E (the pages). The first box (ACPAgent) is only needed if the host keeps a place cursor of its own; read the host API when the lane starts.
    - The test: add and remove an external session between two pages; no row is lost or given two times; a cursor from before the change gives INVALID_CURSOR one time.
  timestamp: 2026-12-07T23:17:38.104759+00:00
- actor: claude-code
  id: 01m9b01e4v3hrdah2brb3q1mac
  text: 'ACPAgent card 0xrs2jj (2026-12-08): the external session index will cut pages with Extras `ExternalSessionQuery.pageRequest()` and `ListPaging.page`. A query with no `limit` gives `ListPaging.defaultSize` items and a `nextCursor`; the cursor becomes the shared `PageCursor` text, not an offset. Our `externalSessionQuery(for:)` (SessionsToolExternalOperations.swift:850) already passes `limit` (`SessionsToolInput.listLimit`) and the cursor through unchanged, and `Query.externalSessions(first:after:)` pages. When ACPAgent sends its id: check that each test and caller that reads all external sessions follows the cursor (SessionsToolExternalOperations.swift:270-277 reads a whole list, then parts), and that no code reads the cursor as an offset.'
  timestamp: 2026-12-08T14:13:37.563163+00:00
- actor: wballard
  id: 01m9fwnydd25kn83hvj6bhrk8z
  text: 'ACPAgent: its host cursor names the last row (a9282f06, date + path via Extras ListPaging.page). Two tests that change the list between pages are on ACPAgent lane/cursor-b2 472b7567 (from watcher/one). Our second box can now be done against that id.'
  timestamp: 2026-12-10T11:51:07.437078+00:00
- actor: claude-code
  id: 01m9n40mhz6r46wj11hbsw3zh0
  text: 'Lane lane-paging (commit d2ca84b2): the Multitool half. The fake `FakeExternalSessionHost` with `cursorNamesLastRow: true` now pages as the real host of ACPAgent (ExternalSessionIndexSupport.swift: pageDate in milliseconds from displayDate, then pageID = the path, both descending; the cursor names the last row by that pair; the next page starts at the first row after it). Three new cases in SessionsPageSizeTests over it: the row of the cursor goes away between two pages, a row before the cursor goes away, an older session gets a new record and goes to the start: the second page loses no row and repeats no row of the first. The ACPAgent half (the host cursor holds the date and the path) is in ACPAgent main since the cursor of ExternalSessionIndexSupport.swift (read only here); the box of the real host type stays for a test in ACPAgent or in TestudoApp, because Multitool has no dependency on the host type.'
  timestamp: 2026-12-12T12:35:29.983297+00:00
- actor: claude-code
  id: 01m9n40sfzntbre11ty8kmskbp
  text: 'Correction of the comment above: "in ACPAgent main" is not checked. What I read (read only) is the checkout of ../FoundationModelsACPAgent, whose ExternalSessionIndexSupport.swift has `pageDate` and `pageID` with the order of `LocatedExternalSession.pageOrder`; whether it is on the main of ACPAgent is for the coordinator to confirm.'
  timestamp: 2026-12-12T12:35:35.039298+00:00
- actor: claude-code
  id: 01m9n4g47bmrpnv068j2qrtz4f
  text: |-
    ### implement - changed
    - evidence: commit e426e0e4 (the id d2ca84b2 above is from before a squash of a fixup). Full run of the final head: 5792 tests in 441 suites passed, 1 known issue (read inbox, stated).
    - next: /review
  timestamp: 2026-12-12T12:43:57.547581+00:00
position_column: done
position_ordinal: ffffffffffff8980
title: The cursor of list external sessions must name the last row, not its place (ACPAgent)
---
From box `SessionsToolExternalOperations.swift:213` of card 01M96RTSA310CA972S1P0JA6SB.

The cursor of `list external sessions` (and of `externalSessions` of the endpoint) is the cursor of the host. `ExternalSessionPaging` of ACPAgent (`ExternalSessionIndexSupport.swift`) makes it from the PLACE of the next row, and the order is `displayDate`. Failure: a file is removed between two pages, so one row is never shown; or an older session gets a new record and goes to the start, so page 2 shows the last row of page 1 again.

- [ ] ACPAgent: the host cursor holds the date and the path of the last row; the next page starts after that row (sent to the coordinator 2026-12-07).
- [ ] Multitool: when ACPAgent has it, a test with the real host type (or a fake that keeps the place cursor) that adds and removes a session between two pages. Today `SessionsPageSizeTests` uses the fake option `cursorNamesLastRow`, which proves only the pass-through. #blocked-external #sessions