---
depends_on:
- 01MA5RZTKF1CVK6ZRBDQGCA6HC
position_column: todo
position_ordinal: 8a80
title: 'No nil with meaning: sessions (N15, N17-N28)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

The scope is runtime structures only. Configuration types and raw `@Generable` input that is resolved at the boundary are left out. Each item: where it is, what `nil` means, the enum that replaces it, and where the value is resolved. There are 58 items, covering about 290 fields; sections N56-N58 are the bulk patterns. Line numbers are as of commit 4baf06a0.

### Conflicts for the user to decide before the fix
- GraphQL nullable OUTPUT fields (N26, N38, N48, N57) are a published schema contract. The enum must still encode to `null`, or the user changes the schema.
- JSON Schema bounds (N50) follow JSON Schema, where a missing bound means unbounded.
- `@Generable` result types (N56): it is not yet checked whether they can hold an enum with associated values.

## Items (from ^4zxajyy, verbatim)

- [ ] **N15.** `SessionsToolContext` host services (SessionsToolContext.swift:18-40): `exporter`, `searcher`, `sharer`, `externalSessionHost`, `messageSource` and `reasoningEffortHost`.
  - `nil` means the feature is unavailable.
  - Enum: `HostService<S> { case notProvided; case provided(S) }`.
  - Resolve in `SessionsToolContext.init` (:64).
- [ ] **N17.** `SessionChanges` (SessionsToolEditOperation.swift:136-148), `Tags.add`/`remove` (:82, :85) and `ChangedSession.reasoningEffort` (:166).
  - `nil` means no change. Use: :201-228.
  - Enum: `FieldChange<T> { case keep; case set(T) }`, and the tags as sets that are never optional.
  - Resolve in `EditSession.call` and the `editSession` input.
- [ ] **N18.** `SessionSearchArguments` (SessionSearchRequestReader.swift:21-43).
  - `filter`, `limit`, `callerFolder`, `session` and `cursor`: `nil` = none, the default, none, every session, and the first page. Use: SessionQueryRequestReader.swift:178.
  - Enums: `SearchFilter`, a resolved `limit: Int`, `CallerFolder`, `SessionScope { case allVisible; case one(ULID) }`, and `PageStart`.
  - Resolve in `searchArguments()` and in the search op.
- [ ] **N19.** `SessionQueryRequest` (SessionQuerySearcher.swift:96-125).
  - `visible` `nil` = EVERY session, while an empty set = no session. Also `filter`, `preferredFolder`, `session` and `cursor`. Use: SessionQueryRequestReader.swift:187, 194.
  - Enum: `Visibility { case all; case only(Set<ULID>) }`, plus the enums of N18.
  - Resolve in `queryRequest(for:query:filter:)`.
- [ ] **N20.** The match `field` of a session query result (SessionQuerySearcher.swift:293).
  - `nil` means a match by meaning.
  - Enum: `MatchSource { case meaning; case field(String) }`.
- [ ] **N21.** The external-session argument structs (SessionsToolExternalOperations.swift:39-117).
  - `source`/`folder` `nil` = each, `automated` `nil` = false, `limit` `nil` = all, `callerFolder` `nil` = none, `fromTurn` `nil` = the first, `turns` `nil` = each, `name` `nil` = the default. Use: :861, :865.
  - Enums: `SourceFilter { case all; case source(String) }`, `FolderFilter { case all; case caller; case path(URL) }`, `Limit { case all; case most(Int) }`, `TurnStart { case first; case turn(Int) }`.
  - Resolve in the builders at SessionsGraphExternal.swift:64/86/126 and the ops (:267, :314, :399, :540). Extras `ExternalSessionQuery.folder`/`limit` need the same change.
- [ ] **N22.** `TranscriptPageRequest` (SessionsToolReadOperation.swift:22-31).
  - `offset` `nil` = 1, `entry` `nil` = none (an entry wins over the offset), `limit` `nil` = all. Use: :137-149.
  - Enum: `TranscriptStart { case first; case offset(Int); case entry(String) }`, plus `Limit`.
  - Resolve in the init (:264; SessionsGraphTranscript.swift:152).
- [ ] **N23.** Transcript and page state:
  - `nextMessage` (SessionsToolReadOperation.swift:88).
  - External `lastTurnOfSession`/`turnBefore` (SessionsToolExternalOperations.swift:155, 160).
  - `SessionsToolPageText.next` (:32).
  - `summary` (:145; SessionsToolReadOperation.swift:192).
  - Enums: `PageEnd { case more(next:); case end }` and `IndexEntry { case notIndexed; case indexed(ExternalSessionSummary) }`.
- [ ] **N24.** `SessionsGraphMutations.toolOpString` (:123).
  - `nil` means no tool op does this work.
  - Enum: `OpRules { case own; case sharedWith(String) }`.
- [ ] **N25.** GraphQL inputs whose `nil` means the caller session, passed down unchanged: the share input `id` (SessionsGraphShare.swift:156, 173, 191; use :269), `SessionsGraphForkInput.id` (SessionsGraphTypes.swift:513), and `SendInput.fromSession` (:529; use SessionsGraphMutations.swift:509).
  - Enum: `SessionTarget { case caller; case reference(ToolkitID) }`.
  - Resolve in the resolver.
- [ ] **N26.** Session domain output (SessionsGraphTypes.swift:164-208, 248-252, 439-450; SessionsGraphMessagePages.swift:195; SessionsGraphExternal.swift:209, 321, 375):
  - `pinnedAt`, `trashedAt`, `recap`/`recapAt`, `lastUsedAt`, `importedFrom`.
  - `parentID`, which means both "subagent of" and "fork of".
  - The message pair `sessionID`/`clientId`.
  - The receipt `messageId`/`reason`/`targetID`.
  - The page `target`, `folderIndexState` and `filePath`.
  - Enums: `PinState`, `TrashState`, `Recap { case none; case made(text:, at:) }`, `Lineage { case root; case subagentOf(ULID); case forkOf(ULID) }`, the existing `SessionMessageSender` for the sender pair, and `SendReceipt { case sent(id:, note:); case refused(reason:); case noTarget }`.
  - The schema conflict applies.
- [ ] **N27.** `SessionSearchHit` (SessionSearchHit.swift:60-87).
  - `entryID`/`messageNumber` `nil` = a session hit, or not known.
  - Fix: move them into `Kind`: `case session; case message(entryID:, number: MessageNumber)`, with `MessageNumber { case unknown; case number(Int) }`.
- [ ] **N28.** Export `path` (SessionsToolExportOperation.swift:35).
  - `nil` means the default file.
  - Enum: `ExportDestination { case defaultFile; case path(String) }`.

### Function parameters and returns whose `nil` has a meaning (not stored; fix with the type they feed)
- [ ] `SessionsToolContext.send(… sourceSession: ULID? = nil)`.
- [ ] `SessionsToolInput.sessionID`/`folder`/`agentID`/`nonBlank`/`pageSize` return `nil` for "not given".
- [ ] `SessionsGraphMutations.refusalKind(of:)` returns `nil` for NOT_FOUND.
- [ ] `SessionsToolContext.callerSession(of:)` returns `nil` for a client.
- [ ] `SessionsToolContext.init`, where every service defaults to `nil`.
- [ ] From other packages, filled by Multitool: Extras `SessionStartRequest` (`agentID`, `workingDirectory`, `title`, `requestedByClient`), Extras `ExternalSessionQuery` (`folder`, `limit`), and the `HookSession.current`/`ToolContext.current` task-locals.