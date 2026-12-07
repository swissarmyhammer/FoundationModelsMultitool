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
position_column: doing
position_ordinal: 9b80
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