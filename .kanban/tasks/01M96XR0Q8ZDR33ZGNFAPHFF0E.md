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
- actor: claude-code
  id: 01m972bz4ssm5a0cv2kedwed3n
  text: |-
    ### review — findings
    - evidence: second security review by hand of 614b5045 against 73c22ce3. 8 findings. Regressions for an external client: SessionsGraphExternalChanges.swift:143 (the first event with the progress) and :125 (a row of the start). Rests of the rule: :216 and :233. A lost row: :234. Also :145 (more than one access value at the start), :234 (memory), and one older finding, SnapshotsGraphChanges.swift:216 (the owner of a checkpoint).
    - push: not safe. Main gives an external client the first progress and each row of the start; 614b5045 does not. The agent and a user device are not changed. TestudoApp and the acp-agent command are user devices now, so no client in the two repositories has the fault today.
    - public signature: no finding changes it.
    - first review: 8 of 9 items verified in the code and in the tests, and checked. The item of the two files with one id stays open.
    - access at each event: correct for the changes of the sessions and of the snapshots. One event reads one access value, and only the start of the external rows does not. No event tells a loss or a gain. A source that is slow stops the change log for all subscribers, and the document says that the call must be fast. A host that gives the source to one endpoint only keeps the access of the start in the other one, as main does.
    - host: ConnectionTable can give the set with one locked read of owners and starters, by the connection id. For a connection that is gone it must test the row first, because the starters stay after the close. The SnapshotSessionKeys functions need one more parameter.
    - tests: the order is fixed, and no test depends on the speed of the machine. The cases of continueCases compare full events. The cases of the removal, of the failed read and of the access compare parts of the text. The fake host does not send the first element of the real host, so no test found the first finding.
    - scripts: disallowed-constructs, function-length, idioms and missing-docs have no hit. magic-numbers has 6 hits in ExternalSessionHostFixtures.swift, all on older lines.
    - not checked: the review engine, a build or a test run of the repository, each test without its correction (from a read only), item 1 and item 5.
    - next: correct the open findings, then a review by hand of the correction and the engine part.
  timestamp: 2026-12-07T01:37:22.073312+00:00
- actor: claude-code
  id: 01m972cykj90rcq30wn2bknwqh
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — the nine findings of iteration 1, and the access at each event for the snapshots
    - test: green — swift test on 614b5045, 3739 tests in 313 suites passed
    - commit: 614b5045 (older-leaks), not pushed
    - review: findings — by hand, 8 new items; two are regressions against main for an external client (SessionsGraphExternalChanges.swift:143 and :125), so the branch does not go to main now; the item about two files with one id of iteration 1 is open; the engine part is open
    - decisions: read the index before and after the start of the stream, and send the visible differences as one event; the file path is the only key of the state; `owner` of a snapshot is null for a client that cannot see that session
  timestamp: 2026-12-07T01:37:54.290091+00:00
- actor: claude-code
  id: 01m9747d93c1a8mtmt6aqrjqc2
  text: |-
    Step record. Step: implement, the eight items of the second security review. Branch older-leaks, fcea6d71, with origin/main 2666fc65 merged.
    Outcome: complete, ready for review.
    Items 1 to 7 (external feed): the index is read before and after the start of the stream, with one access value. The visible difference is the first event. A change with no row always goes to the client. The only key of the state is the source and the path of the file. Each removal reads the index, and its event has the rows of the removed id that stay. The key of a removed file goes away. A row of the stream that is equal, as the client sees it, to the row of the first or the second read gives no event.
    Item 8 (own commit): the owner of a checkpoint and of a snapshot change is null when the client cannot see that session. The schema field changes from ID! to ID.
    Merge check: the filter makes its rows only with SessionsVisibleExternalSession. An unknown and a hidden session give the same answer for messages, also with entry.
    Tests: the fake host sends first the progress alone, and changes its page and its stream together, as ExternalSessionIndex does. The hidden continue cases compare the full events. The new filter tests failed with the old filter. The owner test ran only with the corrected code.
    Evidence: one full swift test, exit code 0, 3846 tests in 318 suites passed.
  timestamp: 2026-12-07T02:09:49.859856+00:00
- actor: claude-code
  id: 01m97596djsk5e55ttf36dg260
  text: |-
    ### The design of the cursor (item 1), sent to the coordinator on 2026-12-06. No code before the answer
    - Now: the cursor has the sequence of the changes of all sessions. An external client learns the number of hidden changes, and `RESYNC_REQUIRED` comes after 1024 changes of all sessions.
    - The agent and a device of the user keep the present form. An external client gets a sealed cursor (AES-GCM over the sequence, a random key for each log, a new nonce for each seal, always the same length).
    - The log keeps the newest changes for each session (for snapshots, for each session key). `RESYNC_REQUIRED` comes only when a session that the client can see lost a change after the cursor, when the text does not open, for a different epoch, or for a slow subscriber. An external client gets one fixed error text.
    - There is no migration: a cursor is not valid after a restart of the process today.
    - TestudoApp c267302d and ACPAgent 80d14487 need no change.
    - Not recommended: one log for each external client, and a random id in the shared buffer.
    - Open decisions: does the change go into `ChangeLog` of Extras, and is the capacity of 1024 for each session accepted with the memory as its reason.
  timestamp: 2026-12-07T02:28:16.946622+00:00
- actor: claude-code
  id: 01m9759s9hffgkdsav1besk3wd
  text: |-
    ### The design of the cursor is accepted (coordinator, 2026-12-06)
    - The change is an addition to `ChangeLog` of Extras, and the Extras session writes it. First we send the exact API with the tests that it must pass.
    - The capacity for each key is a required parameter with no default, because 1024 has no source. The host gives the value, and we pass it. ACPAgent gives 1024 for now, and the number is a question to the user.
    - We measure the bytes of one kept change, and the documents have the number. They also say what a client does after a resync.
    - The key of the seal is random for each log, and is never written to the disk or to a log record.
    - A cursor of another log, of another epoch, one that does not open and one that is too old give the same fixed text, with no difference in time that a client can measure.
    - The two endpoints here change after the Extras change is on main.
  timestamp: 2026-12-07T02:28:36.273653+00:00
- actor: claude-code
  id: 01m975g1vhhdyb9qhzavxg58ex
  text: |-
    ### review — findings
    - evidence: third security review by hand of fcea6d71 against 2666fc65. 5 findings: SessionsGraphExternalChanges.swift:305 and :369, SnapshotsGraphSchema.swift:172, Goldens/snapshots.graphql:36 (with SnapshotViewKit), SessionsGraphHiddenSessionTests.swift:361.
    - push: do not push fcea6d71. The owner of a checkpoint is null for a subagent that the external client can see, and main gives the id. One new test depends on the speed of the machine. No client in the sibling repositories has the first fault today, and no sibling build breaks from a read of the calls.
    - earlier items: the eight items of iteration 2 and the open item of iteration 1 are corrected for the cases that they name, and are checked. From a read, seven of the eight have a test that fails without the correction. The memory item has no test; the code removes the key.
    - nil access source: an external client keeps the sessions of its start, as on main. The filter only removes events or takes them together. It gives no more access.
    - a change with no row: the host sends it for the progress of the index and for the end of a find. A continue always has a row. The event has the number of files found and read, and the time. It has no id, number or time of a session of this server. One indirect case: a continue of a file that the index does not have starts a find, and its end gives a progress event. The same event comes for each other find, and main sends it too.
    - failed index read at a removal: acceptable. Main never sends the file that stays, so the client loses nothing against main. The index of ACPAgent fails only for a cancelled task. After such a failure, a hidden continue of that file gives its row.
    - unknown and hidden session: the same answer in the code for session, sessions, sessionPage, inbox, search, messages, tag, rename, pin, archive, fork, share, send, reply, checkpoints, checkpoint, rollbackTimeline and the subscriptions. The sessions tool is for the agent, which sees each session.
    - rollback: correct. Only the owner can roll back, and the new checkpoint has the session of the client as its owner. The owner test does not cover it.
    - merge: no check of main or of the branch is lost. The files of messages, search and the mutations are equal to main. A trial merge with origin/main 5237e374 has no text conflict.
    - scripts: idioms, missing-docs, function-length and disallowed-constructs have no hit. magic-numbers has 6 hits in ExternalSessionHostFixtures.swift, all on older lines.
    - not checked: the review engine, a build or a test run of this repository or of a sibling, each test without its correction (from a read only), item 1 and item 5.
    - next: correct the 5 findings, then a review by hand of the correction and the engine part.
  timestamp: 2026-12-07T02:32:01.649527+00:00
- actor: claude-code
  id: 01m975gtd95zhk5bbc4ezf6h85
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — the eight items of the second security review
    - test: green — swift test on fcea6d71, 3846 tests in 318 suites passed
    - commit: 2d66d4b4, a0194e29, fcea6d71 (older-leaks), not pushed
    - review: findings — by hand, do not push: SnapshotsGraphSchema.swift:172 (`owner` is null for a visible subagent) and SessionsGraphHiddenSessionTests.swift:361 (a test depends on the speed of the machine). The others: SessionsGraphExternalChanges.swift:305 and :369, and SnapshotViewKit, which reads `owner` as never null.
    - decision: null stays only for a session that the client cannot see. One shared function decides in each place if a client can see a session, and it is the rule of `session(id:)`.
    - The coordinator knows the point about SnapshotViewKit.
  timestamp: 2026-12-07T02:32:26.793457+00:00
- actor: claude-code
  id: 01m976qpnmmfv7gqf1c1a4rja6
  text: |-
    Step record. Step: implement, the findings of the third security review. Branch older-leaks, 53b71864, with origin/main 6ae0fffc merged.
    Outcome: changed, ready for review.
    Owner and visibility: the snapshots endpoint now uses the rule of the sessions endpoint, SessionsVisibility. The public initializers SnapshotsGraph.init and SnapshotsCapability.init get a new optional parameter, directory, because the endpoint had no source for the parent of a subagent. With no directory, the endpoint knows no subagent, thus ACPAgent must give it. The rule is in the query, the list, the rollback, the owner and the feed. An external client can now also read the timeline of a subagent that session(id:) shows. A rollback still needs the owner.
    External feed: the filter keeps what the client has for each file. When a read of the index can be newer than the stream, a row that is different makes a read of the index, and the row of the index decides. This corrects rowsOfRead and compare. Two more cases had the same cause and are corrected: a hidden continue before the removal of the file during the start, and a hidden continue between the removals of two files with one id.
    Tests: the fake host holds the reads of the index, and each hidden continue case runs in two fixed orders. The new tests failed with the old code.
    Not in this branch: SnapshotViewKit reads owner as never null.
    Evidence: one full swift test, exit code 0, 3874 tests in 321 suites passed.
  timestamp: 2026-12-07T02:53:40.916270+00:00
- actor: claude-code
  id: 01m9770rez7vypsxh7w4h99xq2
  text: |-
    ### Item 1, the cursor: the design is with the coordinator for Extras (2026-12-06)
    - The form is a new actor `KeyedChangeLog<Event, Key>` in Extras. `ChangeLog` does not change. An external client gets a sealed cursor with a fixed length and one fixed error text.
    - The capacity for each key is a required parameter. The user decides the number. 10000 sessions with one change cost 2.8 to 3.5 MB. 10000 sessions with a full history of 1024 changes cost 1.9 to 2.6 GB, calculated from 500 measured sessions.
    - When the Extras id comes, `sessions` and `snapshots` move to the new log. `files` and `mcpServers` stay. The new parameter `changeCapacityPerSession` breaks the build of ACPAgent and SnapshotViewKit, so the pushes come directly one after the other.
    - The schema texts of the four endpoints have a wrong order. A client must query `cursor` first, then the state, and then subscribe. One query with the two is not safe, because its fields are resolved at the same time. The correction of the texts is in work and does not wait for Extras.
  timestamp: 2026-12-07T02:58:37.663916+00:00
- actor: claude-code
  id: 01m977dhj95f0xxh8x4qy3bx43
  text: |-
    ### review — findings
    - evidence: fourth security review by hand of 53b71864 against 6ae0fffc. 7 findings: SnapshotsGraphChangesTests.swift:707, SessionsGraphExternalChanges.swift:470, SnapshotsGraph.swift:181, SnapshotsGraphSchema.swift:283, SessionsVisibility.swift:304, SnapshotsGraph.swift:49 with MultitoolTelemetry.swift:415, ExternalSessionHostFixtures.swift:423.
    - push: do not push 53b71864. The only reason is the new test at SnapshotsGraphChangesTests.swift:707, which depends on the speed of the machine. No other finding makes main worse for a client that exists today.
    - decision of the user: ACPAgent must not give `directory:` to the snapshots endpoint before the user decides about the timeline of a session that a visible session started in a different folder. The code can be on the main of this repository, because it does nothing with no directory.
    - third review: four of the five items are corrected and checked. The first item stays open, because its cause is still there in other orders. SnapshotViewKit origin/main f1d11bb reads the owner as optional. From a read, the tests of the two filter items and of the owner item fail with the old code.
    - one rule: the query, the list, the diffs, each owner, the rollback answer and the feed of `snapshots` use SessionsVisibility.sees, with the chain that `session(id:)` uses. This is the same for a root session, a subagent at any depth, a continued session, an archived session and a session that a client started. The Router directory does not give a subagent that ended, so `session(id:)` and the owner are then both null.
    - directory: nil and a directory that fails show less, never more. An old state shows less until it has the new session. A fork is not a subagent, and its original does not make it visible.
    - rollback: each step before the answer is equal to main. Only a session in `ownedSessions` can be rolled back, and a subagent gives no way around this.
    - external feed: no sequence of the 71213 that I tried loses a row for ever, and there is at most one read of the index for each change. There is no loop.
    - tests: the fake host holds each read of the index after the second one, and the release comes after the last step, so the orders oneByOne and together are fixed. Only the test above is not fixed.
    - public API: only additions with a default. From a read of the calls on origin/main, the builds of ACPAgent and SnapshotViewKit do not break. No other sibling calls these functions.
    - merge: the two merges change only the form of lines and one documentation text. A trial merge with origin/main d51933ba has no conflict.
    - scripts: disallowed-constructs, function-length and missing-docs have no hit. idioms has one hit on a new line. magic-numbers has 6 hits in ExternalSessionHostFixtures.swift, all on older lines.
    - not checked: the review engine, a build or a test run of this repository or of a sibling, the new test in a real run, each test without its correction (from a read only), item 1 and item 5.
    - next: correct the test first, then the other findings, then a review by hand of the correction and the engine part.
  timestamp: 2026-12-07T03:05:36.585422+00:00
- actor: claude-code
  id: 01m977h001zxnm9hm4qdfmwxb6
  text: |-
    ### The rest of the external feed is on its own card (2026-12-06)
    - The finding SessionsGraphExternalChanges.swift:470 of the fourth review, and the first item of the third review (:305) with the same cause, are MOVED to the card 01M977DHX0FX332ZPD7CDS1QEX. They are not corrected. Their boxes are checked here only so that they do not count two times.
    - The coordinator accepted this rest for the push. The user did not confirm it yet.
    - The source of the program and the 67 sequences are attachments of that card: external-feed-sequences.zip and differences.txt.
    - Open here from the fourth review: 6 findings. The corrections are not reviewed yet.
  timestamp: 2026-12-07T03:07:29.665209+00:00
- actor: claude-code
  id: 01m977hp8tw6z78j5pvfczqyh3
  text: |-
    ### finish iteration 4 — findings
    - implement: changed — the visibility rule in `snapshots`, the last state of the external feed, and fixed orders in the tests
    - test: green — swift test on 53b71864, 3874 tests in 321 suites passed
    - commit: 301b2d6d, 2bc68131, 53b71864 (older-leaks), not pushed
    - review: findings — by hand, do not push because of SnapshotsGraphChangesTests.swift:707 (a test depends on the speed of the machine). The others: SnapshotsGraph.swift:181, SnapshotsGraphSchema.swift:283, SessionsVisibility.swift:304, SnapshotsGraph.swift:49 with MultitoolTelemetry.swift:415, ExternalSessionHostFixtures.swift:423.
    - decision 1: the visibility rule decides only about the `owner` id. The read of a timeline keeps exactly the rule of main. A wider access needs a decision of the user.
    - decision 2: with no `directory:`, the `owner` is null for a visible subagent. This is accepted until ACPAgent gives the directory, because it shows less and never more.
    - decision 3: the rest of the external feed is on the card 01M977DHX0FX332ZPD7CDS1QEX. The coordinator accepted it for the push, and the user did not confirm it yet.
  timestamp: 2026-12-07T03:07:52.474639+00:00
- actor: claude-code
  id: 01m9784hjhj8ew66vmrx9kxb31
  text: |-
    Commit 0f02d2be on the branch `feed-texts` (not pushed; origin/main eaccf579 is merged). The `cursor` text of files, mcpServers, sessions and snapshots is now `GraphQLChangeFeedText.cursor` of Extras. The `changes` text of each one tells the same three steps after RESYNC_REQUIRED with `GraphQLChangeFeedText.order`. The pin of Extras is 6019426, and swift-sdk stays 0286fc26. The four schema goldens are made again and read: only these eight texts changed. GUIDE.md, the skills and the doc comments have no old order.

    Step record
    step: implement
    outcome: done
    evidence: one full `swift test`, 3862 tests in 322 suites, all passed
    task: 01M96XR0Q8ZDR33ZGNFAPHFF0E
  timestamp: 2026-12-07T03:18:10.257819+00:00
- actor: claude-code
  id: 01m978dv2rdt4jtacdgkbcmvyb
  text: |-
    Step record. Step: implement, the findings of the fourth security review. Branch older-leaks, 0e60f170, with origin/main 2f7a4801 merged, and Extras de9e760.
    Outcome: changed, ready for review.
    Test order: each turn of theOwnerFollowsTheSessionsEndpoint reads the change of its rollback, and compares the owner of it. No other new test of the branch has a change that no one reads before a cursor.
    Two questions: the owner id has the rule of the sessions endpoint. The read of a timeline (the list, one checkpoint, the diffs and the changes) has exactly the rule of main, with and without a directory. A new test has a subagent, a subagent of a subagent, and a started session in a different folder.
    Failed directory: no assertion any more. The client sees less, and the log gets a record. A new test shows it.
    External feed: no more code. docs/SECURITY.md says what a client can learn and in which sequences. Two sequences are a known issue with the card 01M977DHX0FX332ZPD7CDS1QEX. Outside the mark, the test requires no id and no lost row.
    Documents: the texts of SnapshotsGraph and of sessionAnchorChainReadFailed, and the for loop of the fixture, are corrected.
    Evidence: one full swift test, exit code 0, 3892 tests in 324 suites passed, 2 known issues.
  timestamp: 2026-12-07T03:23:14.904079+00:00
- actor: claude-code
  id: 01m98890v0z3fwj1e7q6kn5jd1
  text: |-
    ### finish iteration 5 — findings
    - implement: changed — 186c705a (owner rule, failed directory, external feed text, known issues)
    - test: green — swift test on 0e60f170, 3892 tests, 2 known issues
    - commit: 0e60f170, not pushed
    - review: findings by hand, do not push — SessionsGraphExternalChanges.swift:71 with :474 (a row equal to the first read is dropped, so a client can keep an old row for ever), SessionsGraphHiddenSessionTests.swift:821 (depends on the order of parallel tasks), :301, ExternalSessionHostFixtures.swift:538 and :546
    - decision of main, to end the cause of item 1 of iteration 2: the external filter never drops a visible row because it compares it with an earlier state. Each visible row goes to the client, and the client can get a row equal to its state. The rest that this gives goes to 01M977DHX0FX332ZPD7CDS1QEX.
  timestamp: 2026-12-07T12:39:51.392406+00:00
- actor: claude-code
  id: 01m9889efmw7b77esxcamfwfpp
  text: |-
    ### review — findings
    - evidence: fifth security review by hand of 0e60f170 against 2f7a4801. 4 findings: SessionsGraphExternalChanges.swift:71 with :73 and :474 (a lost row that main does not lose, also docs/SECURITY.md:338), SessionsGraphExternalChanges.swift:301 (no first event), SessionsGraphHiddenSessionTests.swift:821 (a test that depends on the order of parallel tasks), ExternalSessionHostFixtures.swift:538 and :546 (forEach).
    - push: do not push 0e60f170. The reasons are the first finding and the third finding. The verdict went to main.
    - fourth review: the six items are checked. The test at SnapshotsGraphChangesTests.swift:707 now reads the change of its rollback. The timeline has exactly the rule of main (canReadTimeline is the canSee of main), and a test fails with the rule of 53b71864. The assertion is gone, and a test with a failed directory has a fixed order. The texts are correct. The item about no directory is closed by the decision of the coordinator.
    - endpoints: an external client gets no more than on main. The owner is null, or the same id as on main. The timeline, the diffs, the changes and the rollback have the rule of main. The filters on a hidden parent or starter give the answer of a missing id. A query context has no access source. The local device and the agent get the same answers as on main.
    - merge: SessionsVisibility.swift has the check of a hidden parent or starter and the new order of a page. limit nil gives each row in ACPAgent (ExternalSessionPaging) and in the fake.
    - docs/SECURITY.md: each sentence is true, except the sentence of the first finding.
    - tests: the two withKnownIssue cases have a fixed order. All index reads after the second read wait until the last step.
    - public API: only additions with a default. ACPAgent c8ec3a05, SnapshotViewKit f1d11bb (owner is optional) and TestudoApp do not break.
    - scripts: disallowed-constructs, function-length, idioms and missing-docs have no hit. magic-numbers has 6 hits in ExternalSessionHostFixtures.swift, all on older lines.
    - not checked: the review engine, a build or a test run of this repository or of a sibling, each failure in a real run, and the real timing of the relay of ACPAgent.
    - next: correct the first and the third finding, then the other two, then a review by hand of the correction and the engine part.
  timestamp: 2026-12-07T12:40:05.364155+00:00
- actor: claude-code
  id: 01m988xy2bzmzy1jem3xbknbhp
  text: |-
    Step record. Step: implement, the findings of the fifth review. Branch older-leaks, ee3ce69b, with origin/main 498be0c5 merged. Extras pin 18187fa, because main 498be0c5 needs GraphQLChangeFeedText.
    Outcome: changed, ready for review.
    Lost row and first event: decision of the coordinator. The filter of externalSessionChanges and the two reads of the start are removed. Each row that the host sends goes to an external client with only the continued sessions that it can see, as in main. Thus no compare can drop a row, and the first element of the host always gives an event. New tests: a hidden continue gives the row with no id, a row that goes back to its earlier value reaches the client, a visible continue, each change with only progress. docs/SECURITY.md and the card 01M977DHX0FX332ZPD7CDS1QEX say the rest: a hidden continue can give a row with no different field.
    Released endpoint test: the case makes the endpoint with the tool, and does not require the release of an endpoint of the table.
    forEach: the fake host has no forEach any more; the start steps and the query gates are removed with the filter.
    Evidence: one full swift test, exit code 0, 3893 tests in 325 suites passed.
  timestamp: 2026-12-07T12:51:16.683666+00:00
- actor: claude-code
  id: 01m989jn4q10efrwhf2cp2sbwr
  text: |-
    ### review — findings
    - evidence: sixth security review by hand of ee3ce69b (correction 6434bf7a) against 498be0c5. 2 findings: SessionsGraphExternal.swift:668 with SessionsVisibility.swift:64 and SessionsGraphHiddenSessionTests.swift:312 (same cause as the sixth item of iteration 2), and .kanban/tasks/01M977DHX0FX332ZPD7CDS1QEX.md:17 (the card of the rest tells the old filter).
    - push: push. No finding makes main worse today, because no host gives an access source. No new or changed test depends on time or on the order of parallel tasks. No sibling build breaks.
    - fifth review: the four items are checked. The first two are corrected because the code is gone. From a read, the new tests also pass with the filter of 0e60f170, so they keep the new behavior and do not show the old fault. The test of the access source makes the endpoint with the tool and keeps the tool to the end. The fake host has no forEach.
    - external feed: the resolver and SessionsToolContext.externalSessionChanges are equal to main. Each element of the host gives one event. The row has only the continued sessions that the client can see, so the client gets no id, no count and no order of hidden continued sessions. It learns the time of a hidden continue of a row from an event with no different field, as on main. This is the rest. With an access source, a gained session shows its continue from that time (decision 4), and a lost session does not show any more.
    - other endpoints: 6434bf7a changes no other source file. The filters, the changes of sessions and of snapshots, the queries of sessions and the owner and timeline rules of snapshots stay as in the fifth review.
    - docs/SECURITY.md and the comment of the coordinator on 01M977DHX0FX332ZPD7CDS1QEX: each sentence is true. The description of that card is not (second finding).
    - model (review6-aphff0e/comb in the scratchpad): the feed of 6434bf7a with the real SubscriberBuffer conformance of ACPAgent 1310adb9. Sequences of at most 4 steps of 6 kinds, with a hidden continue, each place of the list read of the client and each set of places where the client reads the waiting events: 22266 runs with two session ids, 0 lost rows. A hidden continue that waits with the first element gives 1 event with the progress, the same as with no continue. With one id for two files, a client that removes by id loses the other file after a removal (7292 runs, only with a removal). The feed maps each element, so main has the same behavior, and it is not a leak.
    - tests: each new or changed test reads the event of each action before the next action. The fake host registers the follower before subscribe returns. No test reads a clock.
    - public API: 6434bf7a changes no public signature, and it removes only internal types. ACPAgent 1310adb9, SnapshotViewKit d10e7a3 and TestudoApp 25ea6368 call no removed name, and they use labels for the new parameters with defaults.
    - scripts on the 5 Swift files of 6434bf7a: disallowed-constructs, function-length, idioms and missing-docs have no hit. magic-numbers has 6 hits in ExternalSessionHostFixtures.swift, all on lines of main.
    - not checked: the review engine, a build or a test run of this repository or of a sibling, each test without its correction in a real run, the first finding in a run (from a read only), item 1 and item 5.
    - next: correct the two findings, then the engine part of the review.
  timestamp: 2026-12-07T13:02:35.671319+00:00
- actor: claude-code
  id: 01m989q6wv2rbpmadj4da72sm9
  text: |-
    ### review — findings (engine part of 57a5f088 and 0f02d2be: 0 engine findings)
    - range: `review sha 6cfe1ca5..498be0c5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 3 findings confirmed, 4 refuted. None is on this card.
    - 57a5f088 and 0f02d2be: 0 engine findings on the Swift files.
    - not read by the engine, because no validator matches: the goldens `files.graphql`, `mcpServers.graphql`, `sessions.graphql` and `snapshots.graphql`, and `docs/GUIDE.md` (57a5f088).
    - The card stays in review: it has 2 open boxes (the section of 2026-12-07 07:00, by hand), and the branches keyed-change-log, older-leaks and keyed-change-log-wip have newer commits for this card (for example 6434bf7a and d20503f3, 2026-12-07).
    - next: correct the open findings, and do the engine part of the branch commits when they are on main.

    step: review
    outcome: findings
    evidence: 0 engine findings on this card, 2 open boxes by hand; 42 tasks attempted, 0 failed, 0 skipped
    task: ^aphff0e
  timestamp: 2026-12-07T13:05:04.923711+00:00
- actor: claude-code
  id: 01m98awaqa4dr3268p5dpatkds
  text: |-
    ### finish iteration 6 — on main
    - implement: changed — 6434bf7a (each visible row goes to the client), 876c3240 (one access read for each event)
    - test: green — swift test on ffedd331, 3931 tests in 329 suites
    - commit: ffedd331, pushed to main
    - review: push by hand for 6434bf7a; the two items of the sixth review are corrected in 876c3240
    - next: the engine part for the commits of this card. The move to the keyed change log and F4 are on keyed-change-log and wait for Extras.
  timestamp: 2026-12-07T13:25:21.258794+00:00
- actor: claude-code
  id: 01m98g7nyzrfxg98rc8y9nhzds
  text: |-
    ### Design copies for a move of the session (2026-12-07)

    The keyed change log: the full design text (API, tests, seal, measured cost, open points) was copied by Extras to its card 01M97721AY18Q93AQS5BZWBCV2. Later decisions replace parts of it: each key keeps exactly its newest change, the replay gives the newest change of each visible key after the cursor and never refuses for an older change, a live subscriber merges by key, a delete stays as the newest change of its key, and the initializer is init() with no number. The condition: each event means "read the object again"; a client treats added and changed the same; in snapshots a change means "read the checkpoints of that session again".

    The design for F3 (the mcpServers feed) and F4 (externalSessionChanges), accepted by the coordinator:

    One rule for both. When the log keeps only the newest change of each key and replays in append order, a change can carry a value only if the value is the complete current state of the keys of that change. A difference (a kind, a previous name, rows to append) is not safe. Each object that a change touches is a key of that change.

    F3, mcpServers:
    - The key is the server name (now the id). A rename a to b is ONE append with key b and related key a.
    - The change means "read again": removed is each name that does not exist after the change (the old name of a rename, a removed server); changed is each name that exists after it; added is the same as changed for a client. A rename a to b gives removed a and changed b.
    - Checked by hand: rename and rename back; a to b then b to c; rename then a new server with the old name; rename, remove, add of the new name. The client ends correct in each.
    - kind, previousName and server go away with no deprecated form (the user rule "nothing to be compatible with"). The branch mcp-server-noun has this.
    - Callers: TestudoApp Sources/TestudoKit/Library/MCPServerLibrary.swift lines 47 to 48, 229, 233, 315, 337 to 357; tests MCPServerEntryTests.swift 179, 194, 243.

    F4, externalSessionChanges:
    1. Query.externalSessionCursor, then the state (externalSessions), then Subscription.externalSessionChanges(after:, folder:).
    2. A change has cursor, at, added, changed, removed, keyed by FILE (source and path), not only the id, because two files can have one session id. ExternalSessionKey gets path. A client reads added or changed again, and deletes removed.
    3. Progress (indexState, folderIndexState) stays as a complete current value, with its own key progress.
    4. A lost connection subscribes again with the last cursor; when the log cannot resume, RESYNC_REQUIRED and the three steps again.
    5. The endpoint keeps ONE log for each host, fed from the moment it is made. The host needs no sequence of its own.
    6. folder: stays.
    What the host must give (ExternalSessionHost of Extras, implemented by ACPAgent):
    - A removal with the FILE: ExternalSessionChange.removed has only (source, id) today; it needs the source and path of each removed file. A rebuild gives each old file as removed.
    - It may combine waiting changes of one file into the newest; it must not drop the newest.
    - continuedBy: a change that only adds a continued session names it; the endpoint appends it with the key of the new session only. This closes 01M977DHX0FX332ZPD7CDS1QEX.
    Extras needs a predicate form of ChangeLogAudience.restricted and of limitedTo (each client sees thousands of file keys; a folder filter is a predicate over the path).
    Order: Extras, ACPAgent, this repository, TestudoApp. F3 needs nothing more of Extras than the keyed log.
  timestamp: 2026-12-07T14:58:56.095382+00:00
- actor: claude-code
  id: 01m98pcxzrj7kp8v0pxbm18nan
  text: |-
    ### review — by hand
    - evidence: 876c3240 and ecef6b21, which are on origin/main b0b3384d. I read the two commits, and on origin/main: `SessionsGraphExternal.swift`, `SessionsVisibility.swift`, `SessionsGraphChanges.swift`, `SessionsGraphHiddenSessionTests.swift`, `docs/SECURITY.md`, `.kanban/tasks/01M977DHX0FX332ZPD7CDS1QEX.md`. No build and no test ran.
    - verdict, `SessionsGraphExternal.swift:668` with `SessionsVisibility.swift:64` and `SessionsGraphHiddenSessionTests.swift:312`: CORRECTED by 876c3240. The resolver of each event calls `context.sessions.now.hidingContinuations(of:)` (`SessionsGraphExternal.swift:669`). `now` (`SessionsVisibility.swift:64`) reads `viewer` one time and makes a view with that fixed viewer. Thus `externalViewer`, `visible(among:limit:anchors:)` and `sees(anchorChain:)` use one access value and do not read the source again. The other `hidingContinuations` call (`:467`) is a query, and a query context has no access source. Test: `anEventReadsTheAccessOnce` (`SessionsGraphHiddenSessionTests.swift:313`) sends a change with a continued row after the first element, for 1 and for 20 sessions, and expects exactly 1 read. Without the fix, one event reads the source at least 3 times with 1 session and at least 22 times with 20 sessions, so the test fails. The test awaits each event and reads no clock.
    - verdict, `.kanban/tasks/01M977DHX0FX332ZPD7CDS1QEX.md:17`: CORRECTED, but by ecef6b21 and not by 876c3240. 876c3240 does not change `.kanban`. ecef6b21 wrote the card again: the title is "An external client learns that something hidden changed an external session row"; "What stays open" tells the rest of 6434bf7a; the 1850 sequences and the known issue test are named only as the record of the old state; the evidence boxes ask for the section of `docs/SECURITY.md` (`:339` on main) and the test "a hidden continue gives the row with no id of the hidden session" (`SessionsGraphHiddenSessionTests.swift:244`), and both exist; the acceptance asks that after F4 a hidden continue gives no event. The decision of the user stays.
    - note: each event of an external subscriber now reads the access source one time, also when no row has a continued session. Before, such an event read nothing. This is the rule "one access read for each event" of item 4, and it is not a finding.
    - rules: no limit, no time, no forEach. The changed test has a doc comment.
    - new findings: none.
  timestamp: 2026-12-07T16:46:39.608023+00:00
- actor: claude-code
  id: 01m98xc7f35w7v2f525jgv325q
  text: |-
    ### review — engine of each own commit (2026-12-07, main checkout at main a027151e, clean, built)
    - Clean: 614b5045, a0194e29, 6434bf7a (and 57a5f088, 0f02d2be before).
    - Findings, each checked against main of today:
      - [x] 955e10c4 SessionsGraphExternalChanges.swift:92 (an `async throws` init of SessionsGraphExternalChangeFilter reads the host): the type and the file are gone from main; nothing to correct.
      - [x] 2d66d4b4 SessionsGraphExternalTests.swift:155 (firstChange repeats firstReply): corrected by 36824a43 (firstReply takes `skipping:`).
      - [x] 301b2d6d / 186c705a SnapshotsGraphChanges.swift:128/:130 (the doc key `sessions` names the label of the parameter `visibility`): corrected by 36824a43; the other two docs of the file name a parameter that is really `sessions`.
      - [x] 2bc68131 SessionsGraphHiddenSessionTests.swift:527 (the local `beforeStream`): the local is gone from main.
      - [x] 876c3240 SessionsGraphHiddenSessionTests.swift:320 (the test repeats externalEvents(of:owned:)): that helper is gone from main; the test is the one place of this sequence now.
    - 36824a43 is on branch review-fixes-3 (filtered run 133 green); it goes to main with the next full run.
    - The review part of this card is done. The card is NOT done: item 1 (the cursor on the keyed change log of Extras) and the move of sessions and snapshots to it are the work of branch keyed-change-log, which can start now (Extras 9b0a274 and later), after the review column; F4 waits for ACPAgent. The card goes back to To Do with that reason.
  timestamp: 2026-12-07T18:48:36.579989+00:00
position_column: done
position_ordinal: ffffffffe680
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

- [x] `SessionsGraph.swift:422` (new, item 4) — The viewer of the source replaces the full viewer, its trust too. `GraphQLViewerScoping.admits` gives `true` when the trust is `userDevice`. Thus a source that gives a `userDevice` viewer for the id of an external client opens each session to that subscription. The documentation in `SessionViewerSource.swift:27` says only "has no sessions": a host that returns `GraphQLViewer(clientId: id, trust: .userDevice)` for an unknown client obeys this text, and the client then gets the id and the time of each change of each session, with no warning. Also, `externalSessionChanges` then makes no filter. Correction: the subscription keeps the client id and the trust `external` of its start, and takes only the sets of sessions from the source. Add a test with a source that gives a `userDevice` viewer. `ConnectionTable.viewer(of:)` is correct: it gives `external` for a connection that is gone.
- [x] `SessionsGraph.swift:260` (new, item 4) — A host that calls `readViewers(from:)` one time can lose the source with no warning. The table of endpoints holds each endpoint weakly (`SessionsGraph.swift:454`), and the source is only in the endpoint. In the ACP agent, only the `sessions` tools of the live sessions hold the `sessions` endpoint: it is not in `agentGraphQLEndpoints`. Failure: the host calls `readViewers` at its start, or the last live session closes; the endpoint is released; the next `SessionsTool` makes a new endpoint with no source. Each subscription then keeps the viewer of its start again, which is the fault of item 4. The exporter, the searcher, the sharer and the external host do not have this problem, because each new tool gives them again. Correction: let `SessionsGraph.endpoint(of:...)` and `SessionsTool.init` take the source in the same way, or keep the source for the lifetime of the directory. Document the rule. Add a test that releases the endpoint and makes it again.
- [x] `SessionsGraphExternalChanges.swift:121` (new, item 3 is not complete) — A hidden continue still gives an event when the progress of the index is different from the last event. For a followed folder, the host sends no event for a change in a different folder that does not complete the build (`ExternalSessionIndexEvent.change(for:)`). Failure: an external client follows folder A; the user deletes a session file of folder B, thus `filesFound` is smaller and the client gets no event; then a hidden continue of a session in A sends its row with the new `indexState`; `hasProgress` is true, and the client gets an event with no row and no removed session at the time of the continue. An index with no continue gives no such event. Correction: when the filter removes each row and no session is removed, send nothing. The next event has the progress. Change the test `theProgressOfTheIndexStays`, which requires this event now.
- [x] `SessionsGraphExternal.swift:537` with `SessionsGraphExternalChanges.swift:92` (new, item 3 is not complete) — The filter reads the page of the index first, and the stream of the host starts after that. A change between the two is in neither of them. Failure: the index reads the file of session X in this time, which is usual during a build because the page awaits the index and the earlier copies; X has no last row in the filter. A later hidden continue of X sends its row, the filter finds no equal last row, and the client gets the row of X at the time of the continue. A rename in this time has the same result. An index with no continue gives no event. Correction: start the stream of the host before the read of the page. Add a test whose host changes a row during the page query.
- [x] `SessionsGraphExternalChanges.swift:101`, `:113`, `:136` and `:142` (new, item 3 is not complete) — The filter keeps one last row for each `ExternalSessionID`, but the index of the host keeps one row for each file path. The id of a Claude Code session is the name of its file, thus two project folders can hold two files with one id. Failure: the filter keeps the row of the older file; a hidden continue publishes the row of the newer file; the path and the date are different, and the client gets a row with no new data. Also, after the removal of one of the two files, the filter has no last row for the other file, and the next hidden continue sends its row. Correction: use the id and the path as the key of the last rows, and define the result of a removal by id. Add a test with two rows that have one id.
- [x] `SessionsGraphExternalChanges.swift:46` with `:140` (new) — An error of the directory in the filter ends the subscription of the external client. `hidingContinuations` reads the directory only when a row has a continued session. Thus a failed read of the directory at a hidden continue ends the stream, and an index with no continue gives no end. Before this commit, the stream did not read the directory: the error was in the `continuedSessions` field of one response, and the later events continued. The error also does not go through `SessionsGraphResolver.coding`, which codes only the start, as `ExternalSessionUpdateSequence` codes the errors of its stream. Correction: for a failed read, use no continued session as visible for that event, record the error in the log, and continue the stream. Add a test with a directory that fails one time.
- [x] `SessionsGraphHiddenSessionTests.swift:416` (new, test) — The order of the events is not fixed in `aLostSessionGivesNoLaterChange` and `aSessionThatComesLaterGivesItsChanges`. The text "The endpoint then tested the change for each client" is not correct: `ChangeLog.append` gives the entry to the subscribers one after the other, in the order of the keys of a dictionary, and the device can be the first. Failure: the device gets its change, the test calls `viewers.own(...)`, and only then the log tests the same change for the external client with the new sessions. The first case then waits for a second change that never comes, until the time limit. Correction: after the device got the change, await the log, for example with a read of the cursor of the endpoint, because the actor answers only after `append` ends.
- [x] `SessionsGraphHiddenSessionTests.swift:218` (new, test) — The two sides of `aHiddenContinueGivesNoEvent` do not use two different directories. `externalEvents` registers the hidden session in the directory of the side with no continue too. The header of the file (line 6) and the Tests part of this card say one directory with the hidden session and one without it. Correction: register the session only for the side with the continue and for the clients that see it.
- [x] `SessionsGraphHiddenSessionTests.swift:214` and `:215` (new, test) — No call gives the parameters `until` and `sessions` of `externalEvents`. Thus no case starts with a row that already has a continued session, and no case has two continues. Add the cases: a first continue that the client can see and then a hidden one, two hidden continues, and a hidden continue that the client can see later and then a second hidden one. Use `sessions` for the first row, and remove `until`.

## Review Findings (2026-12-06 19:36)

Second security review by hand, of the state 614b5045 against main 73c22ce3. The lines are those of 614b5045. The host code is FoundationModelsACPAgent origin/main 7f5304ac, and the client code is TestudoApp origin/main c267302d. The findings 1, 2, 3, 4, 5 and 7 were run with the filter file of 614b5045 and stub types outside the repository. The findings 6 and 8 are from a read of the code. No finding changes a public signature. In the first review, 8 of the 9 items are verified and checked. The item of the two files with one id stays open, because its cause is not corrected in all places (findings 4 and 5).

- [x] `SessionsGraphExternalChanges.swift:143` and `:164` (new, a regression against 73c22ce3) — An external client does not get the first event any more. The first element of the stream of the host has no session and has the progress of the index now (`ExternalSessionIndex.externalSessionChanges(folder:)`). The filter starts with the same progress from its page, thus `progress != answeredProgress` is false and the element gives no event. On main, each client gets it. Failure: the index is complete, and an external client subscribes to learn this. `AppModel.waitForIndex(of:on:)` of TestudoApp is such a read, and the document of `ExternalSessionEndpoint.externalSessionChanges(folder:)` there promises the first element. On main it ends at once; with this filter it waits until a different change comes. Also, a client that read the list with an index that is not complete, and then subscribes after the index completes, gets no progress. Correction: give the client each change that has no row in `changed`. A continue always has a row, so such a change is the same with and without the hidden session. Let the fake host send the first element as the real host does, and compare the events with it.
- [x] `SessionsGraphExternalChanges.swift:125` with `SessionsGraphExternal.swift:523` (new, a regression against 73c22ce3) — A row that the index adds after the start of the stream and before the read of the start state gives no event. Main sends it. The text "a client starts the subscription first and reads the sessions after that" is only in the Swift source, not in the schema, and it is not sufficient: the GraphQL tunnel of the host answers `_sah/graphql/subscribe` at once and starts the stream in a task later, so the client does not know when the start state was read. `ExternalSessionLibrary.followOnce` of TestudoApp sends the subscription and the first page together. Failure for an external client with this order: the stream starts, the page of the client is read, the index reads file X, the filter reads its start state with X. The change of X is equal to the start state and gives no event. The client never gets X until the file changes. On main the client gets X. The agent and a user device have no filter, so they lose nothing. Correction: read the index also before the start of the stream. After the second read, give the client one event with the rows that are different between the two reads, as the client sees them, and then read the stream. Add a test whose index adds the row to its page and to the stream during the start.
- [x] `SessionsGraphExternalChanges.swift:216` (the rest that the implementer names, near the fourth item of the first review) — A hidden continue and then a visible change of the same row, both between the start of the stream and the read of the start state, give two events: the old row and then the new row. With no continue, there is no event. The client learns that the server sent the old row again, and thus that a hidden continue is probable. It does not get the id, and the time is only the short time of the start. A client can subscribe again and again, but it must hit the two changes of one row in that time. Correction: with the two reads of the finding above, a row that is equal to the row of the first read or of the second read, as the client sees them, gives no event during the start. Add this case to `continueCases`.
- [x] `SessionsGraphExternalChanges.swift:233` (same cause as the fifth item of the first review) — `forget` compares only the number of the files. When the start state does not have the removed file any more, the filter forgets the file that stays. Failure: files A and B have one id; A goes away after the start of the stream and before the read of the start state, which then has only B. The removal in the stream has one id and the filter has one path, thus the filter asks no index and removes the last row of B. A hidden continue of B then gives the row of B at the time of the continue. With no continue, there is no such event. Correction: ask the index which files stay at each removal, also when the numbers are equal. Add a test.
- [x] `SessionsGraphExternalChanges.swift:234` (new, same cause as the fifth item of the first review) — A file that goes away and comes back before the filter reads the index is lost for the client. Failure: files A and B have one id; the index removes A and reads A again with the same data, for example after a move and a move back; the filter then handles the removal, and the index has A and B, thus the last row of A stays. The client got `removed` with the id and removed its row. The new row of A is equal to the last row and gives no event. Main sends the row. Correction: after a removal by id where files stay, the client has no row of this id. Put the rows that stay, as the client sees them, in the same event as the removal, and keep them as the last rows. The event is then the same with and without a hidden continue. Add a test with the two changes in the stream before the first read.
- [x] `SessionsGraphExternalChanges.swift:145` (new) — The start state does not use one access value. The filter gives `sessions` and not `sessions.now` to `visibleSessions`, and `eachSession` reads the viewer for each session of the directory. `visiblePart` uses `.now` for this reason. Failure: a directory with 5000 sessions and one row with a continued session gives 5001 calls of `SessionAccessSource.sessions(ofClient:)` at one start. In the host, each call filters all owners and all starters under the lock that each outbound path also needs. When the access changes during the loop, the start state has sessions of two access values, an answer that the client never could get. Correction: use `sessions.now`. Add a test that counts the calls of the source.
- [x] `SessionsGraphExternalChanges.swift:234` (new, memory) — The key of a removed session stays. `lastRows[id] = lastRows[id]?.filter { ... }` writes an empty dictionary when no file stays, and does not remove the key. Failure: a subscription that runs for days keeps one id and one empty dictionary for each session file that came and went. The row itself goes away, and all of it goes away with the subscription. Correction: remove the key when no file stays.
- [x] `SnapshotsGraphChanges.swift:216` and `SnapshotsGraphSchema.swift:355` (older, also on 73c22ce3, from 743a0223) — `SnapshotChange.owner` and `Checkpoint.owner` give an external client the id of a session that it cannot see. Two sessions of one working directory share their checkpoints, and `canSee` tests only `sessionId`. Failure: a client owns session S, and a hidden session H of the same folder makes a checkpoint; the client gets a change of S with `owner` H, and the time. The schema documents the shared checkpoints, so the change of the files is not the fault, but the id of H is against the rule of this card. Correction: the coordinator decides. One possible rule: an external client gets `sessionId` as the `owner` when it cannot see the maker. Use the rule in the query and in the subscription.

## Review Findings (2026-12-06 20:31)

Third security review by hand, of the state fcea6d71 against main 2666fc65. The lines are those of fcea6d71. The host code is FoundationModelsACPAgent origin/main 80d14487. The findings 1, 2 and 5 were run with the filter file of fcea6d71 and stub types outside the repository. The findings 3 and 4 are from a read of the code. The eight items of the second review and the open item of the first review are corrected for the cases that they name.

- [x] `SessionsGraphExternalChanges.swift:305` (same cause as the third and the fourth item of iteration 2: a row of the stream that is older than the last read) — `rowsOfRead` keeps only the row of the last read as `older`. A second read of the index before the filter got the older rows of the stream loses the row before the first read. Failure for an external client: the files A and B have one id. After the start of the stream and before the second read, the index removes A, a hidden continue of B comes, and then B changes from v1 to v2. The first event has v2 and `older` is v1. The removal in the stream reads the index again and `older` becomes v2. The row v1 with the hidden continue is then different from each known row, and the client gets two more events: the old row v1, and then v2. With no continue, the client gets neither of them. The same occurs after the start with two removals of one id, a hidden continue and a change, when the filter is later than the index. The client learns that a hidden continue is probable, with no id. Correction: keep each row that the stream can still give, or keep the `older` row of the first read when a second read comes. Add the two sequences to `continueCases`. MOVED, not corrected: this finding is open on the card 01M977DHX0FX332ZPD7CDS1QEX and does not count here.
- [x] `SessionsGraphExternalChanges.swift:369` (new in iteration 3, from the correction of the third item of iteration 2) — The row `older` stays also when the stream cannot give it any more. Failure for an external client: B changes from v1 to v2 after the first read and before the start of the stream. The first event has v2, and the stream has no change of B, so `older` stays v1 with no time limit. Later the file goes back to exactly v1, for example a restore from a backup that keeps the size and the time. The filter drops the row as an older row. The client keeps v2 until the next different change of B. Main sends the row. Correction: end the compare with `older` when the stream cannot give an older row. A change that comes after the second read is not older. Add a test with a change before the stream and a later return to the first row.
- [x] `SnapshotsGraphSchema.swift:172` with `:223` and `SnapshotsGraphChanges.swift:244` (new in iteration 3, from the correction of the eighth item of iteration 2; a regression against 2666fc65) — `visibleOwner` uses `canSee`, which knows only the sessions that the client owns or started. The `sessions` endpoint also shows the subagents of these sessions and the sessions that they started. Failure: an external client owns S, and the subagent C of S changes a file. `SnapshotHook` makes the checkpoint with C as the owner, and `ConnectionTable.viewer(of:)` has no nested session in its sets. `checkpoints(sessionId: S)` and `changes` give `owner` null. Main gives C, and `session(id: C)` shows C to the same client. The schema says "Null when you cannot see that session", and this is not correct here. Correction: use the rule of the `sessions` endpoint for the owner, with the chain of anchors from the host; or the coordinator decides that null is correct, and the schema text then says "Null when you do not own that session and your connection did not start it". Add a test with a subagent as the owner, for the query, the list, the rollback and the feed. Include an owner that the client cannot see in this test.
- [x] `Goldens/snapshots.graphql:36` and `:82` (new in iteration 3, a user of the changed type) — SnapshotViewKit origin/main afce246 reads `owner` as a value that is never null: `TimelineValues.swift:158` decodes `String`, and `TimelineChange.swift:27` has `String`. Failure: an app with SnapshotViewKit is an external client, and one checkpoint of the timeline has a hidden owner. The decode of `checkpoints` fails for the full list, so the client has no timeline, and the decode of the change fails too. On main the client gets the timeline. The agent and a device of the user never get null, so TestudoApp has no fault today, and no build breaks. `HookCompositionTests` of ACPAgent also decodes `String`, but with no viewer. Correction: send a card to the board of SnapshotViewKit to make `owner` optional in the two types, and do it before an external client uses the package.
- [x] `SessionsGraphHiddenSessionTests.swift:361` (new in iteration 3, test) — The case "before a remove and a new read of the row" depends on the speed of the machine. `subscribe` starts a reader task that reads the stream at once (`GraphQLRun.swift` in FoundationModelsExtras), while `externalEvents` does the steps of the phase. The filter reads the index at the removal. When the reader is early, the index has no row, and the client gets the removal and then the row in a second event. When the reader is late, the removal has the row, and there is no second event. Failure: the run with the continue and the run with no continue get different orders, and `with == without` is false although the filter is correct. Correction: put the removal and the new read in an order that the test controls, for example the event of the removal before the next step, or the two steps before the reader can read the index. Do this for each phase where a step after a removal changes a row of the same id.

## Review Findings (2026-12-06 21:05)

Fourth security review by hand, of the state 53b71864 against main 6ae0fffc. The lines are those of 53b71864. The host code is FoundationModelsACPAgent origin/main 204d3b04. The first finding was run with the real feed and the real `ChangeLog`, and the second one with the real filter file, each with stub types outside the repository. The other findings are from a read of the code. In the third review, four items are verified and checked. The first item stays open: its two sequences are corrected, but its cause is not (second finding here).

- [x] `SnapshotsGraphChangesTests.swift:707` with `:716` and `:734` (new in iteration 4, test; the reason for "do not push") — `theOwnerFollowsTheSessionsEndpoint(isOwnedRoot: true)` depends on the speed of the machine. Each turn of the loop ends with a rollback. The rollback sends a change of the store, and the test does not read it. The next turn makes a new endpoint over the same store and reads the cursor at once. The feed is usually the same one, because the filter of the old subscription holds it until a later task removes the subscriber. The task of the feed puts the rollback into the log with no order to the cursor query. Failure: the rollback comes into the log after the cursor. The first event of the turn is then the rollback of the turn before, with the owner of that turn, and the compare with `expected` fails although the code is correct. Evidence: a program with the same order and 5 ms of work between the rollback and the cursor gave the wrong owner in 9 of 60 runs with free threads, and in 57 of 60 runs with busy threads. The test itself was not run. Correction: read the change of the rollback from `responses` in the same turn and compare its owner too, or make a new `Fixture` for each maker.
- [x] `SessionsGraphExternalChanges.swift:470` with `:368` and `:444` (same cause as the third and the fourth item of iteration 2 and the first item of iteration 3: a row of the stream does not tell if it is older than the last read) — A hidden continue still changes the events in some orders. A hidden row that is equal for the client ends `isAheadOfStream` (line 470), also when older rows of the file are still in the stream. A hidden row of a file that the client does not have makes a read of the index, and the read can have a newer row. All runs start with the files A and B of one id, and B has the value v1. (1) During the start: a hidden continue of B, and then B changes to v2. After the start, B goes back to v1 before the filter reads the stream. The client gets v2, v1, v2, v1. With no continue it gets v2, v1. (2) B changes to v2 before the stream starts. After the start of the stream and before the second read come a hidden continue of B and the return to v1. The client gets v2 and v1. With no continue it gets nothing. (3) During the start: a hidden continue of B, and then the removal of B. After the start, the file B comes back with any value before the filter reads the stream. The client gets the row of B in one more event, before the removal. Of 1850 sequences with at most three steps and one hidden continue, 67 give a difference (169 with the filter of fcea6d71). No sequence loses a row for ever (28 with the filter of fcea6d71), and there is at most one read of the index for each change. The client learns that a hidden continue is probable, with no id. Main sends an event for each hidden continue, so main is not worse. Correction: the state of the filter cannot decide this from the rows alone. A filter that always asks the index still gives 27 differences. Let the host give a sequence number in each page and in each change, and drop each change that is not newer than the last page; or the coordinator accepts this rest and the document of the filter names it. Add the three orders to `continueCases`. MOVED, not corrected: this finding is open on the card 01M977DHX0FX332ZPD7CDS1QEX and does not count here.
- [x] `SnapshotsGraph.swift:181` with `SnapshotsGraphSchema.swift:200` (same cause as the third item of iteration 3) — With no `directory:`, the owner is null for a subagent that the client can see. Failure: ACPAgent origin/main gives no directory (`AgentHooks.swift:138` and `:147`). An external client owns S, and the running subagent C of S makes a checkpoint. `checkpoints(sessionId: S)` gives `owner` null, main gives C, and `session(id: C)` shows C to the same client. The schema text "Null when you cannot see that session" is then not correct. Nil shows less and never more. Correction: the coordinator accepts this until ACPAgent gives the directory, and ACPAgent gives the same directory to each endpoint and to each capability. Read the next finding first.
- [x] `SnapshotsGraphSchema.swift:283` and `SnapshotsGraphChanges.swift:303` (new in iteration 4, a decision of the user) — With a directory, an external client reads the timeline of each session that a visible session started, and not only of a subagent. A subagent in ACPAgent has the key of its parent, so its timeline shows nothing new. A started session can be in a different folder, and ACPAgent has one timeline for each folder. Failure: the client owns S in the folder F, and the agent of S starts T in the folder G. `checkpoints(sessionId: T)` gives the files, the diffs, the labels, the tool call ids and the times of each checkpoint of G, also those of hidden sessions, and the client owns no session in G. `session(id: T)` and its messages do not show this. EXTRAS-9 rule 4 says that an external client sees only the sessions that it owns, and their folders, and the catalog contract says that `snapshots` keeps its own access rules. Nothing changes while no host gives `directory:`, so this can be on the main of this repository. Correction: ask the user before ACPAgent gives the directory, and write the decision into EXTRAS-9 rule 4.
- [x] `SessionsVisibility.swift:304` with `SnapshotsGraphSchema.swift:200` and `:283` (new in iteration 4) — A query of an external client now reaches an `assertionFailure`. On main, `checkpoints` reads no directory, and only the feed of the sessions has this assertion. `RouterSessionDirectory.summary(of:)` can throw an error of the recording roots of the host at run time. Failure: the read fails while an external client asks for `checkpoints`. A debug build stops the process. A release build gives an empty list or a null owner, and `session(id:)` gives an error for the same failure. Correction: let the query throw a coded error, as the sessions endpoint does, and keep the fall back to the session alone only for the two feeds. Add a test with a directory whose `summary(of:)` fails.
- [x] `SnapshotsGraph.swift:49` and `MultitoolTelemetry.swift:415` (new in iteration 4, documentation) — The two texts are not correct any more. The text of `SnapshotsGraph` says that an external client sees only the sessions that it owns or that its connection started. With a directory it also sees their subagents and the sessions that they started. The text of `sessionAnchorChainReadFailed` names only the change feed of the `sessions` endpoint. The queries and the feed of the `snapshots` endpoint write this record too. Correction: write the new rule in the two texts.
- [x] `ExternalSessionHostFixtures.swift:423` (new in iteration 4, the script idioms.sh) — ReplaceForEachWithForLoop: replace use of '.forEach { ... }' with for-in loop.

## Review Findings (2026-12-07 06:40)

Fifth security review by hand, of the state 0e60f170 (with the correction 186c705a) against main 2f7a4801. The lines are those of 0e60f170. The host code is FoundationModelsACPAgent origin/main c8ec3a05. The first and the second finding were traced by hand. They were also run in a model program with the real filter file of 0e60f170 and the real `SubscriberBuffer` of ACPAgent, with stub types outside the repository (/private/tmp/claude-501/s/081243763839/scratchpad/review5-aphff0e/comb). The third finding was run in a model of the table of endpoints. The fourth finding is from a read of the code. The six items of the fourth review are corrected, or closed by a decision of the coordinator, and are checked.

- [x] `SessionsGraphExternalChanges.swift:71` with `:73` and `:474` (new in iteration 5; same cause as the second item of iteration 2: the filter does not know the state that the client has; the first reason for "do not push") — The filter starts with the rows of its first read (`before`), and it drops each row of the stream that is equal to what the filter has. The client reads its own list at a different time, so it can have a row that the filter does not know. Failure 1, with the order that the documents ask for (subscribe, then read): the index has B=v1, and the two reads of the start give v1. B changes to v2, the client reads its list and gets v2, and B goes back to v1 before the filter reads the stream. The buffer of ACPAgent combines the two waiting changes of one id into one element, v1, while its relay is behind. The filter drops v1 because it is equal to `before`. The client keeps v2 for ever, and main sends v1. Failure 2, with a host that combines nothing: B changes to v2 after the first read and before the start of the stream, the client reads v2, and B goes back to v1 before the second read. The two reads are equal, the filter drops the v1 of the stream, and main sends it. A removal and the same row again is the same case, for example a rebuild of the index. No hidden continue is necessary. The program of the fourth review did not find this, because its client always had the rows of the first read, and its host did not combine changes. `docs/SECURITY.md:338` says "it never loses a row", and that is not true. Correction: do not drop a row of the stream only because it is equal to a row of a read that the client did not get. For example, drop a row only when it is different from the last row of the same file in the stream or in a read only by hidden continued sessions, and send a row that is equal to that last row, as main does. Let `FakeExternalSessionHost` combine the waiting changes of one id as the host does. Add the two failures, with a list read of the client at each step of the start, to the tests and to the program of the card 01M977DHX0FX332ZPD7CDS1QEX. Then correct the sentence of `docs/SECURITY.md`.
- [x] `SessionsGraphExternalChanges.swift:301` (same cause as the first item of iteration 2: the client does not get the first event) — The ACPAgent buffer replaces a waiting element that has only the progress with a newer element. A hidden continue during the start thus replaces the first element. The filter then hides the row, and the guard at `:301` gives no event. Failure: with the hidden continue, an external client gets no event until the next change. Without it, the client gets the first event with the progress. Main gives an event in both cases. A client that waits for the first element, as `AppModel.waitForIndex(of:on:)` of TestudoApp does, waits with a complete index. The model gave 0 events with the hidden continue and 1 event without it. The tests do not find this, because the fake host does not combine. Correction: the first element of the stream always gives an event with its progress, also when its rows are all hidden. Add a test with a host that combines.
- [x] `SessionsGraphHiddenSessionTests.swift:821` (new in iteration 5, test; the second reason for "do not push") — `try #require(released == nil)` depends on the order of the tasks of parallel tests. Each call of `SessionsGraph.endpoint(of:)` runs the filter of the table of endpoints (`SessionsGraph.swift:345`), and that filter loads each weak entry. The load is a short strong reference. When the load of a parallel test comes at the time when `first` goes out of scope, `released` is not nil, and the test fails although the code is correct. Evidence: a model of the table with the same code gave 4 failures in 200000 runs with 4 busy threads, and 5 failures in 1000000 runs with 8 threads that wait 1 ms. Correction: do not require the release of an endpoint that a parallel task can load. For example, let the test remove the entry of the directory through an internal hook of the table, or test the rule with an endpoint that the table does not hold.
- [x] `ExternalSessionHostFixtures.swift:538` and `:546` (same cause as the seventh item of iteration 4) — `before.forEach(apply)` and `after.forEach(apply)` are new in this branch, and they are in the same file as the corrected line. The script idioms.sh finds only `.forEach {`, so it does not show them. Correction: use a for-in loop.

## Review Findings (2026-12-07 07:00)

Sixth security review by hand, of the state ee3ce69b (with the correction 6434bf7a) against main 498be0c5. The lines are those of ee3ce69b. The host code is FoundationModelsACPAgent origin/main 1310adb9. The two findings are from a read of the code and of the card. A model program with the feed of 6434bf7a and the real `SubscriberBuffer` conformance of ACPAgent, with stub types outside the repository (/private/tmp/claude-501/s/081243763839/scratchpad/review6-aphff0e/comb), gave no lost row and no missing first event. The four items of the fifth review are corrected and are checked. For the first two items the correction is that the code is gone: the filter and the two reads of the start are removed, and the resolver and `SessionsToolContext.externalSessionChanges` are equal to main. From a read, the new tests `aRowThatGoesBackReachesTheClient` and `eachChangeWithNoRowGivesAnEvent` also pass with the filter of 0e60f170, because the fake host does not combine changes; they keep the new behavior, and they do not show the old fault. The test of the access source does not require the release of an endpoint any more, and the fake host has no `forEach`.

- [x] `SessionsGraphExternal.swift:668` with `SessionsVisibility.swift:64` and `SessionsGraphHiddenSessionTests.swift:312` (same cause as the sixth item of iteration 2, `SessionsGraphExternalChanges.swift:145`: one event does not use one access value) — The resolver of each event calls `context.sessions.hidingContinuations(of:)`. In a subscription, `context.sessions` has the access source, and each read of `viewer` calls `SessionAccessSource.sessions(ofClient:)`. When a row has a continued session, `hidingContinuations` reads `externalViewer` one time, `visible(among:limit:anchors:)` reads it one time, and `sees(anchorChain:)` reads it one time for each session of the directory. Failure: a host gives `ConnectionTable` as the source, and the directory has 5000 sessions. Each change of an external row with a continued session then makes 5002 calls for each external subscriber, and each call filters all owners and all starters under the lock of the host. When the access changes during the loop, the event has the continued sessions of two access values, an answer that the client never could get at one time. The filter of 0e60f170 used `sessions.now` for this reason. 6434bf7a removed it, and `SessionsVisibility.now` has no caller now. The test `theStartReadsTheAccessOnce` does not find this: the first element of the fake host has no row, so `hidingContinuations` returns before it reads the directory, and the number of reads does not depend on the number of sessions. No host gives a source today (ACPAgent 1310adb9 has no `accessSource:`), so main is not worse today. Correction: use `context.sessions.now.hidingContinuations(of:)` in the resolver of the event. Change the test: the host sends a change with a continued row after the first element, and the test compares the number of reads with 1 session and with 20 sessions. (corrected by 876c3240, review 2026-12-07)
- [x] `.kanban/tasks/01M977DHX0FX332ZPD7CDS1QEX.md:17` with `:20`, `:22`, `:24`, `:30`, `:31` and `:38` (new in iteration 6, the card of the rest) — The card still tells the rest of the filter that 6434bf7a removed. The title and the text say "in rare sequences" and "Main sent an event for each hidden continue, so the new state is better". After 6434bf7a, each hidden continue of a row gives one event with the row and no different field, as on main. The evidence boxes ask for the program of 1850 sequences and for a known issue test, and the acceptance asks that "the same program gives 0 differences". The comment of the coordinator on that card says that the program and the test are gone. Failure: a reader of the card thinks that the rest is rare and smaller than on main, and that the boxes can be done as written. docs/SECURITY.md and the comment of the coordinator are correct. Correction: write the rest of 6434bf7a in the title, in "What stays open", in the evidence boxes and in the acceptance, for example "a hidden continue of a row gives no event to an external client". Keep the decision of the user. (corrected by ecef6b21, review 2026-12-07)