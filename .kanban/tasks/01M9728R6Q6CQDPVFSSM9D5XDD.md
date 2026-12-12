---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m972f01xzprhtessqbbq8n5c
  text: |-
    ### The cause (2026-12-06, from the code and the dump of the waiting tasks)
    - The client transport opens its event stream in a separate task, and the connect does not wait for it.
    - The server transport of the SDK puts a request of the server only on the event stream. With no open stream, it stores the message, but it replays stored messages only for a GET with Last-Event-ID. The first GET has none, so the question is lost, and the two sides wait with no end.
    - The fault is in the fork swissarmyhammer/swift-sdk. A real client over HTTP can have it, also the host ACPAgent. The card text for the fork is with the coordinator.
    - This card corrects the tests: the shared HTTP connect of the tests waits until the event stream is served. The product fault stays open in the fork.
  timestamp: 2026-12-07T01:39:01.309492+00:00
- actor: claude-code
  id: 01m9743ntzpmjf18tj03v9zwpb
  text: |-
    ### implement — changed

    The cause: HTTPClientTransport opens its event stream (the GET) in a task of its own, and the connect does not wait for it. StatefulHTTPServerTransport of the SDK put each question of a server only on the event stream. It stored a question that came before the first GET, but the first GET did not get the stored messages. Thus the question was lost, and the server and the client waited with no end. In the dump, the question is in the tasks 74216 and 74217, and the only relay of a GET is the newer task 74237. The task in setupInitialSessionIDSignal is a rest: the session ID came before that task ran. It does not stop the GET.

    The place of the fault: the server transport in the fork swift-sdk, and not the product code of Multitool. A real client over HTTP can lose a question in the same way, when the server has this fault. MCPServer and the client transport cannot correct such a server.

    The correction: the fork, revision 0286fc260e1328b14ace272037fa512810ee5d75. The first GET gets the stored messages. A question or a notification of a call goes on the answer stream of that call. Package.swift follows the branch main of the fork, thus a fresh resolve gets the correction. A checkout with an old Package.resolved must move its pin.

    The tests: MCPElicitationTests.aQuestionBeforeTheEventStreamReachesTheClient and LoopbackHTTPServerTests.aMessageBeforeTheEventStreamReachesTheClient. A gate holds the GET until the message is sent. A second message on the same stream ends the wait when the first message is lost. The shared HTTP connect has no wait for the event stream, because a wait would hide the fault.

    - evidence: with the old pin dbea702, the two tests fail in 0.022 and 0.027 seconds, with no hang. With 0286fc2 they pass. One full run with 0286fc2: 3822 tests in 316 suites passed, 0 issues. Commit b8ce857e on the branch elicitation-hang, not pushed. No file of Capabilities/MCP changed.
    - open: no test covers a list_changed notification that a handler sends over HTTP while its call is open.
    - next: review
  timestamp: 2026-12-07T02:07:47.551152+00:00
- actor: claude-code
  id: 01m9749zx5arphqxw8zrkm7hxx
  text: |-
    ### review — findings (the part by hand, b8ce857e~1..b8ce857e)
    - evidence: 3 findings: Package.swift:140, Package.swift:130, Tests/Support/MCPTestServer/ScriptedServer.swift:715.
    - push: yes. No finding makes main worse than it is today.
    - the two new tests: the order is fixed by gates, and the client handles one message at a time. The result does not depend on the speed of the machine. With the fault, the second message arrives and the check fails. The first test is also correct with a server that asks on the answer stream, and it does not check the stream.
    - a limit of the two tests: they end because the second message arrives. If a different fault loses also the messages after the event stream is open, or if the server never serves the GET, the two tests wait with no end. The older tests over HTTP have the same limit. This is not the fault of this card.
    - the fixtures: the default hold does nothing, and the default wrapper gives the same transport object. The other tests keep their behavior.
    - the five scripts by hand: no finding on a changed line. The one result (LoopbackHTTPServer.swift:258, the unchecked Sendable of LoopbackURLProtocol) is on a line that this commit did not change.
    - not checked: the engine part, and a build or a test run.
    - next: correct the three findings, and run the engine part.
  timestamp: 2026-12-07T02:11:14.469999+00:00
- actor: claude-code
  id: 01m974anf4hg2hz10ryhzyve07
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — two tests with a fixed order; the correction is in the SDK fork (0286fc2)
    - test: green — swift test on b8ce857e with swift-sdk 0286fc2, 3822 tests in 316 suites passed; the two tests fail with the old SDK
    - commit: b8ce857e (elicitation-hang), not pushed
    - review: findings — by hand, Package.swift:140, Package.swift:130, ScriptedServer.swift:715; the review says push; the engine part is open
    - next: the three corrections and a test for `list_changed` in an open call, the merge of main 2666fc65, one full run, then the push
  timestamp: 2026-12-07T02:11:36.548690+00:00
- actor: claude-code
  id: 01m974k5m117e0h2bstqz1rk65
  text: |-
    ### implement — changed

    The second commit, 7a22f438 on the branch elicitation-hang, after the merge of origin/main 2666fc65. Not pushed.

    - The open point of the last comment is closed: LiveCatalogTests.aChangeInsideACallRefreshesTheCatalogDuringTheCall proves, in memory and over HTTP, that a list_changed notification from inside a call refreshes the catalog while that call is still open. No product code changed.
    - The three findings of the review are corrected: the comment of the fork in Package.swift names the real tests, it gives the rule for a change back to upstream in place of a list, and each form-mode question of a scripted tool is recorded through ScriptedServer.ask.
    - evidence: with the notification removed, the new test fails in 0.050 seconds with no hang. One full run of the merged state with swift-sdk 0286fc2: 3833 tests in 317 suites passed, 0 issues.
    - next: push
  timestamp: 2026-12-07T02:16:15.233408+00:00
- actor: claude-code
  id: 01m974pc651rv274xnzcsfbejk
  text: |-
    ### finish iteration 2 — on main, the engine part is open
    - implement: changed — the three findings of iteration 1, and a test for `list_changed` in an open call
    - test: green — swift test on 7a22f438 with swift-sdk 0286fc2, 3833 tests in 317 suites passed
    - commit: b8ce857e and 7a22f438, on origin/main
    - review: the main session read 7a22f438 and found no fault. The findings of iteration 1 are corrected in it. The card goes to done when the engine part of the two commits is clean.
    - each worktree must move its own pin of swift-sdk to 0286fc2 (by the revision in Package.resolved), or the two new tests fail
  timestamp: 2026-12-07T02:18:00.261135+00:00
- actor: claude-code
  id: 01m978jtkezywqtc8wfwbs36ce
  text: |-
    ### review — findings (engine part of b8ce857e and 7a22f438)
    - range: `review sha aefae278..6cfe1ca5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 4 findings, 13 confirmed, 7 refuted.
    - findings of this card: 1, `Tests/Support/MCPTestServer/ScriptedServer.swift:738`. It is in the new section of the description.
    - the check in the code: the line is from 7a22f438. Only the last line of the function awaits `first`, so a throw of the second question leaves the first task with no cancel and no wait. The statement is true.
    - for the correction: `Server.sendAndAwait` of the SDK awaits the value of a task of its own, and a cancel of the caller does not end that wait. With `async let`, a throw of the second question thus waits until the first question has its answer or its error. Make sure that the call cannot wait with no end there.
    - refuted by the engine, on a line of this card: `MCPElicitationTests.swift:2037` `swift/initialization`
    - the three boxes of the section 20:10 are still open in the description. The comment of iteration 2 says that 7a22f438 corrects them. This pass did not change the boxes.
    - next: correct the finding, and check the three older boxes. The card stays in review.

    step: review
    outcome: findings
    evidence: 1 finding — Tests/Support/MCPTestServer/ScriptedServer.swift:738
    task: ^m9d5xdd
  timestamp: 2026-12-07T03:25:58.254736+00:00
- actor: claude-code
  id: 01m9886pn1k5ja6ybbcj82203q
  text: |-
    ### implement — changed (the finding ScriptedServer.swift:738, and the three boxes of 20:10)

    - The finding: `addTwiceElicitingTool` now cancels the task of the first question when the call ends, also when the second question throws (`defer { first.cancel() }`). Commit on the branch `mcp-connect-2`, separate from ^k02053s, not pushed.
    - Why not `async let`: `MCP.Server.requestElicitation` awaits a task that the SDK makes itself (`Server.send` then `sendAndAwait`), and a cancel does not end that wait. Only the answer of the client or `MCP.Server.stop()` ends it. With `async let`, a throw of the second question makes the call wait for the first answer, which can never come, and a failed test hangs. No form gives both: some task must await the SDK, and that task stays until the SDK ends its wait. The chosen form keeps the call and the test free, and the cancel ends the task at once if the SDK reads a cancel. The comment at the code says this.
    - The three boxes of 20:10, verified in the code of the branch:
      - Package.swift:140: no sentence names `MCPConsolidationTests`. The comment says that no test reads the URL of the dependency. Verified.
      - Package.swift:130: the comment gives two examples and says that the log of the fork is the full list, and that upstream must carry each commit of `git log upstream/main..main` before the change back. The comment at the dependency says "the fork and the defects behind it". Verified.
      - ScriptedServer.swift:715: `addTwiceElicitingTool` asks both questions through `ScriptedServer.ask`, which calls `recordElicitationResult`. Verified.

    step: implement
    outcome: changed
    evidence: 1 file — Tests/Support/MCPTestServer/ScriptedServer.swift; focused run of MCPElicitationTests and the MCP suites, 110 tests in 9 suites passed; the full run follows with ^k02053s
    task: ^m9d5xdd
  timestamp: 2026-12-07T12:38:35.425141+00:00
- actor: claude-code
  id: 01m9893r6ybc8v5j0s63gc8z7c
  text: |-
    ### review — findings (the part by hand of 26318293; the engine part is open)
    - scope: 26318293 in 064b83f6, read in .claude/worktrees/review-064b83f6. No build and no test ran here.
    - the reason in the comment is true in swift-sdk 0286fc26: `Server.requestElicitation` calls `sendAndAwait`, which awaits `task.value` of an unstructured Task. Its continuation resumes only in `handleResponse` (an answer), in `stop()`, or when the send throws. The end of the message loop does not resume it, and `Server.cancelRequest` only sends a notification. Thus an `async let` makes a call whose second question throws wait for the first answer.
    - a failed test cannot hang because of this code: after a throw, nothing awaits `first`.
    - the box of `ScriptedServer.swift:738` stays open. The cancel has no effect with 0286fc26. After a throw of the second question, the first task still waits for a client answer and outlives the call, until an answer or `stop()`. Main has the same task with no cancel, thus main is not worse, and this does not stop the push.
    - a correction that satisfies the finding: in the swift-sdk fork, `Server.sendAndAwait` ends when its caller is cancelled. It removes the pending response and resumes with `CancellationError`. Then the `async let` of the finding ends at once. This needs a card on the board of the swift-sdk fork. The text was sent to main.
    - the three boxes of 20:10 are checked from before.
    - the five scripts by hand on ScriptedServer.swift: exit 0, no output.
    - not checked: the engine part; a build and a test run.
    - next: a decision on the correction in the fork, then the engine part.

    step: review
    outcome: findings
    evidence: 1 open older item — Tests/Support/MCPTestServer/ScriptedServer.swift:738; 0 new findings by hand on 26318293
    task: ^m9d5xdd
  timestamp: 2026-12-07T12:54:27.294340+00:00
- actor: claude-code
  id: 01m98fk3nkeh1nraq3t906y6n7
  text: |-
    ### review — findings (engine part of 26318293)
    - range: `review sha 498be0c5..3d3ce35d`, all validators, run one time
    - tasks: 56 attempted, 0 failed, 0 skipped. Full range: 3 findings, 3 confirmed, 16 refuted.
    - findings of this card in this run: 0. No new section is added.
    - open box before this run: 1, `Tests/Support/MCPTestServer/ScriptedServer.swift:738` in the section of 2026-12-06 20:49. This run does not change a box. Thus the card does not go to done.
    - next: the implementer examines the open box and marks it. The card stays in review.

    step: review
    outcome: findings
    evidence: 0 new findings; 1 open box — Tests/Support/MCPTestServer/ScriptedServer.swift:738
    task: ^m9d5xdd
  timestamp: 2026-12-07T14:47:42.003042+00:00
- actor: claude-code
  id: 01m99865wt47a6nz0v8b05w9vp
  text: |-
    ### The hang of the wip test is a swift-sdk client defect (2026-12-07)
    - Branch sdk-a8a0126 merged with main (d5669307), pin swift-sdk a8a0126; ScriptedServer.swift:738 uses `async let` (not committed).
    - A filtered MCP run held build slot 3 for about 60 min (all threads idle: an await that never resumes); ended by pid. A guarded run with the event stream: 252 tests pass, `aFailedSecondQuestionEndsTheCall` (MCPElicitationTests.swift:2070) hangs alone.
    - Cause in swift-sdk a8a0126 Client.swift: the receive loop awaits `handleIncomingRequest` inline (:223, :1010), so a held elicitation handler stops the read of each other message (the answer of tools/call too); and notifications/cancelled (:260) does not cancel a handler of a request of the server.
    - Proposed fix (sent to the coordinator for a decision): each request of the server in its own Task by id, not awaited by the loop; notifications/cancelled cancels that task, and no response goes. Two deterministic tests in swift-sdk. Then the pin, and the wip test passes.
  timestamp: 2026-12-07T21:57:32.698116+00:00
- actor: claude-code
  id: 01m9987fsbd5q5h1rck4khvd93
  text: |-
    ### The swift-sdk fix is approved (2026-12-07)
    - The coordinator approved the design with 3 conditions: the doc says that handlers can end in any order, and nothing may depend on the old order; a close of the client cancels each live handler and waits for its end, with a test; its own review before the push to the fork's main, then the pin.
    - Work in swift-sdk worktree client-request-tasks (one implementer agent).
    - Multitool check of the order: the client registers only `elicitation/create` (MCPServer+Elicitation.swift:129); no code depends on the order of the answers.
    - To check at the pin, with a test each (done on main 9803d1ea):
      - [x] Two questions of one server can now reach the host at the same time (before, the loop made each wait for the answer of the one before). Test twoQuestionsReachTheHostAtTheSameTime.
      - [x] A disconnect with a question that the host holds ends: answerElicitation must end on a cancel, because the client now waits for each handler at its close. Test aDisconnectEndsWhileTheHostHoldsAQuestion.
    - The guard of my own runs (300 s with no test event, from a full run of under 40 s) is only a guard of my runs and never a test. It goes away when each MCP test has an event end.
  timestamp: 2026-12-07T21:58:15.595953+00:00
- actor: claude-code
  id: 01m99werc1yntc7khqv51sywy7
  text: |-
    ### State (2026-12-07): swift-sdk fix on the fork's main; Multitool side in review
    - swift-sdk main 071ef7662d4e5611ae39aa3b2455a71aa0aeb65c: each request of the server in its own task; only notifications/cancelled cancels a handler; disconnect waits for each handler of its connection. 4 rounds of review; 582 green.
    - Multitool branch sdk-a8a0126: 1778af42 (async let), a0ba51c1 (merge main ad73f932), 8c0a988d (answerElicitation ends on a cancel; tests of the 2 checks: twoQuestionsReachTheHostAtTheSameTime, aDisconnectEndsWhileTheHostHoldsAQuestion). The wip tests of d89c87cc pass with no change. Filtered 253 green.
    - Review by hand: do not merge: B1 a question of a bound run stays open on the run plane after the cancel (fix: ToolContext.endElicitation); B2 FirstResult copies race(endingWork:) / SingleResume / Extras Promise; 8 minor (a cancelled handler starts the answerer; URL hold stays; no log record; tests of the server cancel, the context path and URL mode; suite time limits; an always-true assertion; two docs). In work.
  timestamp: 2026-12-08T03:51:45.281992+00:00
- actor: claude-code
  id: 01m99y8sg1s1895my2xmp1w3e9
  text: |-
    ### done (2026-12-07)
    - swift-sdk fork main 071ef7662d4e5611ae39aa3b2455a71aa0aeb65c: MCP.Client runs each request of the server in its own task; only notifications/cancelled cancels a handler (no response goes); disconnect and the end of a loop cancel and wait for the handlers of their own connection; a duplicate live id gets invalidRequest. 4 review rounds (1 blocker, 7 minor, all corrected); 582 green.
    - Multitool main 9803d1eaa28b9cf6c2fbada581208e20345f0985 (pins swift-sdk 071ef76): 1778af42 (ScriptedServer: the first question is an async let), 8c0a988d + 7b62e4e4 + 572fb22e + 9803d1ea (answerElicitation ends on a cancel: the race with SingleResume; a bound run's question ends through ToolContext.endElicitation; a cancelled handler starts no answerer; a held URL flow ends only its own hold; records mcpElicitationHandlerCancelled and mcpElicitationURLHoldCancelled). The wip tests of d89c87cc pass. Tests of the 2 checks: twoQuestionsReachTheHostAtTheSameTime, aDisconnectEndsWhileTheHostHoldsAQuestion; and aCancelOfTheHandlerEndsTheQuestionOfABoundRun, aCancelOfTheHandlerEndsAHeldURLFlow, aServerCancelEndsTheHandlerOfAHeldHostQuestion, aCancelledHandlerAsksNoAnswerer, aCancelledURLFlowKeepsAnEarlierFlow (each red first). Guarded full run 4186 green, 4 known issues, no hang.
    - Reviews by hand: 3 rounds on the Multitool side (4 blockers, 11 minor, all corrected; final verdict merge). No finding is open.
    - Left, as its own card: the narrow gap before RunPlane.awaitAnswer adds a question (Extras lane Q), then the wrapper goes: card 01M99XNA2PBHYEF6E90H80HSBY.
    - The guard of my own runs (300 s with no test event) stays a guard of runs only; the MCP tests now each have an event end or the suite's stated one-minute limit.
  timestamp: 2026-12-08T04:23:26.977588+00:00
position_column: done
position_ordinal: ffffffffd380
title: The MCP elicitation test over HTTP can wait forever
---
## What happened

On 2026-12-06, a full run of `other-root-search` 806d6547 did not end. The test process had no CPU time for 11 minutes. The branch does not change MCP code. Other full runs on the same day passed, so the order of events decides it.

The dump of the waiting tasks names one active test: `MCPElicitationTests.twoInnerCallsOfOneSnippetLinkTheQuestionToTheSnippetRun(kind:)`, with the kind `.http`. The waiting parts are:

- The server: `ScriptedServer.addElicitingTool` waits in `Server.requestElicitation` for the answer of the client.
- The client: two calls wait in `MCPServer.dispatch`, and their streams wait in `HTTPClientTransport.processSSE`. The event stream of the client (`connectToEventStream`) also waits for the next event.
- One task waits in `HTTPClientTransport.setupInitialSessionIDSignal`.
- The test waits in `EventRace.firstOf` for the result of the question or for the end of the snippet.

So the question of the server did not come to the client, or its answer did not come back. The cause is not known yet.

## What to do

- Find the cause from the code. Do not repeat runs to find it, and do not add a timeout.
- Decide if the fault is in our product code, in a fixture of the tests (`LoopbackURLProtocol`, `ScriptedServer`, `HeldScriptedTool`), or in the MCP SDK. If a real client can lose a question of a server in the same way, it is a fault of the product, and it has priority.
- Write a test with a fixed order that shows the fault, and then correct it.
- Look for the same cause in the other tests and paths that use HTTP.

## Evidence

The files are in the scratchpad of the session, /private/tmp/claude-501/s/081243763839/scratchpad/: `hang-tasks.txt` (the waiting tasks), `hang-47727.txt` (the threads) and `agent-a9992ba9/full.log` (the log, which is cut by a buffer). #bug

## Review Findings (2026-12-06 20:10)

The part by hand, range b8ce857e~1..b8ce857e. The engine part is open.

- [x] `Package.swift:140` — The changed sentence names a guard that does not exist. It says that `MCPConsolidationTests` reads this URL and fails on a change back to upstream. Evidence: commit 22534204 removed that suite, and no file in `Tests` reads the URL of the fork. Failure: a commit changes the URL back to `modelcontextprotocol`, and no such suite fails, but the comment tells the reader that one does. Remove the sentence about the suite.
- [x] `Package.swift:130` — The comment says that the fork exists for two corrections, and that the dependency goes back when a released version of upstream carries the two. The fork carries more. Evidence: commit 0a82e31 of the fork corrects `HTTPClientTransport`, so that the wait for the session ID ends at `sseInitializationTimeout`. Upstream main 234e412 does not have it: its task group waits for `signalTask.value`, which a cancel does not end. Commit 0286fc2 of the fork also makes a server request fail at once with `StatelessHTTPServerTransport`. Failure: a person follows the rule when upstream has only the two corrections. A client of a server that gives no session ID then never opens its event stream, and it gets no notification. Name each correction of the fork in the list and in the rule for the change back. The comment at the dependency (`Package.swift:569`) also speaks of one correction only, so make it agree.
- [x] `Tests/Support/MCPTestServer/ScriptedServer.swift:715` — `addTwiceElicitingTool` does not call `recordElicitationResult` for its two results. The documentation of `receivedElicitationResults` says that it holds each `elicitation/create` result that an eliciting tool of this server received, and that the tool appends the result before it returns. `addElicitingTool` and `addURLElicitingTool` do this. Failure: a test that uses the new tool reads an empty `receivedElicitationResults` after two answers, and `waitForElicitationResults(count: 1)` waits until the message loop of the server ends. Record each of the two results when it arrives.

## Review Findings (2026-12-06 20:49)

> Scope: the engine part, `review sha aefae278..6cfe1ca5`, run one time: 42 tasks attempted, 0 failed, 0 skipped. The engine reviewed only the lines that the range added or modified. The commits of this card in the range are b8ce857e and 7a22f438. The lines are those of 6cfe1ca5.

- [x] `Tests/Support/MCPTestServer/ScriptedServer.swift:738` `swift/concurrency` — The first question starts in an unstructured `Task`. If the second `ask` throws at line 740, the function exits without awaiting `first`. The first task then keeps waiting for a client answer and is never cancelled. The task outlives the call it belongs to. Use structured concurrency: `async let first = instance.ask(messages.first, requestedSchema: requestedSchema)`, then `await beforeSecond()`, then `_ = try await instance.ask(messages.second, requestedSchema: requestedSchema)`, then `return Self.buildElicitationResult(from: try await first)`. When the scope exits on a throw, the child task is cancelled and awaited, so nothing leaks.