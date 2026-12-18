---
position_column: todo
position_ordinal: '80'
title: 'Sub-agent start: one path (D1 + N16 Multitool side)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

Decision default: keep `add session` as a thin entry that calls the one start path; a send to an `@agent` calls `start(with:by:)`.
The Extras `SessionStartRequest` nil fields (`agentID`, `workingDirectory`, `title`, `requestedByClient`) need the Extras owner: change only Multitool's side here.

## Items (from ^4zxajyy, verbatim)

- [ ] **D1. A sub-agent is created two ways: `add session` / `addSession` and `send message` / `sendMessage` to `@<agent>`.**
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
- [ ] **N16.** `SessionStartArguments` (SessionsToolChangeOperations.swift:89-102), which the work uses.
  - `agent` `nil` = the default agent, `folder` `nil` = the starter's folder, `tags` `nil` = none, `title` `nil` = none. `request(by:)` (:116) copies them unchanged into Extras `SessionStartRequest`.
  - Enums: `AgentChoice { case folderDefault; case agent(String) }`, `StartFolder { case starter; case path(URL) }`, `SessionTitle { case untitled; case titled(String) }`, and `tags: Set<String>`.
  - Resolve in `request(by:)`. The Extras type needs the same change. This goes with D1.