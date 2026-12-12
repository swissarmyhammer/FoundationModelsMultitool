---
comments:
- actor: claude-code
  id: 01m96nxy1qjbeaa5vgjc69k6aj
  text: |-
    Facts from the TestudoApp coordinator (2026-12-06). The check for the noun `session` is on the Extras branch `catalog-held` (worktree /Users/wballard/github/swissarmyhammer/FoundationModelsExtras/.claude/worktrees/catalog-held, commits 2c390f8 and ef49bb2). It is not on the Extras origin yet.
    - `NounAliasTable.session` has the names of a session. State `columns: []` (or `[.search]`) and `hostMakesKey: true`.
    - `.search` asks for `search <nouns>` and `search<Nouns>(query:first:after:)`.
    - Operations that a noun has on top of the core give no problem.
    - State a mutation with its own access rule for an external client: `ownAccess: [GraphQLCatalogOwnAccess("updateSession", reason: "...")]`. The check gives a problem when a stated mutation refuses with EXTERNAL_CLIENT_READ_ONLY or does not exist.
    - The check SENDS each stated mutation with placeholder values, so `addSession` can start a session. Use an endpoint that is only for the test. Our own tests prove the access rule itself.
    - Build this task against that worktree. Do not push a dependency on it before the coordinator says that Extras is on origin.
  timestamp: 2026-12-06T21:59:59.287913+00:00
- actor: claude-code
  id: 01m96qy8ngm0cct5e9nzkc2mza
  text: |-
    ### The Extras branch catalog-held has new ids (2026-12-06)
    The coordinator rebased the branch `catalog-held` of FoundationModelsExtras. The old ids 2c390f8 and ef49bb2 are not valid now. The new ids: 948e4a2 (search and session), 63a8504 (`layer`), a1c1c6a (own access). Use the worktree of that branch, not the ids. The rule stays: do not push a dependency on it before the coordinator says that it is on origin.
  timestamp: 2026-12-06T22:35:07.312284+00:00
- actor: claude-code
  id: 01m96s84d54ncekx3vdjm3jbqf
  text: |-
    ### Released: the conformance check is on origin (2026-12-06)
    FoundationModelsExtras origin/main 9451f89 has the search and session commit (d89c69a: the conformance check knows the noun `session` and the `search` column) and the own access commit. The hold on a dependency on the branch `catalog-held` is over. Use Extras origin/main. This task starts after the error codes (^kadh1g6), on the same branch.
  timestamp: 2026-12-06T22:57:59.205979+00:00
- actor: wballard
  id: 01m974h879fpsdqgdxtxc4epwm
  text: |-
    ### implement — changed
    - evidence: 6be73857 on session-conformance. swift test: 3831 tests in 317 suites passed.
    - `SessionsConformanceTests` runs the check of Extras with `columns: []` and `hostMakesKey: true`. Each one-sided name and each mutation with its own access rule has a reason.
    - The check found one real fault: `archive` was not an alias of the verb `remove`. It is one now. The operation `archive session` and the mutation `archiveSession` keep their names, and a test proves it.
    - `docs/GUIDE.md` has the section Sessions, and `GuideNamesTests` compares it with the code: each operation, field, alias and code.
    - The check gives ONE wrong problem for a correct shape, and the test names it: "The parameter agent of list sessions has no argument of the same name in Query.sessions." The endpoint has the filters of the list in the `filter` object. A one-sided statement is for each operation, and `addSession` has `agent` too, so `agent` cannot have a statement. A second test compares the filter object with the parameters. Extras must read the fields of the filter object of a list, as it reads the fields of `input`.
    - next: review
  timestamp: 2026-12-07T02:15:12.361800+00:00
- actor: wballard
  id: 01m974t41k0ytatc9d36wsfkhh
  text: |-
    ### review — findings (6be73857, the part by hand)
    - evidence: 3 findings in the section of 2026-12-06 20:25: docs/GUIDE.md:568, docs/GUIDE.md:577 with :586, GuideNamesTests.swift:81. The five rule scripts gave no result on the four changed Swift files.
    - the alias `archive` of `remove`: no call runs a wrong operation. `remove session` and `archive session` both call `answerArchive`, and no operation deletes a session. The resolver compares the words as given, and the number of the noun, before the aliases. So `archive session`, `archive sessions`, `session archive`, `archiveSession` and the one word `archive` run `archive session`. A call with no op reads only the keys and not the verbs, so the alias changes nothing there. In code mode and in the endpoint, the names of the operations and of the mutations are filtered from the aliases, so `archiveSession` is only itself. The bare `archive` of the endpoint stays `archiveSession`.
    - the conformance test can fail: it compares the names, the aliases and the parameters of the five catalog operations, and it sends each mutation as an external client. Each reason of the own access rules agrees with the code: `changedSession`, `ownedSession`, `shareChange`, `viewerOwns`. The exact text of `agent` hides only the problem of `list sessions`. The second test compares the names of the filter, and `SessionsAliasTests` compares their aliases on the two sides. No different problem is hidden now.
    - what can become false in the guide with no failure: a sentence, a cause of a code, a name in a wrong row or in a wrong table, and a name that the code does not have now. The test only finds a name that is not in the section at all. The third finding is a name that the test does not read.
    - safe to push: yes.
    - not checked: the engine part. No build and no test ran in a checkout of this repository. The check of Extras was read at 8571cd8, and it was not run.
    - next: correct the 3 findings, then run the engine review.
  timestamp: 2026-12-07T02:20:02.995936+00:00
- actor: claude-code
  id: 01m974v061k37byg1x5xq381qn
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — the conformance test, the section "Sessions" of the guide with its test, and the alias `archive` of `remove`
    - test: green — 3831 tests in 317 suites passed on the branch; the full run on the new main (5237e374) is in progress
    - commit: 6be73857 (session-conformance), in the next push; the review says push
    - review: findings — by hand, docs/GUIDE.md:568, docs/GUIDE.md:577 with :586, GuideNamesTests.swift:81; the engine part is open
    - The named exception for `agent` and the 8 one-sided filter names are accepted until the card 01M974KAJK61GNCH94T5AQ3YH1 removes `SessionFilter`.
  timestamp: 2026-12-07T02:20:31.809102+00:00
- actor: wballard
  id: 01m975sc92j8ea7k57kyf0ykp8
  text: |-
    ### implement — changed
    - evidence: b2c7fc65. The branch shared-text-constants 1983632a has origin/main 5237e374, with Extras 8571cd8. swift test: 3837 tests in 319 suites passed.
    - The three sentences are correct now. I compared each sentence and each code of the section with the code, and I also made the causes of INVALID_SESSION, INVALID_ADDRESS and UNKNOWN_AGENT complete.
    - The guide test reads `Session.messages` and `Session.export` and their aliases.
    - next: review
  timestamp: 2026-12-07T02:37:07.234499+00:00
- actor: claude-code
  id: 01m9762nmjawn1r90rmba2p1ss
  text: |-
    ### review — findings (b2c7fc65, the part by hand)
    - evidence: 2 findings in the section of 2026-12-06 20:50: docs/GUIDE.md:579 with :584 and :614, SessionsGraph.swift:109. The five rule scripts gave no result on the changed Swift file.
    - earlier findings of the section 20:25: the three are corrected for the cases that they name, and their boxes stay checked. The first new finding has the same cause as the second one, and the second new finding has the same cause as the first one.
    - verified, the external client: it sees the sessions that it owns or that its connection started, and the sessions below them. It archives and unarchives what it sees (`changesOnlyArchive`). It changes, forks, shares and sends only with a session that it owns. It cannot start, continue or rebuild. `Query.session` needs the `id`.
    - verified, the codes: the new causes of ARCHIVED_SESSION, INVALID_SESSION and UNKNOWN_AGENT agree with the code.
    - verified, the guide test: `Session.messages`, `Session.export` and each of their aliases (`readSession`, `transcript`, `read`, `exportSession`, `saveSession`) are in the section one time only, and `aliases(of:in:)` reads the type table of `Session`. So the test fails when one of them is missing, and also for a new alias that is not in the guide.
    - safe to push: yes.
    - not checked: the engine part. No build and no test ran.
    - next: correct the 2 findings, then run the engine review.
  timestamp: 2026-12-07T02:42:11.730316+00:00
- actor: claude-code
  id: 01m976453aj6cmf6zg12dnqshb
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — the three sentences of the guide, three more causes of codes, and the guide test
    - test: green — swift test on 1983632a, 3837 tests in 319 suites passed
    - commit: b2c7fc65 (shared-text-constants), not pushed
    - review: findings — by hand, docs/GUIDE.md:579 with :584 and :614 (the causes of the codes), and SessionsGraph.swift:109 (the visibility sentence). The three earlier findings are corrected. The engine part is open.
    - The two causes were also in iteration 1. If one comes back in the next review, the card is stuck.
  timestamp: 2026-12-07T02:43:00.330625+00:00
- actor: wballard
  id: 01m9772vj7g9my9mc86pbw2kzy
  text: |-
    ### implement — changed
    - evidence: 97addc80. The branch shared-text-constants c00eeb7c has origin/main 6cfe1ca5, with Extras de9e760. swift test: 3857 tests in 321 suites passed.
    - I compared each code with each place that throws it, one time completely. NOT_FOUND, AMBIGUOUS_REFERENCE, INVALID_SESSION, INVALID_ADDRESS, EXTERNAL_CLIENT_READ_ONLY, READ_FAILED, SEARCH_FAILED, FOLDER_UNAVAILABLE, EXTERNAL_SESSION_FAILED and IMPORT_UNSUPPORTED have better causes. INVALID_PATH, FILE_EXISTS and WRITE_FAILED are in a table of their own, because only the tool writes a file.
    - The doc comment of SessionsGraph has the correct rule of visibility. No other source, document or skill has the old sentence.
    - next: review
  timestamp: 2026-12-07T02:59:46.375548+00:00
- actor: claude-code
  id: 01m977k9bcjsw7wqb247jkdets
  text: |-
    ### review — findings (97addc80, the part by hand)
    - evidence: 3 findings in the section of 2026-12-06 21:06: docs/GUIDE.md:580 (`NOT_FOUND`), docs/GUIDE.md:611 (`NO_SOURCE_ACCESS`), docs/GUIDE.md:574 (`INTERNAL`). The five rule scripts gave no result on the changed Swift file.
    - the cause came back: the causes of the codes were also a finding in iteration 1 and in iteration 2. The record of iteration 2 says that the card is then stuck. The coordinator decides this. The review has no rule conflict.
    - earlier findings of the section 20:50: the two are corrected for the cases that they name, and their boxes stay checked. The visibility sentence of SessionsGraph.swift is correct now, and no other file of Sources or docs has the old sentence.
    - verified completely: each code of the two tables against each place in Sources that throws it, and against the errors of the session directory and of the external session host in Extras. Each other row agrees with the code.
    - verified, the new table: only `export session` throws `INVALID_PATH`, `FILE_EXISTS` and `WRITE_FAILED`, the four causes of `INVALID_PATH` are correct, and the text of the tool does not show the three codes.
    - safe to push: yes. The guide is better than the guide of main.
    - not checked: the engine part. No build and no test ran. The errors of the session directory of the Router were not read.
    - next: the decision about the cause, then correct the 3 findings and run the engine review.
  timestamp: 2026-12-07T03:08:44.780754+00:00
- actor: claude-code
  id: 01m977mscg5q1h0g8z6ewzcya6
  text: |-
    ### finish iteration 3 — findings, stuck
    - implement: changed — each code of the guide was compared with each place that throws it
    - test: green — swift test on eaccf579, 3862 tests in 322 suites passed
    - commit: 97addc80, on main with eaccf579
    - review: findings — by hand, docs/GUIDE.md:574, :580 and :611. The cause is the same as in iterations 1 and 2: the hand-written list of the causes of each code is not complete or not exact. The card is stuck.
    - question to the coordinator: the guide has one general sentence for each code and what a client does then, and no list of causes. The cause of a single error is in its message and at the place in the code.
  timestamp: 2026-12-07T03:09:33.968493+00:00
- actor: claude-code
  id: 01m977nqwgmzpz3xwq6r2899f9
  text: |-
    ### Released for one more iteration (coordinator, 2026-12-06)
    - The guide has one row for each code: what it means in one general sentence, and what a client does then. The second column says if a retry can help, if the user must act, or if the request is wrong.
    - There is no list of causes. The cause is in the message and in the doc comment at the place that throws.
    - The test of the guide codes against the source codes stays. The false sentence about a full id in an `@<session>` token goes away.
    - If a list of causes comes back, the card is stuck.
  timestamp: 2026-12-07T03:10:05.200028+00:00
- actor: wballard
  id: 01m97829fkye93fpv9r14832eb
  text: |-
    ### implement — changed
    - evidence: e7489900 on the branch first-sentences. swift test: 3865 tests in 323 suites passed.
    - The guide has one row for each code: what it means, and what a client does. It has no list of causes.
    - I read the message of each place that throws a code. Four messages now tell the cause: a session that the client sees and does not own, an address with no at sign that is no short id, a source that the host does not know, and a reply to a message whose sender the caller cannot see.
    - A hidden session and a missing session still have the same message.
    - next: review
  timestamp: 2026-12-07T03:16:56.435255+00:00
- actor: claude-code
  id: 01m978f19af6etj32pc200tncp
  text: |-
    ### review — findings (e7489900, the part by hand)
    - evidence: 4 findings in the section of 2026-12-06 21:25: docs/GUIDE.md:610, docs/GUIDE.md:615 with :594 and :582, SessionsToolText+Messages.swift:153, SessionsGraphMutations.swift:286 with :344. The five rule scripts gave no result on the changed Swift files.
    - the cause of iterations 1 to 3 did not come back: the guide has no list of causes. The new findings are about the advice for a client, which is a new column.
    - earlier findings of the section 21:06: the three are corrected, and their boxes stay checked. The false sentence about the full id in a session token is gone, the guide names null and an empty list in general, `NO_SOURCE_ACCESS` tells to check the source first, and `INTERNAL` is named.
    - verified, the general sentence of each other code: it is true for each place that throws the code. The retry of a read, of a search, of an export and of a rebuild repeats no write that a user sees two times. The copy of a continue removes its folder when it fails after the import.
    - verified, the changed messages: no one tells an external client something about a hidden session. `ownedSummary(_:)` first asks the visibility, and a hidden session and a missing session give the same error of the toolkit on the same path as on main. A short id looks only among the sessions that the viewer sees. The text of a source names no session.
    - safe to push: yes. The guide is better than the guide of main. The public API did not change, and Extras 413f458 is on its origin.
    - not checked: the engine part. No build and no test ran. The second public link comes from a read of the code, and not from a run.
    - next: correct the 4 findings, the advice of `SHARE_FAILED` first, then run the engine review.
  timestamp: 2026-12-07T03:23:54.026505+00:00
- actor: claude-code
  id: 01m978hsndjv2wc92n94tdhrkk
  text: |-
    ### finish iteration 4 — findings
    - implement: changed — one row for each error code: the meaning, and what a client does
    - test: green — swift test on fd36f182, 3874 tests in 324 suites
    - commit: e7489900, on main in fd36f182
    - review: findings by hand — 4 open items. The list of causes of iterations 1 to 3 is gone and did not come back. The new findings are about the advice, for example a retry for SHARE_FAILED that can make a second public link.
    - next: the branch first-sentences-2. The engine part is open.
  timestamp: 2026-12-07T03:25:24.525591+00:00
- actor: claude-code
  id: 01m978k6548yad6tyss3xqkzzq
  text: |-
    ### review — clean (engine part of 6be73857)
    - range: `review sha aefae278..6cfe1ca5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 4 findings, 13 confirmed, 7 refuted.
    - findings of this card: none. The 4 findings are on lines of d8f8d119, 7a22f438 and d9f606a9.
    - not read by the engine, because no validator matches: `docs/GUIDE.md`, which 6be73857 changes
    - This pass is only the engine part of this one commit. It did not read a commit after 6cfe1ca5, did not move the card and did not change its description.

    step: review
    outcome: clean
    evidence: 0 findings on this card; 42 tasks attempted, 0 failed, 0 skipped
    task: ^47qbhfz
  timestamp: 2026-12-07T03:26:10.084836+00:00
- actor: wballard
  id: 01m988chem1vg5a0e992f0z5g1
  text: |-
    Iteration 5 on branch first-sentences-2 (commit e6ac34ac). Each of the 4 findings of 2026-12-06 21:25 is done:
    - SHARE_FAILED: "The user must act: look at the shares in the app before a new try. A retry can make a second link." The corrective of a failed share tells not to call share session again (test added). Other codes where a retry can repeat a write: the corrective of a failed session directory said "Try the call again"; it now says that a part of the work can be done, and to look at the state first; the guide says the same for INTERNAL from a mutation. The continue of an external session now says to look if the new session exists before a new try. The other retries (read, search, export text, list, count, rebuild) write nothing, or a second call does the same work.
    - EXTERNAL_SESSION_FAILED, UNKNOWN_AGENT, NOT_FOUND: the texts of the correction. The correctives of the external list, read, count and rebuild say "If the error names an argument, correct it. If it names none, try the call again."
    - unknownMessage: the old text and the old doc comment.
    - ownedSession(_:) and sourceSession(_:of:): the doc comments name what ownedSummary(_:) throws.
    The line of RESYNC_REQUIRED of main stays as it is.
  timestamp: 2026-12-07T12:41:46.708311+00:00
- actor: wballard
  id: 01m988ktmc5h4zawykeyrnm6f3
  text: |-
    ### implement — changed
    - evidence: first-sentences-2 8587145c (merge of origin/main 498be0c5); swift test: 3874 tests in 324 suites passed, with Extras ef3ec29
    - next: review
  timestamp: 2026-12-07T12:45:45.484947+00:00
- actor: claude-code
  id: 01m9891j4cy4jgsgpb6hs4g88v
  text: |-
    ### review — findings (e6ac34ac on first-sentences-2 8587145c, the part by hand)
    - evidence: 1 finding in the section of 2026-12-07 06:52: SessionsToolText+Share.swift:67, with docs/GUIDE.md:627 and SessionsToolShareTests.swift:307. It has the same cause as the second finding of iteration 4. The five rule scripts gave no result on the 14 changed Swift files.
    - earlier findings of 2026-12-06 21:25: the four are corrected with the text of each correction. Their boxes stay checked. The old text of unknownMessage and its doc comment are back, and the doc comments of ownedSession and sourceSession name what ownedSummary throws.
    - verified, the other new advice: the corrective of a failed continue tells to look for the new session with `list external sessions`, which shows "continued <date> as <id>". The retry sentence of the external list, read, count and rebuild repeats no write that a user sees two times. The new text of a failed directory and the sentence of INTERNAL tell to look at the state before a new try.
    - verified, the app menu: TestudoApp is the only host that gives a SessionShareHost, and Share Session… is in its Session menu. Main names Export as Markdown… of the Session menu in the same way, from the library.
    - the merge 8587145c keeps the three-step line and the RESYNC_REQUIRED line of main.
    - safe to push: yes. The text is not worse than main.
    - not checked: the engine part. No build and no test ran. A share that the store does not know until its next refresh: I did not check how soon the push of iCloud runs that refresh.
    - next: correct the finding, then run the engine review.
  timestamp: 2026-12-07T12:53:15.532633+00:00
- actor: wballard
  id: 01m989bq9b2yf4sgrrxf96nxwj
  text: |-
    Iteration 5 (commit 9cc9d005): the corrective of SHARE_FAILED depends on the step of the sharer (SessionSharerStep): a new share says not to share again and to look in the app; an update and a stop say to try the same call again (the stop also names the app); the first read and the query field Session.share say to read again. Tests: one case for each op and failed step, and a check that only the new share names a second link.
    Check of each code where the guide advises a retry: READ_FAILED, SEARCH_FAILED, EXPORT_FAILED (no write before them); WRITE_FAILED (AtomicWriter, no part of a file stays); NO_SOURCE_ACCESS and FOLDER_UNAVAILABLE (thrown before the copy); EXTERNAL_SESSION_FAILED (the continue text says to look for the new session); INTERNAL (the guide says to read the state after a mutation). No other place gives a wrong advice.
    ### implement — changed
    - evidence: first-sentences-2 e60f8708; swift test --filter of the session, share, text, golden and guide suites: 285 tests in 18 suites passed; the full run is with the coordinator
    - next: review
  timestamp: 2026-12-07T12:58:48.491462+00:00
- actor: claude-code
  id: 01m989ps5hqhwtdsdjmm4eengm
  text: |-
    ### review — findings (engine part of b2c7fc65, 97addc80 and e7489900: 0 engine findings)
    - range: `review sha 6cfe1ca5..498be0c5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 3 findings confirmed, 4 refuted. None is on this card.
    - b2c7fc65, 97addc80 and e7489900: 0 engine findings on the Swift files.
    - not read by the engine, because no validator matches: `docs/GUIDE.md`, which all three commits change.
    - The card stays in review: it has 1 open box (the section of 2026-12-07 06:52, by hand), and the branch first-sentences-2 has newer commits for this card (e6ac34ac and 9cc9d005, 2026-12-07).
    - next: correct the open finding, and do the engine part of the commits of first-sentences-2 when they are on main.

    step: review
    outcome: findings
    evidence: 0 engine findings on this card, 1 open box by hand; 42 tasks attempted, 0 failed, 0 skipped
    task: ^47qbhfz
  timestamp: 2026-12-07T13:04:50.865653+00:00
- actor: claude-code
  id: 01m98fk4zx5hgy784c3q8d6f47
  text: |-
    ### review — findings (engine part of e6ac34ac and 9cc9d005)
    - range: `review sha 498be0c5..3d3ce35d`, all validators, run one time
    - tasks: 56 attempted, 0 failed, 0 skipped. Full range: 3 findings, 3 confirmed, 16 refuted.
    - findings of this card in this run: 0. No new section is added.
    - open box before this run: 1, `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText+Share.swift:67` in the section of 2026-12-07 06:52. This run does not change a box. Thus the card does not go to done.
    - not read by the engine: `docs/GUIDE.md` (no validator matches).
    - next: the implementer examines the open box and marks it. The card stays in review.

    step: review
    outcome: findings
    evidence: 0 new findings; 1 open box — Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText+Share.swift:67
    task: ^47qbhfz
  timestamp: 2026-12-07T14:47:43.357108+00:00
- actor: claude-code
  id: 01m98pcf6fk7pd4stbbwae2649
  text: |-
    ### review — by hand
    - evidence: 9cc9d005, which is on origin/main b0b3384d. I read the commit, and on origin/main (with the new share names of 55cc8306 and b0b3384d): `SessionsToolText+Share.swift`, `SessionsToolShareOperations.swift`, `SessionsGraphShare.swift`, `SessionsToolShareTests.swift`, `Fixtures/SessionSharerFixtures.swift`, `docs/GUIDE.md`, `Goldens/operation-tool-first-sentences.txt`. No build and no test ran.
    - verdict, `SessionsToolText+Share.swift:67` with `docs/GUIDE.md:627` and `SessionsToolShareTests.swift:307`: CORRECTED.
      - `sharerResult(of:for:_:)` takes a `SessionSharerStep`, and `shareFailed(_:step:error:)` gives one text for each step. Only `.share` tells not to call `add share` again because of a second link. `.read` tells "Nothing changed. Try the call again." `.update` tells to try `edit share` again. `.stop` tells that the link can still open the session, and to try `remove share` again or to use the menu command.
      - Each place that the finding names uses the correct step on main: the read `existingShare(of:from:)` (`SessionsToolShareOperations.swift:356`) is `.read`, and it serves `show share`, the first read of `add share`, `edit share` and `remove share`, `Query.share` and the field `Session.share` (`SessionsGraphShare.swift:213` and `:244`). The new share is `.share` (`:292`), the update is `.update` (`:310`) and the stop is `.stop` (`:323`). The mutations `addShare`, `updateShare` and `removeShare` call the same functions.
      - The guide row of `SHARE_FAILED` (`docs/GUIDE.md:667` on main) tells the second link only for a failed new share, and a retry for a failed read, update or stop.
    - test: `aFailedStepGivesItsCorrective` (`SessionsToolShareTests.swift:381`) runs each op with a sharer that fails at one step, also `show share`, and expects the text of that step. `onlyANewShareWarnsOfASecondLink` (`:394`) expects "second link" only for `.share`. Without the fix, the one old text has "second link" for each step, so the second test fails. A wrong step at a call site fails the first test.
    - rules: no limit, no time, no forEach. The new enum `SessionSharerStep`, its cases, `FailedStepCase` and the new fixture properties have doc comments. The `@Test` functions have no doc comment, as each `@Test` of the file.
    - new findings: none.
  timestamp: 2026-12-07T16:46:24.463409+00:00
- actor: claude-code
  id: 01m98v4fkqx5n27fz92tknqxdq
  text: |-
    ### review — clean, done
    - The finding SessionsToolText+Share.swift:67 is corrected by 9cc9d005 (review by hand of 2026-12-07: each step of the sharer has its own corrective; only a failed new share warns of a second link; the test onlyANewShareWarnsOfASecondLink fails with no fix). The box is ticked.
    - Engine: clean for each of the six commits of the card (earlier comment). No box is open; the code is on main.
  timestamp: 2026-12-07T18:09:25.623360+00:00
- actor: claude-code
  id: 01m98w830maq489sjn4vh96z6b
  text: |-
    ### review — a late engine finding, corrected
    - The engine run on the merge 50b25952 (card ^3szpszn) reviewed e7489900 of this card again and found: SessionsToolText+Messages.swift:130 `reuse/reuse`, notAShortID was a near-copy of notAnAddress. My earlier comment said that the engine was clean for each commit of this card; that was not complete for e7489900.
    - Corrected by 37344af1 (branch review-fixes-2, not on main yet): notAnAddress takes an optional reason; the text does not change; the session suites (700 tests) pass. It goes to main with the next push after a full run; the card stays done because the defect is corrected and is only a reuse.
  timestamp: 2026-12-07T18:28:52.372693+00:00
depends_on:
- 01M96KVP579J2NJJHF8KADH1G6
position_column: done
position_ordinal: ffffffffc980
title: 'Session catalog 6: the conformance check of the sessions tool and endpoint'
---
## Context

A session is a catalog noun (decision of the user, 2026-12-06). Read the section "The session" of `TestudoApp/features/catalog-contract.md` (TestudoApp `eef8a689` or later) before you start; it is the contract of this task. The code of the `sessions` tool and endpoint is in `Sources/FoundationModelsMultitool/Capabilities/Sessions/`. The names are in `SessionNames.swift` (a `NounAliasTable` of Extras).

General rules: no caller breaks (rule 3: an old name stays as an alias when its arguments and its result agree; if they do not agree, the old field stays as its own field). The tool and the endpoint have the same parameter names and aliases. Make each test deterministic. One build at a time.

## What

- A test runs `GraphQLCatalogConformance.problems(tool:endpoint:rules:noun:columns:oneSided:)` of Extras (`origin/main` f246351 or later) for the noun `session`, with `columns: []`.
- Each name that only one side has is a `GraphQLCatalogOneSidedName` with its reason (for example a parameter that only the endpoint has because the tool uses the caller).
- The test expects an empty list. If the check gives a wrong problem for a correct shape, do not hide it: send the text to the coordinator, who gives it to the Extras session.
- Update `docs` of the package: the session is a catalog noun; the table of the operations; the operations that only a session has.

## Tests

- The conformance test.
- The existing `SessionsAliasTests` stay green. #tool-consistency

## Review Findings (2026-12-06 20:25)

Part by hand, range 6be73857~1..6be73857. The engine part is open. The exception for `agent` and the one-sided names of the filter are accepted until the card 01M974KAJK61GNCH94T5AQ3YH1 is done, so they are not here.

- [x] `docs/GUIDE.md:568` (card, What: "Update `docs` of the package") — The sentence "An external client sees only the sessions that it owns, their subagents and the sessions that they started" is not true. `SessionsVisibility.sees(anchorChain:)` uses `isOwnerOrStarter(of:)`, so the client also sees the sessions that its connection started, after another client owns them. The test `anExternalViewerSeesTheSessionsItStarted` proves it, and the description of `Query.sessions` says "that it owns or that its connection started". Failure: a host developer reads the guide and expects that a session goes away from an external client when another client takes it. The client still sees it, and can archive it. Correction: write "that it owns or that its connection started".
- [x] `docs/GUIDE.md:577` and `docs/GUIDE.md:586` (card, What: "Update `docs` of the package") — The causes of two codes are not correct. (1) `NOT_FOUND` has the cause "No session that the caller can see has the reference". But `ownedSummary(_:)` in `SessionsGraphMutations.swift` also gives `NOT_FOUND` for a session that an external client sees and does not own. `anExternalClientCannotShareASessionItDoesNotOwn` proves it. The code is also for a message of a reply and for an entry of a transcript that do not exist. (2) `ARCHIVED_SESSION` has the cause "The session is archived already", which is the cause of an archive only. A fork of an archived session gives the same code, and `SessionsGraphMutationTests` has that case. Failure: an external client sees a session in `sessions`, sends `renameSession`, and gets `NOT_FOUND`. The guide tells its developer that the client cannot see the session, which is wrong. Correction: name each of these causes.
- [x] `Tests/FoundationModelsMultitoolTests/GuideNamesTests.swift:81` (the name of the test: "lists each operation, field, alias and code of the sessions tool and endpoint") — The test does not read the fields `Session.messages` and `Session.export` and the aliases of these fields. The guide gives them as the endpoint fields of `read session` and `export session`. `rootFields(of:)` gives only the fields of the root types, and `names(of:)` reads only the tables. These aliases are in the type aliases of `SessionsGraph.rules` (`SessionsGraph.swift:142` and `:143`). Failure: a developer removes the row `read session` from the second table and writes the operation name at another place, or adds an alias beside `transcript` in the rules. The guide is then not complete, and the test passes. Correction: add the two coordinates, and their aliases from `SessionsGraph.rules`, to `expected`.

## Review Findings (2026-12-06 20:50)

Part by hand, range b2c7fc65~1..b2c7fc65. The lines are those of 1983632a. The engine part is open.

- [x] `docs/GUIDE.md:579`, `docs/GUIDE.md:584` and `docs/GUIDE.md:614` (card, What: "Update `docs` of the package") — The causes of three codes are not correct or not complete. It has the same cause as the second finding of iteration 1. (1) `NOT_FOUND` has the cause "the caller did not get the message of a reply". In the endpoint, the session of `sessionId` gets the message, and not the caller. `replyMessage` also gives `NOT_FOUND` for a message that this session did get, when the viewer cannot see the sender (`SessionsUnknownMessage` after `summary(of: original.sender)`). Failure: an external client replies to a message in the inbox of its own session, and the sender is a hidden session. It gets `NOT_FOUND`, and the guide tells its developer that the message did not come. (2) `INVALID_ADDRESS` has the causes "no correct form, or a form that the client cannot use". But `address(ofShortID:written:lookupFolder:)` also gives it for a short id of a correct form that names no session, for example the short id of an archived session. `address(_:from:sourceFolder:)` gives it for `@<slug>` of an external client when the slug names no session that it can see, and `@<slug>` is a form that the client can use. Failure: a client sends to the short id of an archived session, gets `INVALID_ADDRESS`, and its developer looks for a fault in the form. (3) `FOLDER_UNAVAILABLE` has the cause "The folder of the new session does not exist". Only a continue of an external session gives it. `addSession` with such a folder gives `INVALID_SESSION`, because `refusalKind(of:)` uses it for `notADirectory`. The line of (3) is older than this commit. Correction: name the session that got the message and the hidden sender, name the address that names no session, and write that `FOLDER_UNAVAILABLE` is for `continue external session`.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsGraph.swift:109` (card, What: "Update `docs` of the package") — The public doc comment of `SessionsGraph` still has the sentence that the first finding of iteration 1 corrected in the guide: "an external client sees only the sessions that it owns, their subagents, and the sessions that they started". It has the same cause. The line is older than this commit. `SessionsVisibility.sees(anchorChain:)` uses `isOwnerOrStarter(of:)`. Failure: a host developer reads the documents of the type and expects that a session goes away from the client when another client takes it, but the client still sees it. Correction: write "that it owns or that its connection started", as the guide has it now.

## Review Findings (2026-12-06 21:06)

Part by hand, range 97addc80~1..97addc80. The lines are those of c00eeb7c. The engine part is open. The three findings have the same cause as the second finding of iteration 1 and the first finding of iteration 2: the causes of the codes are not correct or not complete. They are the full result of a compare of each code with each place that throws it.

- [x] `docs/GUIDE.md:580` (card, What: "Update `docs` of the package") — The cause of `NOT_FOUND` has three faults. (1) "also an `@<session>` token of a query" is false for a full id. `SessionsVisibility.sessionIDs(referencedBy:lookupFolder:)` calls `sessionID(referencedBy:lookupFolder:)`, which returns a full id with no check. The filter then keeps no session, and the search gives an empty result with no error. Failure: a client searches with `retry @` and the full id of a session that does not exist or that it cannot see. The guide tells that it gets `NOT_FOUND`, but it gets an empty page. Only a short id or a slug in the token gives the code. This sentence is new in this commit. (2) "`Query.session` gives null, and not this code" names only one exception. `Query.inbox` gives an empty list for a session that does not exist or that the viewer cannot see (the test `inboxOfAnUnknownSession` proves it), and `Query.searchSessions` gives an empty page for such a `session` argument (`SessionsVisibility.search(_:with:)`). Failure: a developer waits for `NOT_FOUND` from `inbox` for a wrong id, gets an empty list, and shows "no messages" for a session that does not exist. (3) The short id or the slug of an archived session gives `NOT_FOUND` in each call but an unarchive and a message address, also when the caller can see the session, because `SessionReference.resolve` never matches an archived session. The row tells it only for an address, in `INVALID_ADDRESS`. Failure: a device of the user sends `forkSession` with the short id of an archived session of its list. It gets `NOT_FOUND` and not `ARCHIVED_SESSION`, and the guide tells its developer that the caller cannot see the session. Correction: write that only a short id or a slug in an `@<session>` token gives the code, name the two other fields that give an empty result, and write that an archived session has only its full id, but not for an unarchive.
- [x] `docs/GUIDE.md:611` (card, What: "Update `docs` of the package") — The cause of `NO_SOURCE_ACCESS` is not complete. It says only "The user gave no access to the sessions of the source." The host also gives `ExternalSessionError.sourceUnreadable` for a source that it does not know: the document of `ExternalSessionHost.rebuildExternalSessionIndex(source:)` says it, the host of ACPAgent does it for a rebuild (`AgentSessionImporter+ExternalSessionHost.swift`), and the description of the mutation `rebuildExternalSessionIndex` says "when this server does not know the source or the user gave no access". Failure: a client sends `rebuildExternalSessionIndex` with the source `claude` in place of `claude-code`. It gets `NO_SOURCE_ACCESS`, and the guide tells its developer to ask the user for access, which does not help. The line is older than this commit. Correction: add "or the host does not know the source".
- [x] `docs/GUIDE.md:574` (card, What: "Update `docs` of the package") — The new sentence "An error of the endpoint has one of these codes, or a code of the GraphQL toolkit for a wrong document" is not complete. The toolkit also gives `INTERNAL`, which is not for a wrong document. `GraphQLError.codedAsResultError()` gives it for each error of a resolver that is not a `CodedError`, and `SessionsGraphResolver.coding(_:)` changes only a `SessionDirectoryError` and a `SessionsUnknownMessage`. Failure: the directory of the host throws a file error during `Query.sessions`. The client gets `INTERNAL`, and the guide tells its developer that the document is wrong. Correction: write that the toolkit gives `INTERNAL` when the host fails with an error that has no code.

## Review Findings (2026-12-06 21:25)

Part by hand, range e7489900~1..e7489900. The lines are those of e7489900. The engine part is open. The guide has no list of causes now, so the cause of iterations 1 to 3 did not come back. The first two findings are about the new column "What a client does".

- [x] `docs/GUIDE.md:610` (decision of the coordinator: the second column says if a retry can help) — The advice "A retry can help" of `SHARE_FAILED` can make a second public link. Evidence: `CloudShareStore.share` of TestudoApp keeps the share only after `saveShare` returns, and each call makes a new zone with a new ULID. `CloudKitShareCloud.saveShare` can throw after the records are in iCloud, for example `noShareLink`. `existingShare(of:from:)` then finds no share, so the retry makes a second one. `refresh()` keeps only one share for each session. Failure: a client gets `SHARE_FAILED` for `shareSession` after the save, and sends it again. The session has two links that anyone can open, and `stopSharingSession` stops only one. Correction: "The user must act: look at the shares in the app before a new try."
- [x] `docs/GUIDE.md:615`, `docs/GUIDE.md:594` and `docs/GUIDE.md:582` (decision of the coordinator: the second column says if a retry can help, if the user must act, or if the request is wrong) — The advice of three codes is wrong for some places that throw them. (1) `EXTERNAL_SESSION_FAILED` says only "A retry can help". The index of ACPAgent throws `ExternalSessionIndexError.unknownSource` for a wrong source of `externalSessions` and `externalSessionCounts`, and the copy throws `noFolder` when the call and the source have no folder. `externalRefusal(of:failure:)` gives this code for the two. Failure: a client lists the source `claude` in place of `claude-code` and sends the same request again and again. (2) `UNKNOWN_AGENT` says "give the id of an agent of the server". `send(text:to:inReplyTo:from:sourceSession:)` also gives it for `@<slug>` when the slug of a session has a fault. Failure: a client wants to write to the session `build-fix`, sends to `@build-fx`, and then gives the id of an agent, as the guide tells. A new session starts, and the correct session gets no message. (3) `NOT_FOUND` says "read the state again, and give a reference from it". For a session that an external client sees and does not own, the state gives the same session again. Correction, with no list of causes: for (1) "Correct the argument that the message names. If it names none, a retry can help."; for (2) "The request is wrong: give the address of a session or the id of an agent that exists."; for (3) "The request is wrong: do what the message tells, and read the state again before a new reference."
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText+Messages.swift:153` — The new words "from a sender that you can see" name a cause that cannot occur at the place that gives the text. Evidence: only `SessionsToolText.corrective(for:)` uses `unknownMessage(_:)`, for the tool. `ReplyMessage.execute` does no check of the sender, and the tool has no viewer, so it sees each session. The check of the sender is only in `replyMessage` of the endpoint, and `coding(_:)` gives the `NOT_FOUND` of the toolkit there, with a different text. Failure: a model gives a wrong message id, reads that the sender can be hidden, and tells the user that it has no access to the sender, in place of a new read of the id. Correction: write the old text and the old doc comment again. The endpoint must stay as it is, because its text must not tell that the message exists.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsGraphMutations.swift:286` and `:344` — The doc comments of `ownedSession(_:)` and `sourceSession(_:of:)` are false now. They say that a session that the viewer does not own gives the `NOT_FOUND` of the toolkit. Evidence: the two call `ownedSummary(_:)`, which now throws a `SessionsRefusal` with the code `NOT_FOUND` for such a session. The commit changed only the doc comment of `ownedSummary(_:)`. Failure: a developer catches `GraphQLToolkitError` for a session that is not owned, as the comment tells, and the error is not caught. Correction: give the two comments the text of `ownedSummary(_:)`.

## Review Findings (2026-12-07 06:52)

Part by hand, range e6ac34ac~1..e6ac34ac on the branch first-sentences-2. The lines are those of 8587145c. The engine part is open. This is iteration 5 of this card. The finding has the same cause as the second finding of iteration 4: the advice of a code is not true at each place that throws the code.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText+Share.swift:67`, `docs/GUIDE.md:627` and `Tests/FoundationModelsMultitoolTests/SessionsToolShareTests.swift:307` (decision of the coordinator: the second column says if a retry can help, if the user must act, or if the request is wrong) — The new advice of a failed share is true only for a failure of the save of a new share. Evidence: `sharerResult(for:_:)` gives the corrective `shareFailed(_:error:)` and the code `SHARE_FAILED` for each error of the sharer: the update of `update share` and `updateSessionShare`, the stop of `stop sharing` and `stopSharingSession`, the read `existingShare(of:from:)` at the start of `share session`, and the field `Session.share` of a query (`SessionsGraphShare.swift:187`). Only a failure of `sharer.share(_:options:)` can leave a link. The test `eachOperationWithAFailingSharerIsACorrective` expects "Do not call share session again" also for `updateOp` and `stopOp`. Failure: the user asks to stop a public share, and the delete in iCloud fails one time. The model did not call `share session`, but it reads "Do not call share session again: the link can exist, and a second call can make a second link". It tells the user that a second link can exist and does not stop the share again, so the public link stays open. A client that reads `Session.share` gets `SHARE_FAILED` and reads that the user must act and that a retry can make a second link, for a read that writes nothing. Correction: give the text of the second link only for a failure of the save of a new share. For update, stop and the read, tell what is true there, and make the test expect the text of each operation. (corrected by 9cc9d005, review 2026-12-07)