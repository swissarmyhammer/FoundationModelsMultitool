---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m96xrtmfzv0cgcqk0x736pg5
  text: |-
    ### Decisions of the coordinator (2026-12-06)
    - Do items 2, 3 and 4 first. They need no change that a client sees.
    - Item 2: a filter on a hidden id gives the same answer as an id that does not exist.
    - Item 3: no second row for the source when the continue made a hidden session.
    - Item 4: a subscription tests the access at each event, not only at its start.
    - Item 1: send the design of the cursor to the coordinator before code.
    - Item 5: Router has a card. The default title counts only the names that the starter can see. Nothing to do here.
  timestamp: 2026-12-07T00:17:00.559872+00:00
- actor: claude-code
  id: 01m96ze8ya93evm3n6af318vgb
  text: |-
    ### The snapshots endpoint has the same two faults (2026-12-06)
    Found in the work on 955e10c4, from a read of the code: the `changes` subscription of the `snapshots` endpoint (SnapshotsGraphChanges.swift:282) keeps the viewer of its start, and its cursor also counts all changes. Add them to this card: the access at each event in the same way as for the sessions, and the cursor in the same design as item 1.
  timestamp: 2026-12-07T00:46:11.914665+00:00
- actor: claude-code
  id: 01m96zqd9ah8avy4vmz1mkxay1
  text: |-
    ### review — findings
    - evidence: security review by hand of 955e10c4~1..955e10c4 (items 2, 3 and 4). 9 findings, all new: SessionsGraph.swift:422, SessionsGraph.swift:260, SessionsGraphExternalChanges.swift:121, SessionsGraphExternal.swift:537, SessionsGraphExternalChanges.swift:101 (the removal in this finding is at line 114, not 113), SessionsGraphExternalChanges.swift:46, SessionsGraphHiddenSessionTests.swift:416, :218 and :214.
    - item 2: no finding. The filters, Session.parent, Session.startedBy and Sender.session use one rule, SessionsVisibility.summary(of:).
    - item 4: the changes subscription reads the viewer one time for each event. externalSessionUpdates reads no session of the directory, so it needs no viewer.
    - the five rule scripts: no hit on a changed line. magic-numbers has 6 hits on older lines of ExternalSessionHostFixtures.swift.
    - push: the commit opens no access that origin/main does not have while no host calls readViewers. Correct the first two findings before a host calls it.
    - not checked: the review engine, a build, a test run, item 1, item 5 and the snapshots endpoint.
    - next: correct the 9 findings, then run the engine part of the review.
  timestamp: 2026-12-07T00:51:11.274262+00:00
- actor: claude-code
  id: 01m96zr8n3fmngtjzk61nd8g5a
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — the items 2, 3 and 4, 9 files
    - test: green — swift test on 955e10c4, 3710 tests in 310 suites passed
    - commit: 955e10c4 (older-leaks), not pushed
    - review: findings — by hand, 9 items; item 2 has no finding; the engine part is open
    - decisions: the source of the viewers gives only session ids and never a trust; it is a parameter of the endpoint as the other ports; an external client gets an event only when its visible answer changed; a failed read holds the event back
  timestamp: 2026-12-07T00:51:39.299846+00:00
- actor: claude-code
  id: 01m971xpa299343xm6mr985743
  text: |-
    ### implement — changed (the nine findings of the security review)
    - evidence: branch older-leaks, with origin/main 73c22ce3 merged. swift test: 3739 tests in 313 suites passed. With the old filter, the new cases gave 7 issues: the progress, the start, two files with one id, the removal and the failed read.
    - access: SessionAccessSource gives only a set of session ids. The client id and the trust of the start stay. The source is a parameter of SessionsGraph.endpoint and of SessionsTool, as the other ports. A test releases the endpoint and makes it again.
    - externalSessionChanges: one rule. A row goes to an external client when it is different, as the client sees it now, from its last answer and from the last row of the same file. The second part is necessary: after a change of the access, a hidden continue would else give an event.
    - The key of a row is the id and the path. The host tells a removal only by id. When the id has more files than the change removes, the filter asks the index which files stay.
    - The stream starts before the start state. A change that is in the two gives no event, so a client must subscribe first and read after that.
    - A failed read of the directory holds only the rows that need the directory. The next change compares them again, and the log gets a record.
    - snapshots: the changes subscription reads the same source at each event. The host gives the source to SnapshotsGraph or to SnapshotsCapability.
    - tests: the order is fixed with a read of the cursor, the side with no continue has no hidden session, and the cases with two continues are there.
    - open: the cursor that counts all sessions (design only), and the host must give the source
    - next: review
  timestamp: 2026-12-07T01:29:34.274164+00:00
position_column: review
position_ordinal: '9080'
title: An external client learns nothing about a hidden session from cursors, filters and change feeds
---
## Why

The security review of the search leak (950b9ee0, ad24d61d; comment on ^kadh1g6) found five older faults against the same rule: an external client learns nothing about a session that it cannot see. They are on origin/main. The reviewer found them in the code and did not run them.

Start after the findings of ^kadh1g6, because the same files change there.

## What

The paths are below `Sources/FoundationModelsMultitool/Capabilities/Sessions/`, with the lines of ad24d61d.

1. `SessionsGraphChanges.swift:279`: `Query.cursor` has a sequence number that counts the changes of all sessions. A client that can see no session reads it again and again, and learns the number and the time of hidden changes. Make the cursor of an external client say nothing about the changes that it cannot see. The cursor must still work for a resume, and `RESYNC_REQUIRED` must stay correct.
2. `SessionsGraphSchema.swift:268` and `:269`: the filters `parentId` and `startedById` take a hidden id. A client that owns a fork of a hidden original gets the fork for the hidden id, and an empty list for a missing id. Decide if the link from the visible fork to its hidden parent is visible in other fields too, and use one rule for all of them.
3. `SessionsGraphExternal.swift:526`: `externalSessionChanges` sends the row of the source again after a continue. The client gets a row with no changed field, and learns that a continue made a hidden session, and when.
4. `SessionsGraphChanges.swift:297`: a `changes` subscription keeps the viewer of its start. When a different client takes a session later, this client still gets the id and the time of each change. Read the access again for each event.
5. `SessionsGraphTypes.swift:232`: the title of a visible fork can tell the name of a hidden session (`alpha-fork-2`). The cause is in FoundationModelsRouter (`SessionDefaultTitle`). It goes to the coordinator; here only the decision is recorded.

## Design first

For item 1, send the coordinator the form of the cursor before code, because TestudoApp and other clients keep cursors.

## Tests

- For each item, two directories: one with the hidden session and one without it. The full answers and the events of the external client are the same.
- An external client that can see no session, and one that can see some.
- The agent and a user device get the same answers as before.
- Each order of events is fixed. No test waits for a time. #bug

## Review Findings (2026-12-06 18:55)

Security review by hand of 955e10c4 (items 2, 3 and 4). The lines are those of 955e10c4. Each finding is from a read of the code; no finding was run. The host code is FoundationModelsACPAgent origin/main 7f5304ac. The engine part of the review is open.

- [ ] `SessionsGraph.swift:422` (new, item 4) — The viewer of the source replaces the full viewer, its trust too. `GraphQLViewerScoping.admits` gives `true` when the trust is `userDevice`. Thus a source that gives a `userDevice` viewer for the id of an external client opens each session to that subscription. The documentation in `SessionViewerSource.swift:27` says only "has no sessions": a host that returns `GraphQLViewer(clientId: id, trust: .userDevice)` for an unknown client obeys this text, and the client then gets the id and the time of each change of each session, with no warning. Also, `externalSessionChanges` then makes no filter. Correction: the subscription keeps the client id and the trust `external` of its start, and takes only the sets of sessions from the source. Add a test with a source that gives a `userDevice` viewer. `ConnectionTable.viewer(of:)` is correct: it gives `external` for a connection that is gone.
- [ ] `SessionsGraph.swift:260` (new, item 4) — A host that calls `readViewers(from:)` one time can lose the source with no warning. The table of endpoints holds each endpoint weakly (`SessionsGraph.swift:454`), and the source is only in the endpoint. In the ACP agent, only the `sessions` tools of the live sessions hold the `sessions` endpoint: it is not in `agentGraphQLEndpoints`. Failure: the host calls `readViewers` at its start, or the last live session closes; the endpoint is released; the next `SessionsTool` makes a new endpoint with no source. Each subscription then keeps the viewer of its start again, which is the fault of item 4. The exporter, the searcher, the sharer and the external host do not have this problem, because each new tool gives them again. Correction: let `SessionsGraph.endpoint(of:...)` and `SessionsTool.init` take the source in the same way, or keep the source for the lifetime of the directory. Document the rule. Add a test that releases the endpoint and makes it again.
- [ ] `SessionsGraphExternalChanges.swift:121` (new, item 3 is not complete) — A hidden continue still gives an event when the progress of the index is different from the last event. For a followed folder, the host sends no event for a change in a different folder that does not complete the build (`ExternalSessionIndexEvent.change(for:)`). Failure: an external client follows folder A; the user deletes a session file of folder B, thus `filesFound` is smaller and the client gets no event; then a hidden continue of a session in A sends its row with the new `indexState`; `hasProgress` is true, and the client gets an event with no row and no removed session at the time of the continue. An index with no continue gives no such event. Correction: when the filter removes each row and no session is removed, send nothing. The next event has the progress. Change the test `theProgressOfTheIndexStays`, which requires this event now.
- [ ] `SessionsGraphExternal.swift:537` with `SessionsGraphExternalChanges.swift:92` (new, item 3 is not complete) — The filter reads the page of the index first, and the stream of the host starts after that. A change between the two is in neither of them. Failure: the index reads the file of session X in this time, which is usual during a build because the page awaits the index and the earlier copies; X has no last row in the filter. A later hidden continue of X sends its row, the filter finds no equal last row, and the client gets the row of X at the time of the continue. A rename in this time has the same result. An index with no continue gives no event. Correction: start the stream of the host before the read of the page. Add a test whose host changes a row during the page query.
- [ ] `SessionsGraphExternalChanges.swift:101`, `:113`, `:136` and `:142` (new, item 3 is not complete) — The filter keeps one last row for each `ExternalSessionID`, but the index of the host keeps one row for each file path. The id of a Claude Code session is the name of its file, thus two project folders can hold two files with one id. Failure: the filter keeps the row of the older file; a hidden continue publishes the row of the newer file; the path and the date are different, and the client gets a row with no new data. Also, after the removal of one of the two files, the filter has no last row for the other file, and the next hidden continue sends its row. Correction: use the id and the path as the key of the last rows, and define the result of a removal by id. Add a test with two rows that have one id.
- [ ] `SessionsGraphExternalChanges.swift:46` with `:140` (new) — An error of the directory in the filter ends the subscription of the external client. `hidingContinuations` reads the directory only when a row has a continued session. Thus a failed read of the directory at a hidden continue ends the stream, and an index with no continue gives no end. Before this commit, the stream did not read the directory: the error was in the `continuedSessions` field of one response, and the later events continued. The error also does not go through `SessionsGraphResolver.coding`, which codes only the start, as `ExternalSessionUpdateSequence` codes the errors of its stream. Correction: for a failed read, use no continued session as visible for that event, record the error in the log, and continue the stream. Add a test with a directory that fails one time.
- [ ] `SessionsGraphHiddenSessionTests.swift:416` (new, test) — The order of the events is not fixed in `aLostSessionGivesNoLaterChange` and `aSessionThatComesLaterGivesItsChanges`. The text "The endpoint then tested the change for each client" is not correct: `ChangeLog.append` gives the entry to the subscribers one after the other, in the order of the keys of a dictionary, and the device can be the first. Failure: the device gets its change, the test calls `viewers.own(...)`, and only then the log tests the same change for the external client with the new sessions. The first case then waits for a second change that never comes, until the time limit. Correction: after the device got the change, await the log, for example with a read of the cursor of the endpoint, because the actor answers only after `append` ends.
- [ ] `SessionsGraphHiddenSessionTests.swift:218` (new, test) — The two sides of `aHiddenContinueGivesNoEvent` do not use two different directories. `externalEvents` registers the hidden session in the directory of the side with no continue too. The header of the file (line 6) and the Tests part of this card say one directory with the hidden session and one without it. Correction: register the session only for the side with the continue and for the clients that see it.
- [ ] `SessionsGraphHiddenSessionTests.swift:214` and `:215` (new, test) — No call gives the parameters `until` and `sessions` of `externalEvents`. Thus no case starts with a row that already has a continued session, and no case has two continues. Add the cases: a first continue that the client can see and then a hidden one, two hidden continues, and a hidden continue that the client can see later and then a second hidden one. Use `sessions` for the first row, and remove `until`.