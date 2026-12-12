---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9dvvnqkxfmdzmhd9d094z2w
  text: 'Done on main 4e435bc6 (full run 4995 tests; review PASS). The cause was the test: it cancelled before the fetcher had the response, so correctly no body file existed. The fetcher-delegate stop reproduced 0 files. The test now cancels after its own event, the `.body` file in the page folder, through a kernel folder watch (`FolderEntryWatch`, test target) with no clock. There is no code fault and no API change. Note: under full load the test took 52.8 s against 0.05 s alone, because the suite time limit counts from the run start (note 36); that is the scheduler, not this gate.'
  timestamp: 2026-12-09T16:58:17.715485+00:00
position_column: done
position_ordinal: ffffffffff8f80
title: WebFetcherTests "a cancel ends the download of a body that never ends" depends on time
---
It failed in the EditMatch lane's full run on a90d030c (WebFetcherTests.swift:195): it found 0 `.body` files where it expects 1, after 58.6 s. No web file changed, and the same test passed in that lane's run before the merge and in the web lane's runs. A test that passes or fails with the load waits on something that is not a gate.
- [ ] Find the wait: the body file is made after the response arrives, and the test may look for the file before the fetcher has made it, or the endless stub body may not reach the fetcher in time under load.
- [ ] Gate it: the test waits for an event (the file made, or a fetcher event), never for a time; the 60 s limit is not the gate.
- [ ] Show it deterministic with a reproduction under load (the full run, or the suite next to heavy suites).
#web #tests #bug