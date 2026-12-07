---
comments:
- actor: claude-code
  id: 01m96rh94rvf8pc8hnmh7ky2jd
  text: |-
    ### The code table — accepted by the coordinator (2026-12-06)
    - NOT_FOUND replaces INVALID_SESSION_ID for a reference with no match.
    - INVALID_SESSION replaces INVALID_SESSION_ID for a text in no id form, and INVALID_VALUE, INVALID_TAG, MISSING_TAGS, INVALID_FOLDER and BLANK_TEXT.
    - INVALID_QUERY replaces BLANK_TEXT of a search query.
    - EXTERNAL_CLIENT_READ_ONLY replaces UNTRUSTED_CLIENT.
    - Condition: for each old code that becomes INVALID_SESSION, the message names the parameter and the rule that it broke, and a test proves it.
    - The list of old and new codes is in the documentation of the endpoint version in the code, and on this card. The version goes from "1" to "2". The feed gets the aliases `sessionsChanges` and `since`.
  timestamp: 2026-12-06T22:45:30.392004+00:00
- actor: wballard
  id: 01m96vwz9va6rz3zf3q2ces1pa
  text: |-
    ### The decisions on the codes (version 1 to version 2 of the endpoint)
    | old code | new code | where |
    |
- actor: wballard
  id: 01m96vwzgyravngsvmgp6mzqm6
  text: |-
    ### implement — changed
    - evidence: 5383e306. New `SessionsErrorCodeTests.swift`. The tests failed before the code. Full run: 3701 tests in 309 suites pass.
    - next: review
  timestamp: 2026-12-06T23:44:19.486231+00:00
- actor: claude-code
  id: 01m96wqmcqx3zrcyav416gs42d
  text: |-
    ### review — findings
    - evidence: the part by hand of 5383e306~1..5383e306. 7 findings: SessionsToolText.swift:336, SessionSearchRequestReader.swift:193, SessionsToolText.swift:304, SessionsGraphSearch.swift:51, SessionsErrorCodeTests.swift:169, SessionsRefusal.swift:4, SessionsGraph.swift:381. The five rule scripts give no finding on the 31 changed files (Swift files only).
    - the card file: the comment with the code table has a table line of hyphens, and the kanban tool read it as the end of the front matter. The title is now "Untitled", the dependency on 00qd8cw is lost, and the old front matter is in the description. This review did not repair it.
    - next: implement corrects the 7 findings. The engine part of the review is open.
  timestamp: 2026-12-06T23:58:52.823122+00:00
- actor: claude-code
  id: 01m96wryhtygqjt8wh89rkchwd
  text: |-
    ### review — findings
    - evidence: this record replaces the count of the record before it. The part by hand has 8 findings. The new one is SessionsRefusal.swift:141: the contract changed at TestudoApp d3296ea2, after the commit, and the text of the tool must start with INVALID_QUERY.
    - next: implement corrects the 8 findings. The engine part of the review is open.
  timestamp: 2026-12-06T23:59:35.994294+00:00
- actor: claude-code
  id: 01m96wtb1a3sb31bjgnwevjy0s
  text: |-
    ### The code table, written again as a list (2026-12-06)
    A line of hyphens in the first comment with this table damaged the card file. The title, the dependency and the description are repaired. Do not write a table with a line of hyphens in a comment.
    - INVALID_SESSION_ID, a reference with no match: NOT_FOUND, for `id` of each operation and mutation, and `@session` of a search.
    - INVALID_SESSION_ID, a text that is not a full id: INVALID_SESSION, for `parent`, `startedBy`, `fromSession`, `sessionId` and `searchSessions(session:)`.
    - INVALID_VALUE, INVALID_TAG, MISSING_TAGS, INVALID_FOLDER: INVALID_SESSION, for a value of a session.
    - BLANK_TEXT: INVALID_SESSION, and INVALID_QUERY for the query of a search.
    - UNTRUSTED_CLIENT: EXTERNAL_CLIENT_READ_ONLY, for start, continue and rebuild by an external client.
    - All other codes stay. The message of each INVALID_SESSION names the argument and its rule. A hidden session and a missing session give the same code and the same text.
    - `SessionChange` has the five fields of `IDChange` with the same types. It is our own type until Extras has a public init of `IDChange`.

    ### finish iteration 1 — findings
    - implement: changed
    - test: green — swift test on 5383e306, 3701 tests in 309 suites passed
    - commit: 5383e306
    - review: findings — by hand, 8 items, on the card; the engine part is in progress
    - decision for SessionSearchRequestReader.swift:193: a wrong `folder:` token of the query gives INVALID_QUERY, and a wrong `folder` argument gives INVALID_SESSION
  timestamp: 2026-12-07T00:00:21.546724+00:00
- actor: claude-code
  id: 01m96xpz3nr0k7p5s9wj4xe4zf
  text: |-
    ### review — findings
    Scope: 89e1803f..ad24d61d (950b9ee0 and ad24d61d), by hand, for the finding `SessionsGraphSearch.swift:51`. The commits close the leak of that finding and break no answer that was correct: push. The findings below stay open. Each path is below `Sources/FoundationModelsMultitool/Capabilities/Sessions/` or `Tests/FoundationModelsMultitoolTests/`.

    New with these commits
    1. `SessionsToolSearchOperation.swift:216` The visible set is slow with the Router directory. `eachSession()` examines each session of the server, and `anchor(of:)` calls `directory.summary(of:)` for each session that has an anchor. In Router, `summary(of:)` of a session that is not live reads each `index.md` again (`recordedSummaries()`, no cache). Failure: a server with 1000 recorded sessions, of which 200 have a recorded starter, does about 200 full reads of 1000 files for one `searchSessions` of an external client, and again for each page. A call with `session` of a visible session does this work too, but the set of that one id is sufficient. The first page also ranks the full index two times (line 219). Find the anchors in the list that the directory gave, and use the one id for a call with `session`.
    2. `SessionsGraphExternal.swift:300` The same cause: each continuation that is not live does one full read of the recorded sessions. Failure: a page of 50 rows with one recorded continuation each does 50 full reads.
    3. `SessionTranscriptSearcher.swift:49` The public documentation of `SessionSearchRequest.sessions` is not correct now. It says that the set is for the tokens of the query and that `nil` is each session that the caller can see. For an external client the set is now the visible sessions with no token, and the second search gives `nil` for a caller that cannot see each session. It also does not say that an empty set is no session, or that the searcher applies the set before the limit and the cursor. The correction needs these two rules. Failure: a host that reads an empty set as no filter, or that filters after the limit, obeys the text and opens the leak again.
    4. `SessionsSearchVisibilityTests.swift:78` No test has an external client that can see no session. The client always owns one session. Failure: code that gives `nil` in place of an empty set passes each case, and the cursor of the hidden sessions is in the answer again. There is also no case for a visible recorded session, a visible archived session or a visible child: remove `includesRecorded: true` from `eachSession()`, and the tests of this file still pass.
    5. `SessionsGraphExternalTests.swift:606` The test of `continuedSessions` has no hidden session and no visible session. The two continuation ids are not in the directory. Failure: code that checks only that the session exists, with no visibility rule, passes, and code that always gives an empty list to an external client passes. Register one hidden and one owned continuation, and expect only the owned id.

    Older faults against the rule "an external client learns nothing about a hidden session"
    6. `SessionsGraphChanges.swift:279` `Query.cursor` gives the cursor of the newest change of all the sessions. The text is `<epoch>:<sequence>` (`ChangeLog` of Extras), and the sequence increases by one for each change, also of a hidden session. Failure: a client that can see no session reads `cursor` each second, and learns the number and the time of the changes of the hidden sessions. The `cursor` of two visible changes tells the same count.
    7. `SessionsGraphSchema.swift:268` and `SessionsGraphSchema.swift:269` The filters `parentId` and `startedById` of `sessions` and `sessionPage` take a hidden id. Failure: a client owns a fork whose original is hidden. `Session.parent` is null, but `sessions(filter: {parentId: "<hidden id>"})` gives the fork, and an id that does not exist gives an empty list. The client thus learns that the hidden id is the original. `startedById` has the same fault for a session that a hidden session started.
    8. `SessionsGraphExternal.swift:526` `externalSessionChanges` tells an external client about a new hidden session. After a continue, the importer of ACPAgent calls `index.republish`, which sends the row of the source again because it has one more copy. ad24d61d removes the copy from the row, but not the event. Failure: the client gets a `changed` row with no change of a field, and learns that a continue made a session from this source, and when.
    9. `SessionsGraphChanges.swift:297` The subscription `changes` uses the viewer of its start until it ends. `forwardEvents` of ACPAgent reads the viewer one time. Failure: a client owns a session that it did not start, and subscribes. A different client takes the session. `session(id:)` is now null for the first client, but its subscription still gives the id and the time of each change, also of new subagents.
    10. `SessionsGraphTypes.swift:232` The title of a visible session can tell the name of a hidden session. The default name and the fork name of Router (`SessionDefaultTitle.usedNames`) avoid the names of all the sessions of the folder that are not archived. Failure: an external client renames its session to `alpha` and forks it. The fork has the name `alpha-fork`, or `alpha-fork-2` when a hidden session of the folder has the name `alpha-fork`. The cause is in Router.

    Verified with no finding
    - The visible set has the live, recorded and archived sessions: `includesRecorded: true`, no limit, and `nil` for each other filter. The searcher of ACPAgent uses the same directory query, so no visible session is lost. The archive flag stays in the request.
    - The searcher of ACPAgent (origin/main ac8139cf) applies the set before it counts for the limit and the cursor. An empty set admits no session.
    - A set that comes from the query has only visible sessions: `sessionFilter` is its one source, and it filters `eachSession()`. A hidden full id in the query gives an empty set, as a missing id does.
    - The cursor of a search is only an offset. A cursor of a different viewer gives no hidden session. A change of the visible set between two pages can repeat or skip a visible session, as each change of the index does.
    - The second search gives only its external sessions. Its results, cursor and unavailable folders are not used, and its error is the same SEARCH_FAILED.
    - `session`, `inbox`, `parent`, `startedBy`, `children`, `pinnedSessions`, `recentSessions`, the sender of a message, the references, the send, the reply, the share and the change mutations give the same answer for a hidden and a missing session.
    - By a read of the tests: without 950b9ee0, five of the seven search cases fail, and the case of the owned session and the case with no argument are controls. The test of `continuedSessions` fails without ad24d61d. The comparison has each field of the page, but not the fields below `hits`, which are empty in the fake searcher.

    Step record
    - evidence: 10 findings, 5 new and 5 older: SessionsToolSearchOperation.swift:216, SessionsGraphExternal.swift:300, SessionTranscriptSearcher.swift:49, SessionsSearchVisibilityTests.swift:78, SessionsGraphExternalTests.swift:606, SessionsGraphChanges.swift:279, SessionsGraphSchema.swift:268, SessionsGraphExternal.swift:526, SessionsGraphChanges.swift:297, SessionsGraphTypes.swift:232. The five rule scripts give no finding on the 5 changed files.
    - not checked: no build and no test run, the engine part, the `snapshots` endpoint, the time of an answer as a signal, and the text of each error of the searcher.
    - next: push. Then implement corrects the findings. Findings 8, 9 and 10 can need a change in ACPAgent or Router.
  timestamp: 2026-12-07T00:15:59.605193+00:00
- actor: wballard
  id: 01m96yt5c7pjr4q02s33nt7kgb
  text: |-
    ### implement — changed
    - evidence: dac0247c on the branch session-catalog. swift test: 3717 tests in 310 suites passed (Extras a5f4930, with the merge of origin/main).
    - The eight findings of the first review are corrected. The leak is in 950b9ee0 and ad24d61d.
    - The first five findings of the security review are corrected:
      - The visible set reads the directory one time. The anchors come from that one list. A call with `session` uses only that one id.
      - `continuedSessions` reads the directory one time for a page, and not one time for each row. The external sessions of a search use the same step.
      - The documentation of `SessionSearchRequest.sessions` tells the rules of the set, of an empty set and of `nil`.
      - The tests have a client that can see no session, a visible recorded session, a visible archived session and a visible child, and a hidden and an owned continuation.
    - The first page of an external client still ranks the index two times. A searcher gives the external sessions only for a request with no session filter, so the present port cannot avoid the second search. A request flag for the external sessions can avoid it, but it changes the port and the searcher of ACPAgent.
    - A wrong search cursor still gives SEARCH_FAILED. Only the searcher of the host knows the form of its cursor, and the port has no error for it. This is on the card of the search (3szpszn).
    - next: review
  timestamp: 2026-12-07T00:35:12.903522+00:00
- actor: claude-code
  id: 01m96zb8z185br6czkegs57na6
  text: |-
    ### review — findings
    - evidence: the part by hand of dac0247c~1..dac0247c. 3 findings: SessionsGraph.swift:174 (the list of old and new codes does not have INVALID_QUERY for a wrong `folder:` token), SessionsToolSearchOperation.swift:224 with SessionsGraphExternal.swift:384 (no test of the hidden continuations in a search and in the subscription), SessionsVisibility.swift:104 (no test of the number of the reads).
    - earlier findings: the seven findings of the first review that this commit corrects, and the five new findings of the security review, are corrected in the code. The tests of the send, the `folder:` token, the reply, the unarchive and the blank query fail without their corrections, by a read of the tests. The read count has no test.
    - verified with no finding: `sessions(matching:)` and `summary(of:)` of Router (e678ef3d) read the same recorded sessions, so the one list has each anchor that the single reads had. A session that the client owns stays visible below a hidden parent. A list reads the directory at most two times, and a search of an external client with no session reference at most three times, for each number of sessions. This does not count the reads of the searcher. A single session still needs one read for each anchor of its chain. The text of the tool has the code one time, and the message of the endpoint has no code in it.
    - tool rules: the five scripts gave no finding on the Swift files of the three commits.
    - next: implement corrects the 3 findings. The engine part of the review is open.
  timestamp: 2026-12-07T00:44:33.633208+00:00
- actor: claude-code
  id: 01m96zcfb606kdv2p7g9aded9z
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — 950b9ee0, ad24d61d (on main), dac0247c
    - test: green — swift test on dac0247c, 3717 tests in 310 suites passed
    - commit: dac0247c (session-catalog), not pushed
    - review: findings — by hand, SessionsGraph.swift:174, SessionsToolSearchOperation.swift:224 with SessionsGraphExternal.swift:384, SessionsVisibility.swift:104; the twelve earlier findings are corrected; the engine part is open
  timestamp: 2026-12-07T00:45:12.934496+00:00
- actor: claude-code
  id: 01m9703gxq26xhd8bhfwphnhss
  text: |-
    ### A typed cursor error for the search port (coordinator, for ACPAgent, 2026-12-06)
    - New public error: `SessionSearchError.invalidCursor(String)`, which the searcher of a host throws for a cursor that it cannot read or that is too old.
    - The endpoint and the tool map it to INVALID_CURSOR. Each other error of the searcher stays SEARCH_FAILED.
    - It is a commit of its own on session-catalog, after the three findings of iteration 2. This replaces the accepted open point that a wrong search cursor gives SEARCH_FAILED.
    - After the push, send the commit id to the coordinator.
  timestamp: 2026-12-07T00:57:48.215130+00:00
- actor: wballard
  id: 01m970s84s3vbg2jg78tdyyrhc
  text: |-
    ### implement — changed
    - evidence: efee40b1 and 81222e79 on the branch session-catalog, head 8a8e2327 (with origin/main 73c22ce3). swift test: 3731 tests in 312 suites passed, with Extras e19286f and Router e678ef3d.
    - The list of the old and new codes tells that INVALID_FOLDER is INVALID_QUERY for a `folder:` token, and INVALID_SESSION for a folder argument. The other lines of the list agree with the code.
    - Only `SessionsVisibility.hidingContinuations(of:)` makes a `SessionsVisibleExternalSession`, and the endpoint makes its external sessions only from this type. So a caller cannot forget the rule. There is also one test for a search and one for `externalSessionChanges`.
    - Two tests count the reads of the directory, for a search and for `externalSessions`, with 1 and with 40 sessions. The counts are the same.
    - New public error `SessionSearchError.invalidCursor`. The endpoint gives INVALID_CURSOR only when the request has a cursor. Each other error of the searcher is SEARCH_FAILED.
    - The `search sessions` operation has no cursor, so it cannot give INVALID_CURSOR now. The text has the code at its start when it gets a cursor.
    - next: review
  timestamp: 2026-12-07T01:09:40.121682+00:00
- actor: claude-code
  id: 01m971n2qp1ejxd4bbsb3m01x5
  text: |-
    ### review — findings (the engine part of dac0247c)
    - evidence: `review sha 605de58b..73c22ce3`, run one time: 35 tasks attempted, 0 failed, 0 skipped. 3 findings confirmed and 7 refuted in the full range. 2 of the 3 confirmed findings are on this card. The engine part of dac0247c is complete.
    - The lines are those of 73c22ce3. Each of the two findings is in the code, on a line that this range added.

    The findings of the engine, word for word:

    - [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsGraphExternal.swift:332` `swift/initialization` — The init of SessionsGraphExternalSessionPage is async throws and awaits visibility.hidingContinuations(of:), which reads the session directory for each page. An init must do no slow work, and a caller cannot tell that building the object reads the directory. Move the visibility filtering into a named async method, such as `func visiblePage(of page: ExternalSessionPage, visibleTo visibility: SessionsVisibility) async throws -> SessionsGraphExternalSessionPage`, and have the caller invoke it. Keep the init a plain assignment of already-filtered values.
    - [x] `Tests/FoundationModelsMultitoolTests/SessionsErrorCodeTests.swift:150` `swift/optionals` — The test wraps its assertions in `if let answer { ... }`. When the binding fails, the assertions never run and the test still passes. A test must fail when it cannot check its intent, and it must not return early. The condition is also hidden in the branch, so a reader cannot see what the test requires for each case. Remove the optional binding from the assertions. Put the expected presence in the case data, for example a `Bool` on `CodeCase` that says whether the tool or the endpoint is checked. Then unwrap with `let answer = try (hash)require(answer)` in the branch that must run, so a missing value fails the test.

    The check of the two findings in the code:

    - SessionsGraphExternal.swift:332: the commit is dac0247c. The directory read occurs only for an external viewer, and only when a session of the page has a continued session. The init of `SessionsGraphExternalSessionChange` (line 384, also dac0247c) has the same cause. The engine refuted the finding on line 384, but the correction must remove the cause from the full file.
    - SessionsErrorCodeTests.swift:150: the commit is 5383e306, not dac0247c. `answer` is nil only when the case has no payload, so each case with a payload is checked now. A case with no payload and no document passes with no check. The `if let` on lines 154 and 158 has the same cause.
    - In the second finding, "(hash)" is in the place of the hash sign, because a hash word in a card becomes a tag.
    - refuted by the engine, on a line of this card: `SessionsGraphExternal.swift:384` `swift/initialization`, `SessionsVisibility.swift:110` `reuse/reuse`, `SessionsToolText+Search.swift:101` `reuse/reuse`, `SessionsErrorCodeTests.swift:154` and `:158` `swift/optionals`.
    - not checked: no validator matches `sessions.graphql`. This pass did not read dac0247c by hand, only the lines of the findings.
    - next: correct the two findings and the open findings of the part by hand.
  timestamp: 2026-12-07T01:24:52.086897+00:00
- actor: claude-code
  id: 01m971w8wxysvw2fjwmhdn06h2
  text: |-
    ### review — clean for 73b288cc (the part by hand only; the engine part is open)
    - evidence: 0 findings in 73b288cc~1..73b288cc, SessionsGraphChanges.swift. The five scripts gave no result on this file. This record is only for 73b288cc, and it changes no finding of this card.
    - verified, the type: `IDChange` of Extras e19286f has the same five fields with the same types as the old type. Its init makes `at` and the ids with the same conversions. `added` or `changed` has the one session, and `removed` is always empty, as before.
    - verified, the schema: the type name is still `SessionChange`, and the descriptions did not change. The commit does not change the golden file.
    - verified, the feed: the change log, the cursors, the order, RESYNC_REQUIRED for a lost range and the filter for an external client are not in the diff. One entry names one session, so a change of many sessions is many entries, and an empty change cannot occur. `SessionsGraphChangesTests` has the added and the changed entries, the resync and the external client.
    - verified, the old type: `SessionsGraphChange` was internal, and no sibling repository uses the name on its origin/main. Our sources, tests and docs have no use of it.
    - Extras: e19286f is on origin/main of Extras.
    - safe to push: yes.
    - not checked: the engine part is open for 73b288cc. No build and no test ran in this review.
  timestamp: 2026-12-07T01:28:47.773912+00:00
- actor: claude-code
  id: 01m972tnyjmf35a8c92yka3qah
  text: |-
    ### review — findings
    - evidence: the part by hand of efee40b1 and 81222e79, on 8a8e2327. 2 findings: SessionsGraph.swift:166 (the list of codes does not have SEARCH_FAILED to INVALID_CURSOR) and SessionsToolText+External.swift:101 (the cursor of the client is in our sentence with no quotation marks). The commits do not make main worse. The answer to the coordinator was: push.
    - earlier findings: the three findings of the section 18:44 are corrected.
    - verified, the list of codes: each line of the list agrees with the uses of the codes in 5383e306~1 and in 8a8e2327. Only the change of 81222e79 is not in it.
    - verified, the type: the init of `SessionsVisibleExternalSession` is fileprivate, its one property is a `let`, and only `hidingContinuations(of:)` calls the init. The endpoint makes its external sessions only from this type: in a page, in a change and in a search.
    - verified, the tests: the sources and the test files ran in a copy outside the repository, with one fault for each run.
      - With no rule in `hidingContinuations(of:)`, the test of `externalSessionChanges`, two tests of the search and the test of `externalSessions` fail.
      - With one read for each continuation, the two tests that count the reads fail: 2 and 40 reads for a page, 8 and 203 for a search.
      - With one read for each anchor, they fail too: 2 and 41, 12 and 363.
      - With no condition on the cursor of the request, and with no INVALID_CURSOR, the tests of the codes fail.
    - verified, the mapping: the first page gives SEARCH_FAILED for each error. A page with a cursor gives INVALID_CURSOR only for the new error. The second request of an external client runs only for a call with no cursor, so it gives only SEARCH_FAILED. A hidden session and a missing session still give the same empty page, also with a wrong cursor.
    - the contract also says INVALID_CURSOR for a cursor of another query. The card 01M96MB2X8XRYCFGSF83SZPSZN has this point, so it is not a finding here.
    - merge: the tree of 8a8e2327 is the same as a new automatic merge of its two parents.
    - tool rules: the five scripts gave no finding on the 14 Swift files of the three commits.
    - not checked: the engine part of efee40b1 and 81222e79, the commits after 8a8e2327, and the use of the new error in ACPAgent. In the copy, the tests that need a session of Router did not run.
    - next: implement corrects the two findings and the two open findings of the engine (the comment of dac0247c).
  timestamp: 2026-12-07T01:45:24.178564+00:00
- actor: claude-code
  id: 01m972wh29dm56mbdn94c82xhj
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — the three findings of iteration 2, and the typed cursor error
    - test: green — swift test on 8a8e2327, 3731 tests in 312 suites passed; swift test on 14ae7dbe, 3815 tests in 315 suites passed
    - commit: efee40b1 and 81222e79, on main with aefae278
    - review: findings — by hand: SessionsGraph.swift:166 (the list of the codes) and SessionsToolText+External.swift:101 (the cursor text; after the merge with read-session it uses the safe form, so only its test is open); engine on 605de58b..73c22ce3: SessionsGraphExternal.swift:332 and SessionsErrorCodeTests.swift:150; the engine part of the new commits is in progress
  timestamp: 2026-12-07T01:46:24.713466+00:00
- actor: wballard
  id: 01m97309vgap7xfx5cfc3ybtze
  text: |-
    ### implement — changed
    - evidence: 33ec27a0. The branch session-conformance 05b640ce has tag-rule and origin/main 44ba00d4. swift test: 3828 tests in 316 suites passed.
    - The list of the codes of version 2 has SEARCH_FAILED to INVALID_CURSOR.
    - The message already quotes the cursor, and a new test has a cursor with a line break.
    - The two external objects have an init that only stores. The resolver reads the directory.
    - The error code tests use the require macro, so a missing answer fails.
    - next: review
  timestamp: 2026-12-07T01:48:28.400185+00:00
- actor: claude-code
  id: 01m973assvz55r6tra9k9wr37p
  text: |-
    ### review — clean (33ec27a0, the part by hand only; the engine part of the new commit is open)
    - evidence: 0 findings in 33ec27a0~1..33ec27a0, read on 05b640ce. The five scripts gave no result on the 3 changed Swift files.
    - earlier finding SessionsGraph.swift:166 (the list of the codes): corrected. I compared each use of each code in 5383e306~1 and in 05b640ce. Each line of the list agrees with the code, and no changed code is missing. MISSING_MESSAGE_SOURCE and READ_FAILED are new codes of a new operation and replace no code. The list is documentation, so no test compares the full list. The tests of the codes prove the code of each line.
    - earlier finding SessionsToolText+External.swift:101 (the cursor in our sentence): corrected. The new test fails when the cursor is in the text as it is. `noTextMakesALineOrAField` also has this text with each line break. The empty cursor has no test of its own. The text uses the word form, and `aWordIsBareOnlyWhenItIsSafe` proves that an empty word has quotation marks.
    - earlier finding of the engine, SessionsGraphExternal.swift:332 (only in a comment): corrected in the two inits of the file, the page and the change. The two resolvers read the directory. No other init of the sessions sources is async. The type of the parameter is still `SessionsVisibleExternalSession`, so a caller cannot forget the rule. The correction is the form of the code, so no test can fail without it.
    - earlier finding of the engine, SessionsErrorCodeTests.swift:150 (only in a comment): corrected for the three places. The data of the case says what is checked, and a missing answer or reply fails the test. Each of the present cases has a payload or a document.
    - the older findings 6 to 10 of the security review are only in a comment here. They are on the card 01M96XR0Q8ZDR33ZGNFAPHFF0E, so this review did not read them again.
    - safe to push: yes.
    - not checked: the engine part. No build and no test ran in this review.
    - next: run the engine review. The card stays in review.
  timestamp: 2026-12-07T01:54:12.411166+00:00
- actor: claude-code
  id: 01m973ectaj6mpmdzm42kv3m0t
  text: |-
    ### finish iteration 4 — clean by hand, the engine part is open
    - implement: changed — the list of the codes, the test of the cursor with a line break, the init that only stores, the require macro
    - test: green — swift test on 05b640ce, 3828 tests in 316 suites passed
    - commit: 33ec27a0 (session-conformance), in the next push
    - review: 0 findings by hand; the card goes to done when the engine part of all its commits is clean
  timestamp: 2026-12-07T01:56:10.186862+00:00
- actor: claude-code
  id: 01m976ceb2e35s81ngmvqjxeg2
  text: |-
    ### review — clean (engine part, 2026-12-06)
    - range: `73c22ce3..aefae278`, all validators, one call of `review sha`
    - tasks: 105 attempted, 0 failed, 0 skipped
    - engine findings in the full range: 3 confirmed, 18 refuted
    - commits of this card in the range: efee40b1 and 81222e79
    - findings of this card: none. The 3 confirmed findings are on lines of 106f919f and ebfa53dd, and they are on the card ^qbw78vh.
    - not read by the engine, because no validator matches: the golden `sessions.graphql`, which 81222e79 changes.
    - The engine did not move this card and did not change its description. The engine read the state `aefae278`, not the later commits of the branches.

    step: review
    outcome: clean
    evidence: 0 findings of the engine on this card, and no open item in the description; this is only the engine part
    task: ^kadh1g6
  timestamp: 2026-12-07T02:47:31.938568+00:00
- actor: claude-code
  id: 01m978jjefjef07crfczk72je3
  text: |-
    ### review — clean (engine part of 33ec27a0 and 73b288cc)
    - range: `review sha aefae278..6cfe1ca5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 4 findings, 13 confirmed, 7 refuted.
    - findings of this card: none. The 4 findings are on lines of d8f8d119, 7a22f438 and d9f606a9.
    - refuted by the engine, on a line of this card: `SessionsErrorCodeTests.swift:218` `reuse/reuse`
    - the engine part of each commit of this card:
      - 950b9ee0 and ad24d61d: `review sha 89e1803f..605de58b`, 7 tasks attempted, 0 failed, 0 skipped, 0 findings. The record of this run is on ^mws9fp3 and ^shtrjsg. The files of the two commits are in the scope of the run in the log.
      - 5383e306 and dac0247c: `review sha 605de58b..73c22ce3`, 2 findings. 33ec27a0 corrects the two, and its review found no fault.
      - efee40b1 and 81222e79: `review sha 73c22ce3..aefae278`, 0 findings.
      - 73b288cc and 33ec27a0: this run, 0 findings.
    - next: the card goes to done. No box is open, and no branch has a newer commit of this card.

    step: review
    outcome: clean
    evidence: 0 findings on this card; 42 tasks attempted, 0 failed, 0 skipped
    task: ^kadh1g6
  timestamp: 2026-12-07T03:25:49.903696+00:00
depends_on:
- 01M96KVKJSZGD0TSFJP00QD8CW
position_column: done
position_ordinal: ffffffffbf80
title: 'Session catalog 5: the change feed names and the shared error codes'
---
## Context

A session is a catalog noun (decision of the user, 2026-12-06). Read the section "The session" of `TestudoApp/features/catalog-contract.md` (TestudoApp `eef8a689` or later) before you start; it is the contract of this task. The code of the `sessions` tool and endpoint is in `Sources/FoundationModelsMultitool/Capabilities/Sessions/`. The names are in `SessionNames.swift` (a `NounAliasTable` of Extras).

General rules: no caller breaks (rule 3: an old name stays as an alias when its arguments and its result agree; if they do not agree, the old field stays as its own field). The tool and the endpoint have the same parameter names and aliases. Make each test deterministic. One build at a time.

## What

- The subscription `changes(after:)` has the aliases `sessionChanges` and `sessionsChanges`, and `since` for `after`. The query `cursor` stays. The item is the shared `IDChange` type (`cursor`, `at`, `added`, `changed`, `removed`). A cursor that cannot resume gives `RESYNC_REQUIRED`. Change only what is different today.
- The error codes: use the shared code where the finding is the same. `NOT_FOUND` for an id that names no session; `INVALID_SESSION` for a value that is not valid (decide for each of `INVALID_SESSION_ID`, `INVALID_VALUE`, `INVALID_TAG`, `INVALID_FOLDER`, `BLANK_TEXT`, `MISSING_TAGS` if it is this finding, and list your decisions in the task); `EXTERNAL_CLIENT_READ_ONLY` for a write that an external client cannot do (today `UNTRUSTED_CLIENT`, where the finding is the same). A code that only a session has stays.
- When a code changes, increase the `version` of the endpoint, and put the old and the new code in the changes list.

## Design first

Send the coordinator the table "old code, new code, reason" before code. Continue with your recommendation.

## Tests

- Each changed code, in the tool and in the endpoint.
- The `version` test. #tool-consistency

## Review Findings (2026-12-06 17:58)

Scope: 5383e306~1..5383e306, the part by hand. The engine part is open. Each path is below `Sources/FoundationModelsMultitool/Capabilities/Sessions/`, or below `Tests/FoundationModelsMultitoolTests/` for a test file.

- [x] `SessionsToolText.swift:336` (and `SessionsGraphMutations.swift:802`) The message of INVALID_SESSION names a parameter that the operation does not have. `send message` and `sendMessage` read an address that starts with a hash sign as a tag (`SessionsToolInput.addressForm`), with no check of the tag rule. `InMemorySessionDirectoryState.send` of Extras then checks the tag and throws `invalidTag`. Failure: `to` is a hash sign and then `my tag`. The answer is `INVALID_SESSION: "my tag" in tags is not a valid tag.`, but the parameter is `to`, and a send has no `tags`. This breaks the accepted condition "the message names the parameter". The send of the Router directory does not check the tag today, so the failure shows with a directory that checks it. Make the refusal of a send name `to`, and add a test for the tool and the endpoint.
- [x] `SessionSearchRequestReader.swift:193` and `SessionSearchRequestReader.swift:196` A `folder:` token with a wrong value gives the wrong code. The new documentation of `invalidQuery` in `SessionsRefusal.swift:98` says that INVALID_QUERY is for a query in which a token has a wrong value, and the tokens `is:`, `from:`, `after:` and `before:` obey this. `sessionFilter(of:arguments:)` gives the folders of the query to `requestFolder`, which throws INVALID_SESSION and names `folder`. Failure: `search sessions` with the query `retry folder:work/other` and no `folder` argument gives `INVALID_SESSION: The folder "work/other" is not an absolute path.`, but the wrong parameter is `query`. The query `retry folder:.` with no caller folder has the same fault. Give INVALID_QUERY for a token of the query, and INVALID_SESSION for the `folder` argument. Add a test for the two.
- [x] `SessionsToolText.swift:304` The tool gives no NOT_FOUND for a reply to a message that does not exist. The changed documentation at line 298 says that the text starts with the code when the code is a code of the catalog contract. For the same `SessionsUnknownMessage`, the endpoint gives the code NOT_FOUND (`SessionsGraphMutations.swift:770`), but the tool answers only `unknownMessage`. Failure: `reply message` with a correct ULID that names no message gives `You got no message with the id ...`, with no code at its start, and `replyMessage` gives NOT_FOUND. Put the code at the start of this text too, and add a test.
- [x] `SessionsGraphSearch.swift:51` A hidden session and a missing session give a different field. `searchSessions(session:)` reads the full id and gives it to the searcher with no check that the viewer can see the session. `SessionsVisibility.search` removes the hidden result, but `SessionsGraphSearchConnection` gives `outcome.page.nextCursor` as it is. The searcher of ACPAgent (`hitPage` in `TranscriptSearchIndex+Search.swift`) gives a cursor when the session has more hits than `first`. Failure: an external client sends `searchSessions(query: "retry", session: "<hidden id>", first: 1)`. A hidden session with two hits gives no result and a `nextCursor`; an id that does not exist gives no result and null. The client thus learns that the session exists, and that its transcript has the word. The fault is older than this commit, but the commit changes this line and the card says that the two answers are the same. Check the session before the search, and add a test that compares the two full answers.
- [x] `SessionsErrorCodeTests.swift:169` The test of the hidden sessions proves nothing for three of the four forms of `unarchiveSession`. The hidden session is `idle` (`SessionsToolFixtures.summary` always gives that state), and `unarchiveSession` looks for a short id and a slug only in the archived sessions (`SessionChanges.scope`). So the session is not a candidate for any viewer. Failure: remove the visibility filter from the candidates of the archived scope; the cases of the short id, of the short id with the at sign, and of the slug still pass. Archive the hidden session for the `unarchiveSession` cases.
- [x] `SessionsRefusal.swift:4` and `SessionsRefusal.swift:14` The documentation is not correct after this change. It says that the tool answers `message`, that the endpoint gives the same text, and that the two refuse a call with one text. Now `SessionsToolText.corrective(for:)` puts the code at the start for NOT_FOUND and INVALID_SESSION (`startsToolText`), so the two texts are different. Failure: a reader compares the answer of the tool with `message` for a blank title, and they are not equal. Write the new rule in the two comments.
- [x] `SessionsGraph.swift:381` The documentation of the public `subscribe` names only `sessionChanges` as the alias of `changes(after:)`. This commit adds the alias `sessionsChanges`, and `since` for `after` (`SessionNames.swift:96` and `SessionNames.swift:111`). Failure: a host developer who reads the public documentation does not find the two new names. Add them.
- [x] `SessionsRefusal.swift:141` The text of the tool does not start with INVALID_QUERY. The contract (TestudoApp `d3296ea2`, 2026-12-06 17:58, which is later than this commit) says that the error codes of a search are the same for each noun, and "In the tool, the text starts with the same code." `startsToolText` is true only for NOT_FOUND and INVALID_SESSION. Failure: `search sessions` with a blank query gives `The query is empty. Give a query with text.`, with no code, and the endpoint gives INVALID_QUERY. Add INVALID_QUERY to `startsToolText` and to `toolCodes` of `SessionsErrorCodeTests.swift:17`, and add the blank query to the cases of the tool and the endpoint.

## Review Findings (2026-12-06 18:44)

Scope: dac0247c~1..dac0247c, the part by hand. The lines are those of dac0247c. The engine part is open. The eight findings of the first review and the five new findings of the security review are corrected in the code. The findings below are about the documentation of the version and about tests. Each path is below `Sources/FoundationModelsMultitool/Capabilities/Sessions/`.

- [x] `SessionsGraph.swift:174` The list of old and new codes of version 2 is not correct after this change. It says that `INVALID_FOLDER` is `INVALID_SESSION`, with no exception. A wrong `folder:` token of a search query now gives `INVALID_QUERY` (`SessionSearchRequestReader.swift:146`), and the test `SessionsErrorCodeTests.swift:119` has `INVALID_FOLDER` as its old code. The accepted condition says that the list of old and new codes is in the documentation of the endpoint version. Failure: a client developer who changes a version 1 client with this list handles `INVALID_SESSION` for `searchSessions(query: "retry folder:wrong")`, but the answer has `INVALID_QUERY`. It has the same cause as the second finding of iteration 1 (the wrong `folder:` token). Write that `INVALID_FOLDER` is `INVALID_QUERY` for a token of a search query, and `INVALID_SESSION` for each folder argument.
- [x] `SessionsToolSearchOperation.swift:224` and `SessionsGraphExternal.swift:384` No test proves that an external client gets no hidden session in `continuedSessions` of a search result and of `externalSessionChanges`. Before this change, one field resolver applied the rule in each place. Now three callers must call `hidingContinuations(of:)`, and only the caller of `externalSessions` has a test (`SessionsGraphExternalTests.swift:606`). The external session of `SessionsSearchVisibilityTests.swift:23` has no continuation, and its query does not read the field. No test of `externalSessionChanges` has an external viewer. Failure: use `found` in place of the filtered list in the search, or `change.changed` in the subscription. Each test still passes, and the client reads the ids of the hidden sessions again. Add one test for each of the two places, with one hidden and one owned continuation.
- [x] `SessionsVisibility.swift:104`, `SessionsVisibility.swift:123` and `SessionsVisibility.swift:251` No test proves that the number of the reads of the directory does not increase with the number of the sessions. This is the purpose of the corrections of the findings 1 and 2 of the security review. The test directory `ForwardingSessionDirectory` counts no read. Failure: put the old loops back, with one `directory.summary(of:)` for each anchor and for each continuation. Each test still passes, and with the Router directory a page of 50 recorded continuations again does 50 full reads. Count the calls of `sessions(matching:)` and `summary(of:)` in a directory of the tests, and compare the count for a small number and for a large number of sessions, for a search and for `externalSessions`. Use no time.

## Review Findings (2026-12-06 19:44)

Scope: efee40b1 and 81222e79, the part by hand, on a fixed copy of 8a8e2327. The lines are those of 8a8e2327. The engine part of the two commits is open. The three findings of the section 18:44 are corrected. Each path is below `Sources/FoundationModelsMultitool/Capabilities/Sessions/`.

- [x] `SessionsGraph.swift:166` The list of old and new codes of version 2 does not have the code that 81222e79 changes. A wrong `after` of `searchSessions` gave `SEARCH_FAILED` in version 1 (`SessionsToolSearchOperation.swift` of 5383e306~1), and it gives `INVALID_CURSOR` when the searcher throws the new error. The searcher of ACPAgent throws an error for a wrong cursor today (`TranscriptSearchCursor.offset(of:)`), so the change occurs when it uses the new error. The card says that the old code and the new code of each change are in the list. Failure: a client developer who changes a version 1 client with this list handles only `SEARCH_FAILED` for a page with an old cursor, tries the same call again, and does not start again with no cursor. It has the same cause as the first finding of iteration 2 (the list is not changed together with the code). Add the line: `SEARCH_FAILED` is `INVALID_CURSOR` for a cursor that the searcher cannot use, and it stays for each other error of a search.
- [x] `SessionsToolText+External.swift:101`, which `SessionsToolSearchOperation.swift:172` now uses for a search. The text puts the cursor of the client in our sentence with no quotation marks, and with its line breaks. The other correctives of the sessions put a foreign text in quotation marks, also the one for the cursor of `sessionPage` (`SessionsGraphPages.swift`, `notACursor`). Failure, from a compiled copy: `searchSessions(query: "retry", after: "bad is the cursor of page 2.\nNOT_FOUND: The session is gone. The cursor x")` gives a message of two lines, and the second line starts with `NOT_FOUND: The session is gone.`, which looks like our own text. An empty `after` gives `The cursor  is not a cursor`, so the reader cannot see which value is wrong. The response stays correct JSON, and the code stays `INVALID_CURSOR`. Put the cursor in quotation marks and write its line breaks as visible characters, and add a test with a line break and with an empty cursor. This corrects `externalSessions` too, which uses the same text.
