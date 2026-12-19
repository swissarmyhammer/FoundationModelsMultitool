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
