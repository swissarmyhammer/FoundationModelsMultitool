---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m96xdn8ge9pxqhwz09y1rbvd
  text: |-
    ### The facts about the files watch (commit 9c0c785a, branch files-watch-test)

    What is proved:
    1. The failure of the old test is not only a problem of our code. A C program with 24 FSEvents streams and none of our code had the same failure. In some runs, no stream got an event in 12 seconds, also when the file came one second after the start of the stream. In one run, one process got no event in 75 seconds on each of its 24 streams, and three other processes got their events in less than 4 seconds at the same time. The service fseventsd used 103 percent of one CPU.
    2. With the new start of the stream, four copies of the old test ran together with 1558 tests. Each stream started and got the first call of the system. Then three of the four got no event for the new file in 60 seconds. Thus the start of the stream is not the full cause.

    What is corrected:
    1. The stream starts at the id of the newest event, and not at "since now". The system then first gives the events from that id to the moment when it is ready. This closes a possible gap at the start. It is not proved that this gap occurred in the failed runs.
    2. The release of the callback is a later step of the serial queue of the stream, so it waits for a call that is in progress. When the start of the stream fails, no call can be in progress, so the release is at once.
    3. No test waits for an event of macOS. The test gives the event to the feed through the watch that the endpoint already takes as a parameter. Other tests prove that the stream starts with the correct folder and a known id, and that the release of the watch releases the handler. The order of the start is also proved: a file that is written during the start of the watch is in the first tree.

    What we cannot correct in this code: macOS decides when it gives an event. It can be very late, or it does not come in the time that we measured. It is not proved if such an event comes later or never.

    What a client sees in that time: the `changes` subscription gives no change for a write of another program or of a verb of the model. The next event, or the next mutation of the endpoint, reads the whole tree again, and the change then has all the differences. A mutation of the endpoint does not need the watch, so its change comes at once. `Query.files` and `Query.file` read the disk for each call, so they always give the true state. The cursor does not move before the feed knows the change, so a client that reads the files again loses nothing.

    To examine if this becomes a problem for users: the verbs of the model in `tools.files` could tell the feed about each write directly, as the mutations do. Then only the writes of other programs need FSEvents.
  timestamp: 2026-12-07T00:10:54.608823+00:00
- actor: claude-code
  id: 01m96xxgv9hkthvsc8edw829gp
  text: |-
    ### review — findings
    - evidence: the check by hand of `9c0c785a~1..9c0c785a` gave 1 finding: Sources/FoundationModelsMultitool/Capabilities/Files/FolderTreeWatch.swift:111, no test covers the order of the release.
    - the product code is correct in each case that was checked. The start at the id of the newest event: the header of FSEvents says that the system gives the events after the id, then one call that tells the end. A stream that does not start: the callback is released at once, and the endpoint gets no watch. A release while a call is in progress, and a release from inside the call: a separate program did the two with no fault. An event after the release: the handler holds the tree state only weakly. An event during the first read: `rescan()` waits for the same start task, then reads the tree again.
    - the new tests can fail, by reading: the event test and the release test stop at the time limit of the suite when the event or the release does not come. The start test fails with "since now": in the separate program, the stream then kept that value after its start. The test of the first tree fails when the read comes before the start of the watch, if the cursor is read before the extra read of the event ends, which is the usual order.
    - the tests wait for no event of macOS. No other test of this repository uses an FSEvents stream or a file event source.
    - the comments say only what the card proves or what the header of FSEvents says.
    - tool rules: the five scripts of `code-hygiene` gave 0 findings on the 2 changed Swift files. I ran no build and no test of the repository.
    - open: the engine part on `9c0c785a~1..9c0c785a`.
    - next: implement the finding, then review again, with the engine.
  timestamp: 2026-12-07T00:19:34.377798+00:00
- actor: claude-code
  id: 01m96xyppmpm4snq7pbjfd03f9
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 2 files
    - test: green — swift test on 9c0c785a, 3695 tests in 308 suites passed
    - commit: 9c0c785a, pushed
    - review: findings — by hand, FolderTreeWatch.swift:111, no test proves the order of the release; the engine part is in progress on 89e1803f..605de58b
    - next: one test with a fixed order, on the branch other-root-search
  timestamp: 2026-12-07T00:20:13.140691+00:00
- actor: claude-code
  id: 01m96yatktddj8mw6ct2vw3wfx
  text: |-
    ### review — findings (the engine part)
    - evidence: `review sha 89e1803f..605de58b`, which has 9c0c785a: 0 findings (7 tasks attempted, 0 failed, 0 skipped, 4 refuted). The engine part of 9c0c785a is complete.
    - still open: the 1 finding of the check by hand, Sources/FoundationModelsMultitool/Capabilities/Files/FolderTreeWatch.swift:111. Thus the card stays in review.
    - next: implement the finding, then review only the correction.
  timestamp: 2026-12-07T00:26:50.362545+00:00
- actor: claude-code
  id: 01m96zh7j98g2ey8nz4xhnc0ka
  text: |
    ### implement — changed
    - evidence: branch other-root-search, commit d6726571. The new test suspends the queue of the watch, releases the watch, and checks that the handler stays until the queue continues. It failed with a direct release, and it passes with the release on the queue. It replaces the older test, because it also checks that the handler is released. One full `swift test`: 3714 tests in 310 suites passed.
    - next: review
  timestamp: 2026-12-07T00:47:48.809614+00:00
- actor: claude-code
  id: 01m96ztpkxnay56skpbqpd261r
  text: |-
    ### review — clean (the part by hand), the engine part is open
    - evidence: d6726571~1..d6726571, 0 findings. The finding FolderTreeWatch.swift:111 is corrected.
    - the new test fails with no correction, by reading: with a direct `callback.release()`, the handler is released at the end of the closure, while the queue is stopped, and the first check fails. The implementer also saw this failure in a run.
    - the order is fixed: the queue is stopped before the release of the watch, the value is read before `resume()`, and the last wait ends only with the release of the handler. The test waits for no event of macOS and for no time.
    - the older test is gone, and the new test also proves its rule: the handler is released at the end. The queue continues on each path, so no stopped queue is released.
    - the change of the product is only that `queue` is visible to the tests, as `stream` is.
    - tool rules: the five scripts gave 0 findings on the 2 changed Swift files.
    - not checked: no build and no test ran in this review.
    - next: the engine on d6726571~1..d6726571. The card stays in review until then.
  timestamp: 2026-12-07T00:52:59.133955+00:00
- actor: claude-code
  id: 01m96zvyn77s71vv4qxg7x3av5
  text: |-
    ### finish iteration 2 — clean by hand, the engine part is open
    - implement: changed — the test of the release order
    - test: filtered run, 851 tests passed; the full run of the branch is open
    - commit: d6726571 (other-root-search), not pushed
    - review: 0 findings by hand; the card stays in review until the engine part is clean
  timestamp: 2026-12-07T00:53:40.135833+00:00
- actor: claude-code
  id: 01m98q93zyjkg5jqqyjvy6hm8q
  text: |-
    ### review — 2026-12-07 (move of the session)
    - The test of the release order (d6726571, branch other-root-search, not on main before) is on main as d6f0431b (main 6c541dcc, full run 4077 green). No box is open.
    - Engine: `review sha b0b3384d..6c541dcc` (has d6f0431b): 0 findings; the tool rule dead-code-swift failed in its fresh build of main (Extras unknownMessage), which the pin step corrects.
    - next: the engine again after the pin step, then done.
  timestamp: 2026-12-07T17:02:03.262805+00:00
- actor: claude-code
  id: 01m98sxscjejkjcraer89dj7e6
  text: |-
    ### review — clean, done
    - Engine: `review sha b0b3384d..6c541dcc` (has d6f0431b, the test of the release order) on the main checkout at main 8fce391e (pins of cb801b60, clean tree, built first): 0 findings, 7 attempted, 0 failed, each tool rule ran. No finding is open; the code is on main.
  timestamp: 2026-12-07T17:48:17.682211+00:00
position_column: done
position_ordinal: ffffffffc780
title: The test of the files watch does not depend on when macOS gives an event
---
## Why

The test "a file written on the disk reaches the subscription through the FSEvents watch" (FilesGraphChangesTests.swift:133) reached its time limit of 60 seconds in a full run of 89e1803f on a busy machine. The run before passed. The test waits for a real event of FSEvents, so its result depends on the machine. The rule of the user: no test depends on the speed of the machine, and a bad test is corrected. Do not make the time limit longer, and do not add a rule about the load.

## What

- First find if the failure can be a fault of the product: an event that occurs after the subscription starts but before the watch is active is lost, or the start of the stream is told too early. If the product can lose an event, correct the product.
- Make the rule testable in a fixed order: the test gives the event to the watch code directly (an injected source of events), and it checks that the change reaches the subscription.
- The real connection to FSEvents is small. Test only what is certain without a wait for the time of the system, for example that the stream starts with the correct folder and is stopped at the end. If one real end-to-end test must stay, say why, and make its order certain.
- Look for the same form in the other tests that wait for a real file event (agents, skills, mcp servers, sessions).

## Tests

- The fixed-order test fails when the event does not go from the watch to the subscription.
- An event during the start of the watch is not lost, or the code says why this cannot occur. #bug

## Review Findings (2026-12-06 18:16)

> Scope: `9c0c785a~1..9c0c785a`, the check by hand only. The engine part is not done yet. The line numbers are those of 9c0c785a.

> The five scripts of `code-hygiene` (`disallowed-constructs`, `function-length`, `idioms`, `magic-numbers`, `missing-docs`) were run by hand on the 2 changed Swift files of 9c0c785a: 0 findings.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FolderTreeWatch.swift:111` `check by hand: missing tests` — No test covers the new order of the release: the callback is released in a later step of the serial queue, after a call that is in progress. The test `theReleaseOfTheWatchReleasesTheHandler` (`FilesGraphChangesTests.swift`) checks only that the handler is released at some time. If the line becomes `callback.release()` again, as before this commit, that test and each other test pass. Then the release can free the callback box while FSEvents is at the start of a call on the queue, and `handleEvents` reads freed memory. Add a test with a fixed order. Make `queue` visible to the tests, as `stream` is now. Stop the queue with `suspend()`, release the watch, and check that the handler is not released. Then call `resume()`, and check that the handler is released. The test waits for no event and for no time. This method was tried in a separate program with a copy of the watch: with the later step, the handler was not released while the queue was stopped; with the direct release, it was released.