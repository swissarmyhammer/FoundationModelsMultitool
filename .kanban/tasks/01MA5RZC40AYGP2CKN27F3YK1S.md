---
comments:
- actor: claude-code
  id: 01ma5s98xx7ap9fbsnrzf08bm8
  text: |-
    Research (implement):
    - Route A: AddSession.execute and SessionsGraphResolver.startedSession -> SessionsToolContext.start(with:by:) -> SessionStartArguments.request(by:) -> directory.start. Router.start(_:) sends a `.session` parent to launchSubagent, a `.root` parent to launch + deliverFirst.
    - Route B: SessionsToolContext.send hands `.agent(id, folder)` to directory.send; Router RouterSessionDirectoryMessages.startAgent builds a second SessionStartRequest (origin .message) and calls launchSubagent (session sender) or launch + deliverFirst with the userHeader (user sender).
    - SessionStartArguments is also the Codable GraphQL input object (AddSessionInput, Input(SessionStartArguments.self) with InputField keypaths). Plan: keep a Codable edge type for the GraphQL input (optional text fields), and make SessionStartArguments the resolved runtime value: AgentChoice, StartFolder, SessionTitle, tags Set<String>, message checked non-blank. request(by:) converts to the Extras shape (the one place nil appears, because Extras keeps optionals).
    - Behavior that moves with the merge (Router side of directory.send no longer runs for an @agent start): the per-turn send count and chain-depth guards of Router send, and the UserMessageHeader of a user message with a fromSession source; a user's @agent start now has origin .client with requestedByClient (D90 rule of route A), and the receipt of a start has no messageID.
    - Existing tests in SessionsToolMessageTests assert origin == .message for @agent starts; they change to .tool (decision D90 on the card).
  timestamp: 2026-12-18T23:55:03.997191+00:00
- actor: claude-code
  id: 01ma5svjnbrtzqx7psnq2ckzdh
  text: |-
    Implementation landed (TDD: 5 tests watched RED, then GREEN):
    - New Sources/.../Capabilities/Sessions/SessionStartArguments.swift: AgentChoice {folderDefault; agent(String)}, StartFolder {starter; path(URL)}, SessionTitle {untitled; titled(String)}; SessionStartArguments (no optionals, tags Set<String>, message checked non-blank) with a throwing text init at the edge; request(by:) is now non-throwing and the only builder of an Extras SessionStartRequest; SessionStartInput is the Codable AddSessionInput edge (optional text) with arguments(); SessionsToolContext.start(with:by:) moved here.
    - SessionsToolContext.send: `.agent(id, folder)` -> startedReceipt -> start(with:by:) -> `[SessionSendReceipt(target: new.id, outcome: .started)]`; `.session`/`.tag` still go to directory.send. The unknownAgent catch still maps to noSessionOrAgent for a send.
    - AddSession.execute and the addSession resolver read the text through the same edge init; the GraphQL input object is SessionStartInput.
    - Discovery: StartFolder normalizes a folder to a directory URL. Without it, an explicit `folder` (/work/project/) and the sender's summary folder (/work/project) gave unequal requests for the same folder.
    - Tests: SessionsStartPathTests (same request for @agent send and add session; started receipt), SessionsGraphMutationTests "a send from a client to @agent starts a session that only that client opens" (CLIENT origin, requestedByClient), SessionsToolMessageTests @agent origin now .tool. ForwardingSessionDirectory gained a startRequests recorder.
    - Not changed: a session started by a send gives no PersonNotice (add session notes .added); Extras SessionStartRequest still holds optionals (Extras owner).
    - Router (^zq9dm8z, other repo): Multitool no longer hands an `.agent` address to directory.send, so RouterSessionDirectoryMessages.startAgent and the `.startAgent` resolution branch of send have no Multitool caller. Note: their per-turn send-count / chain-depth guards and the UserMessageHeader for a user's fromSession no longer apply to an @agent start.
  timestamp: 2026-12-19T00:05:03.787025+00:00
- actor: claude-code
  id: 01ma5svmrjgsdctbgag9g8s9ej
  text: |-
    ### implement — changed
    - evidence: `swift test` 5321 tests in 413 suites passed, 0 failures; `swift build --build-tests` 0 warnings. 8 files: Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionStartArguments.swift (new), SessionsToolChangeOperations.swift, SessionsToolMessageOperations.swift, SessionsGraphMutations.swift; Tests/FoundationModelsMultitoolTests/SessionsStartPathTests.swift (new), SessionsGraphMutationTests.swift, SessionsToolMessageTests.swift, Fixtures/ForwardingSessionDirectory.swift
    - next: /review
  timestamp: 2026-12-19T00:05:05.938489+00:00
- actor: claude-code
  id: 01ma5sz227pcy3fp41q9vbqjth
  text: |-
    ### test — green
    - evidence: swift test — 5321 tests in 413 suites passed, 0 failed, 0 skipped; build warnings from our code: 0 (only the pre-existing mlx-swift_Cmlx.bundle "missing creator" SwiftPM message from a dependency)
    - next: review
  timestamp: 2026-12-19T00:06:57.863371+00:00
- actor: claude-code
  id: 01ma5t5h5m2kdttdj4q222tx2s
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD — engine 1 confirmed (1 refuted); plus 3 caller-check findings from the requested checks. Open: Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionStartArguments.swift:210 (no .added notice on the send route), Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolMessageOperations.swift:187 (send-per-turn and chain-depth guards lost; no depth bound on directory.start / launchSubagent in Router or ACPAgent, so unbounded sub-agent recursion), Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolMessageOperations.swift:214 (sourceSession/inReplyTo/userHeader/messageID dropped), Tests/FoundationModelsMultitoolTests/Fixtures/ForwardingSessionDirectory.swift:38 (reuse/reuse recorder).
    - next: implement the 4 checklist items; the depth bound may need the Router owner (^zq9dm8z).
  timestamp: 2026-12-19T00:10:29.940216+00:00
- actor: claude-code
  id: 01ma5t6k1akb23pdap5ynz9b2q
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 8 files
    - test: green — swift test, 5321 passed
    - commit: 2cd82040 (local, not pushed: finding 1 makes sub-agent recursion unbounded)
    - review: findings — SessionsToolMessageOperations.swift:187 (no depth/per-turn limit on the start path), SessionStartArguments.swift:210 (notice outside the shared path), SessionsToolMessageOperations.swift:214 (dropped sourceSession/inReplyTo/UserMessageHeader/chainDepth/messageID), ForwardingSessionDirectory.swift:38 (three recorder copies)
  timestamp: 2026-12-19T00:11:04.618028+00:00
- actor: claude-code
  id: 01ma5tp1vshjtrb6n5gy7v21f6
  text: |-
    Findings pass (implement, TDD):
    - Finding 2 (notice): RED first. These tests failed: ToolOpNoticeTests "send message to @agent posts one notice…" and PersonNoticeTests "a model's send to @agent gives a notice…". The guard "a person's own send to @agent gives no notice" passed before and after. Fix: `SessionsToolContext.start(with:by:)` now notes `.added` through `noteStart(of:by:)`. A `.session` starter notes the change on `sessions`. A `.user` starter is the person's own change and gives none. This matches the viewer rule exactly, because the GraphQL `actor(of:)` gives `.user` if and only if there is a viewer. The per-route `noteChange` calls in AddSession.execute and SessionsGraphResolver.startedSession are deleted.
    - Finding 4: one generic `SessionDirectoryRecorder<Element>` in Fixtures/ForwardingSessionDirectory.swift. `SessionDirectoryTargets`, `SessionDirectoryStartRequests` and `SessionDirectoryPageRequests` are now typealiases of it, and each keeps its doc. The nested page `Request` is now the top-level `SessionDirectoryPageRequest`. Call sites read `.values` (SessionsSharedParameterTests, SessionsGraphMessagePageTests, SessionsStartPathTests).
    - Findings 1 and 3: blocked on Router. Details are in `## Needs from Router/Extras` (N1–N5) on the card. Main discovery: the old `send` chain-depth guard never bounded sub-agent nesting. The child of `launchSubagent` gets its first prompt from the host, not as mail, so its turns are not `.mail` and its chain depth starts again at `firstChainDepth`. A nesting bound needs a count of the SessionParent chain in Router `start(_:)`. A refusal also needs a thrown error case, because `start` returns a summary. Finding 3: today's Extras `SessionStartRequest` has no field for the source, the reply id, the header or the depth, and `start` returns no message id, so Multitool can carry nothing more without a special case. I did not make the "refuse with a corrective" alternative: it would break a client `sendMessage` with `fromSession` to `@agent`, and the user directed the Router route instead.
  timestamp: 2026-12-19T00:19:31.321735+00:00
- actor: claude-code
  id: 01ma5tp55antg343hhxb0t37g1
  text: |-
    ### implement — stuck
    - evidence: `swift test` — 5324 tests in 413 suites passed, 0 failed (+3 new); 0 compiler warnings (only the dependency mlx-swift_Cmlx.bundle "missing creator" SwiftPM message). 9 files: Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionStartArguments.swift, SessionsToolChangeOperations.swift, SessionsGraphMutations.swift; Tests/FoundationModelsMultitoolTests/Fixtures/ForwardingSessionDirectory.swift, ToolOpNoticeTests.swift, PersonNoticeTests.swift, SessionsStartPathTests.swift, SessionsSharedParameterTests.swift, SessionsGraphMessagePageTests.swift. Findings 2 and 4 ticked. Findings 1 (SessionsToolMessageOperations.swift:187) and 3 (SessionsToolMessageOperations.swift:214) stay open, blocked on Router: Needs N1–N5.
    - next: the Router/Extras owners (^zq9dm8z) make N1–N4; then Multitool maps the start refusal to a corrective, carries the source and reply id, and sets messageID, each with the tests named on the card.
  timestamp: 2026-12-19T00:19:34.698806+00:00
- actor: claude-code
  id: 01ma6a0q3m8v5k2r7t9w4x6y1z
  text: |-
    Findings 1 and 3 (implement, after Router 47631940 / Extras a5644be landed):
    - Package.resolved: FoundationModelsExtras a5644be, FoundationModelsRouter 47631940. Extras a5644be needs MTPDrafterRegistration.mistralLarge5, so mlx-swift-lm (stable 45d112e) and then mlx-swift (stable 5fb4a41, MLXArray.updateCount) had to move too; without them the build fails in the dependency.
    - Finding 1: SessionDirectoryError.startRefused(reason:) maps to the new refusal kind START_REFUSED (SessionsRefusal.Kind.startRefused, docs/GUIDE.md row). The text is in one place, SessionsToolText.corrective(for: SessionDirectoryError): the reason of the directory, then "No session started. Do the work in this session, or send it to a session that exists." The GraphQL codedError/refusalKind name the case, so the tool and the mutation give the same corrective. Multitool keeps no copy of the limits: the bound is the directory's (SessionNesting / maxSendsPerTurn in Router).
    - Finding 3: SessionStartArguments gains source: SessionStartSource and reply: SessionStartReply (no optionals). `add session` / addSession give .user / .notAReply; a send to `@<agent>` gives SessionStartSource(sourceSession) / SessionStartReply(inReplyTo). request(by:) passes both into SessionStartRequest. start(with:by:) returns StartedSession; startedReceipt sets messageID from firstMessage .mail(id), and .hostPrompt (sub-agent) gives no id.
    - Tests (SessionsStartPathTests): source and reply of a user send reach the request; the receipt of a user send has the id of the first mail; a send to @agent past the bound (maxSubagentDepth 1) gives the corrective. SessionsGraphMutationTests: an add past the bound gives START_REFUSED with the tool's corrective. The three carry tests were watched RED, then GREEN; the two refusal tests could not run RED, because the build itself failed until startRefused was mapped.
  timestamp: 2026-12-19T01:30:00.000000+00:00
- actor: claude-code
  id: 01ma6a0q3m8v5k2r7t9w4x6y2a
  text: |-
    ### implement — changed
    - evidence: `swift test` — 5329 tests in 413 suites passed, 0 failed; 0 warnings from Sources/Tests (only dependency C++-module and mlx-swift_Cmlx.bundle messages). Files: Package.resolved; Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionStartArguments.swift, SessionsToolMessageOperations.swift, SessionsToolChangeOperations.swift, SessionsGraphMutations.swift, SessionsToolText.swift, SessionsRefusal.swift; docs/GUIDE.md; Tests/FoundationModelsMultitoolTests/SessionsStartPathTests.swift, SessionsGraphMutationTests.swift, Fixtures/SessionsToolFixtures.swift, Fixtures/ForwardingSessionDirectory.swift. Findings 1 and 3 ticked.
    - next: /review
  timestamp: 2026-12-19T01:30:01.000000+00:00
position_column: doing
position_ordinal: '80'
title: 'Sub-agent start: one path (D1 + N16 Multitool side)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

Decision default: keep `add session` as a thin entry that calls the one start path; a send to an `@agent` calls `start(with:by:)`.
The Extras `SessionStartRequest` nil fields (`agentID`, `workingDirectory`, `title`, `requestedByClient`) need the Extras owner: change only Multitool's side here.

## Items (from ^4zxajyy, verbatim)

- [x] **D1. A sub-agent is created two ways: `add session` / `addSession` and `send message` / `sendMessage` to `@<agent>`.**
  - Route A: `AddSession.execute` (Capabilities/Sessions/SessionsToolChangeOperations.swift:74-82) and `addSession` → `startedSession` (SessionsGraphMutations.swift:379-407). Both call `SessionsToolContext.start(with:by:)` (SessionsToolChangeOperations.swift:202-204) → `SessionStartArguments.request(by:)` (:116-133) → `directory.start(SessionStartRequest)`.
  - Route B: `SendMessage.execute` (SessionsToolMessageOperations.swift:57-63) and `sendMessage` (SessionsGraphMutations.swift:503-515) → `SessionsAddressReader.messageAddress` → `address(ofName:lookupFolder:)` (SessionsAddressReader.swift:365-370) gives `.agent(id:, folder: lookupFolder)` → `SessionsToolContext.send` (SessionsToolMessageOperations.swift:175-191) → `directory.send(OutgoingSessionMessage)`. The Router (`RouterSessionDirectoryMessages.startAgent`, FoundationModelsRouter …/Directory/RouterSessionDirectoryMessages.swift:638-651) then builds a second `SessionStartRequest` and calls `launchSubagent`.
  - The two routes meet only in Router `launchSubagent`. The request is built twice, with different rules:
    - Origin: A uses `.tool` (`.client` for a user); B uses `.message`.
    - Agent: A's agent is optional (AGENT.md of the folder, else the default agent); B needs a name, and the name is first resolved as a session slug or short id.
    - Folder: A takes an explicit `folder` (`~` expands, a relative path is refused); B always uses the lookup folder (the sender's folder, else the source session's folder).
    - Tags and title: A takes them; B has none.
    - Unknown agent: A gives `SessionsToolText.corrective(for: .unknownAgent)` ("No agent has the id …"); B gives `noSessionOrAgent`.
    - Result: A gives `SessionsToolText.started(summary)` (the `SessionsGraphSession` in GraphQL); B gives a `.started` receipt.
  - Fix: `SessionsToolContext.start(with:by:)` → `SessionStartArguments.request(by:)` becomes the only builder of a start.
    - In `SessionsToolContext.send`, when `address` is `.agent(id, folder)`, call `start(with: SessionStartArguments(agent: id, folder: folder, message: text, …), by: sender)` and return a `.started` receipt for the new session. It no longer hands an `.agent` address to `directory.send`.
    - The merge picks the origin rule of route A (`.tool`/`.client`, D90).
    - Then the Router's `startAgent` branch of `send` has no Multitool caller. Tell the Router (^zq9dm8z) so it can drop the `.agent` start from `send`.
    - If the user wants one entry point as well as one path, delete `AddSession` and `addSession`, and let the `send` route take `tags`/`title`. This choice belongs to the user; the merge above is required either way.
- [x] **N16.** `SessionStartArguments` (SessionsToolChangeOperations.swift:89-102), which the work uses.
  - `agent` `nil` = the default agent, `folder` `nil` = the starter's folder, `tags` `nil` = none, `title` `nil` = none. `request(by:)` (:116) copies them unchanged into Extras `SessionStartRequest`.
  - Enums: `AgentChoice { case folderDefault; case agent(String) }`, `StartFolder { case starter; case path(URL) }`, `SessionTitle { case untitled; case titled(String) }`, and `tags: Set<String>`.
  - Resolve in `request(by:)`. The Extras type needs the same change. This goes with D1.

## Review Findings (2026-12-18 18:07)

> Scope: `review sha HEAD~1..HEAD` — reviewed the diffs only — lines this change added or modified. 8 file(s) reviewed, 4 not reviewed.

> 4 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 4 file(s)

- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionStartArguments.swift:210` `review/caller-check` — The one start path does not emit the person notice. `AddSession.execute` (SessionsToolChangeOperations.swift) and `SessionsGraphResolver.startedSession` (SessionsGraphMutations.swift) each call `context.sessions.noteChange(of: started, as: .added)` after `start(with:by:)`, but the send route (`SessionsToolContext.send` → `startedReceipt`) does not, so a sub-agent started by a send to `@<agent>` (tool op or `sendMessage` mutation) gives the person no notice (D78 (c)). This is a remaining divergence between the routes, which the card forbids ("one shared path, other routes call it"). Move the `.added` notice into the shared start path (e.g. `start(with:by:)` notes the change on `sessions`), and delete the per-entry `noteChange` calls, so every start notifies the same way. Add a test that a send to `@<agent>` produces the `.added` notice.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolMessageOperations.swift:187` `review/caller-check` — A send to `@<agent>` no longer passes the Router's send guards. Before this change the `.agent` address went through `RouterSessionDirectory.send`, which runs `countSend` (`SessionMessageLimits.maxSendsPerTurn`) and `refusal(ofChainDepth:)` (`SessionMessageLimits.maxChainDepth`) before `startAgent`. Now it calls `directory.start(_:)` → `launchSubagent`, which checks neither, and no other layer bounds it (`SessionLauncher.launchSubagent` in FoundationModelsRouter and `SessionSubagentLaunch` / `AgentSessionLauncher` in FoundationModelsACPAgent have no depth, nesting or count limit). A session can now start a sub-agent that starts a sub-agent without bound, and start any number of sub-agents in one turn: unbounded sub-agent recursion is possible. Enforce a per-turn start count and a depth bound on the one start path (in Multitool before `directory.start`, or ask the Router (^zq9dm8z) to apply `maxSendsPerTurn` / a sub-agent depth limit in `RouterSessionDirectory.start` for a `.session` parent), so `add session`, `addSession` and a send to `@<agent>` share the bound. Add a test that a start past the bound is refused.
  - blocked on Router: see `## Needs from Router/Extras` (N1, N2). The limits live only in the Router; Multitool must not keep a second copy.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolMessageOperations.swift:214` `review/caller-check` — `startedReceipt` drops facts the old `.agent` send carried. `send(text:to:inReplyTo:from:sourceSession:)` ignores `sourceSession` and `inReplyTo` for an `.agent` address. For a user sender the Router's old `startAgent` delivered the first mail with the `UserMessageHeader` of `sourceSession` (D199 (f)) and the computed chain depth, and returned the `messageID` in the `started` receipt; `RouterSessionDirectory.start` delivers the first message with no header, the first chain depth, and the receipt now has no `messageID`. Carry the source session (and the reply id) through `SessionStartArguments` / `SessionStartRequest` into the first message, or refuse those arguments for an agent address with a corrective, and return the first message id in the receipt. Add a test for a user send to `@<agent>` with a `sourceSession`.
  - blocked on Router: see `## Needs from Router/Extras` (N3, N4). No field of today's Extras `SessionStartRequest` carries any of these facts.
- [x] `Tests/FoundationModelsMultitoolTests/Fixtures/ForwardingSessionDirectory.swift:38` `reuse/reuse` — `SessionDirectoryStartRequests` reimplements the recorder pattern of `SessionDirectoryTargets` (lines 20-35): a `Mutex`-guarded array, a read accessor, and an `add` that appends under `withLock`. The only difference is the element type. The near-match was not generalized, so the fixture now has three copies of the same recorder (`SessionDirectoryTargets`, `SessionDirectoryStartRequests`, and `SessionDirectoryPageRequests`, which has the same shape). Any fix to one copy has to be repeated in the others. Extract one generic recorder, e.g. `final class SessionDirectoryRecorder<Element: Sendable>: Sendable` holding `Mutex<[Element]>` with `values` and `add(_:)`. Make `SessionDirectoryTargets`, `SessionDirectoryStartRequests`, and the page-request recorder typealiases of it, or have the call sites use it directly. Keep the per-recorder doc comments on the typealiases.

## Needs from Router/Extras

Investigated 2026-12-18 against FoundationModelsRouter `37e9c55e` and FoundationModelsExtras `9cf7919`. Multitool now has one start path (`SessionsToolContext.start(with:by:)` → `directory.start(SessionStartRequest)`), so every rule below goes in that one Router entry, `RouterSessionDirectory.start(_:)`, and covers `add session`, `addSession` and a send to `@<agent>` together. Multitool keeps no copy of the limits.

What Multitool can carry today: nothing more. Extras `SessionStartRequest` (Sessions/SessionStartRequest.swift, `init` near the top) has `agentID`, `workingDirectory`, `firstMessage`, `tags`, `title`, `parent`, `requestedByClient`, `origin`. Multitool already fills each of them. No field carries the source session, the reply id, the user header or the chain depth, and `SessionDirectory.start(_:)` returns no message id. The only way to carry them would be to write them into `firstMessage`, which is a special case. So finding 3 has no Multitool-only fix.

- **N1. Per-turn start count on the one start path (finding 1).** Router `Directory/RouterSessionDirectoryLaunch.swift:82` `start(_:)`: on the `.session(caller)` branch, before `launchSubagent(_:caller:)` (:133), run the same guard that `send` runs (`Directory/RouterSessionDirectoryMessages.swift:126`): `countSend(from: .session(caller), in: OriginContext.current)` (`RouterSessionDirectoryMessages.swift:204`, `SessionMessageLimits.maxSendsPerTurn`). `countSend` and `refusal(ofChainDepth:)` (:220) are `private` in the `send` extension. Make them internal so that `start` and `send` call one copy. Why: `start` has no guard, so one turn can start any number of sub-agents. `add session` was never bounded, and now a send to `@<agent>` is not bounded either.
- **N2. A sub-agent nesting bound (finding 1).** The mail chain depth cannot bound nesting. `chainDepth(of:in:)` (`RouterSessionDirectoryMessages.swift:181`) reads the turn's `.mail` origin from the sender's ledger. But `launchSubagent` gives the child its first prompt through the host, not as mail, so the child's turns are not `.mail` and its sends start again at `firstChainDepth` (`RouterSessionDirectory.swift:151`). So the old `send` guard never bounded sub-agent nesting either: it bounded only the parent's mail chain. Needed: in `start(_:)` for `.session(caller)`, count the `SessionParent` chain of `caller` (parent of the parent, up to `.root`) and refuse above a limit. The limit would be a new `SessionMessageLimits.maxSubagentDepth` (`Directory/SessionMessageLimits.swift`, next to `maxChainDepth` / `defaultMaxChainDepth`), or `maxChainDepth` reused if the owner prefers. Also needed: a refusal that `start` can throw, because `start` returns a summary and not a receipt. Extras `Sessions/SessionDirectoryError.swift` would gain e.g. `case startRefused(reason: String)` (next to `case noLauncher`). Multitool then maps it to a corrective in `SessionsToolContext.send` (its `catch` list) and in `SessionsToolContext.answer` / the GraphQL `coding` wrapper, and adds the test "a start past the bound is refused". If `InMemorySessionDirectory.start` (Extras `InMemorySessionDirectory.swift:199`) applies the same limits, the Multitool unit test can run without a Router.
- **N3. Source session and reply id of the first message (finding 3).** Extras `SessionStartRequest` gains the facts that the old `.agent` send carried, as enums under the no-nil rule. For example `source: MessageSource { case none; case session(ULID) }` (D199 (f)) and `reply: FirstMessageReply { case none; case inReplyTo(MailID) }`. Router `start(_:)` root branch (`RouterSessionDirectoryLaunch.swift:82`, the `else` branch) builds the `OutgoingSessionMessage` for `deliverFirst` with `sourceSession` and `inReplyTo` from the request. It passes `userHeader(of:recorded:)` (`RouterSessionDirectoryMessages.swift:158`, private now) and the chain depth (`chainDepth(of:in:)`, which is `firstChainDepth` for a user sender) to `deliverFirst(_:chainDepth:userHeader:to:)` (`RouterSessionDirectoryMessages.swift:669`). Today it uses the defaults, so the first mail has no `UserMessageHeader`. Why: the old path, `startAgent` (`RouterSessionDirectoryMessages.swift:638`), did this for a user sender. After the change, Multitool's `SessionStartArguments` carries the source and the reply id from `send(text:to:inReplyTo:from:sourceSession:)` into the request, with the test "a user send to `@<agent>` with a `sourceSession` gives the first mail the header of the source".
- **N4. The first message id in the started receipt (finding 3).** Extras `Sessions/SessionDirectory.swift:28` `func start(_:) async throws -> SessionSummary` returns no message id. The root branch of Router `start(_:)` discards the `MailID` that `deliverFirst` returns. Needed: a result such as `SessionStart { summary; firstMessage: FirstMessage { case mail(MailID); case hostPrompt } }`, where `hostPrompt` is the sub-agent case, whose first message no ledger holds (as in the old `startAgent`). This also changes `InMemorySessionDirectory.start` and every Multitool caller of `start` (`SessionsToolContext.start(with:by:)` and its callers). Multitool's `startedReceipt` then sets `messageID` for `.mail`.
- **N5. Drop the dead `.agent` start of `send` (^zq9dm8z).** `RouterSessionDirectoryMessages.swift:139` (`case .startAgent`) and `startAgent` (:638) have no Multitool caller after 2cd82040. Remove them once N1–N4 move their guards and facts into `start(_:)`.