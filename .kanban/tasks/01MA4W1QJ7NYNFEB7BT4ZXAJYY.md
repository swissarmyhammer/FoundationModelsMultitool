---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01ma5r27fh9sdr0y2mfkwpy4ch
  text: 'Audit picked up (no source changes in this phase). Sessions start finding: Multitool has two routes that create a sub-agent. (1) `add session` op (SessionsToolChangeOperations.swift AddSession.execute) and `addSession` mutation (SessionsGraphMutations.swift startedSession) both call SessionsToolContext.start(with:by:) -> SessionStartArguments.request(by:) -> directory.start(SessionStartRequest, origin .tool/.client, agent optional, folder/tags/title). (2) `send message` op / `sendMessage` mutation to `@<agent name>` that names no session: SessionsAddressReader.address(ofName:) gives SessionAddress.agent(id:, folder: lookupFolder), SessionsToolContext.send -> directory.send(OutgoingSessionMessage); the Router (RouterSessionDirectoryMessages.startAgent) builds a SECOND SessionStartRequest (origin .message, no tags/title, folder = sender''s folder) and calls launchSubagent. Both meet in Router launchSubagent, but the request is built twice with different rules (origin, folder default, tags/title, unknown-agent corrective). Parallel sub-audits running for invocation decoders, GraphQL-vs-op, shell runners/output cuts, nil-with-meaning.'
  timestamp: 2026-12-18T23:33:44.561124+00:00
- actor: claude-code
  id: 01ma5rrkxz7evxq5da71bj0m5y
  text: |-
    ### implement — no-change
    - evidence: audit: 16 duplicate pairs, 58 nil cases recorded on task (description sections `## Audit: duplicate paths` D1-D16 and `## Audit: nil with meaning` N1-N58). No source changed. I read both sides of D1, D2, D3 (Execute, GitGraphResolver.unbudgeted), D4 and D5 myself; the rest come from parallel read-only sub-audits, and I spot-checked N6, N8, N29 and N40.
    - Open decisions for the user before the fix: D1 (keep `add session` as a second entry point or delete it); D3 (whether the fixed caps `maximumShownHits` and `summaryDescriptionCharacterLimit` count as size rules); D4 (the approval policy for a GraphQL caller); the nil conflicts (GraphQL nullable output fields, JSON Schema bounds, `@Generable` result enums).
    - next: send the list to the ACP session (foundationmodelsacpagent-f4) before any fix, then fix with TDD.
  timestamp: 2026-12-18T23:45:58.207102+00:00
- actor: claude-code
  id: 01ma5s4pfn216547kvesxae1jb
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD (38f2cf34) — 0 findings, 0 confirmed, 0 refuted; 36 files, all .kanban/, excluded by .reviewignore. Deliverable completeness check: all 6 candidates addressed (D1; D2 + "already one path"; D4/D6-D10 + sessions/shell/kanban/skills/git/environment noted; D2/D11-D14; D3 + pending envelope + correctives; shell one-runner + D15 + D3 fullText). 16 D + 58 N items all [x], each with an arrow to one of 16 fix cards; every card exists in todo, contains its items verbatim (74/74 match), "Fix with TDD", a back-reference to ^4zxajyy, and is linked in a depends_on chain. The 12 unchecked function-parameter bullets and the cross-package asks (Router ^zq9dm8z, Extras owner) are carried onto the cards. No prior Review Findings sections.
    - next: none — task moved to done
  timestamp: 2026-12-18T23:52:34.037344+00:00
- actor: claude-code
  id: 01ma5s56xyybt56thf24sn56xs
  text: |-
    ### finish iteration 1 — clean
    - implement: no-change — audit only: 16 duplicate pairs, 58 nil cases recorded on the card
    - sent: full list sent to the ACP session (foundationmodelsacpagent-f4) on 2026-12-18 before any fix (msg 53e409cd)
    - split: 16 fix cards, chain ^7f3yk1s → ^2bz3at7
    - commit: 38f2cf34
    - review: clean — 0 findings, 74/74 items mapped
  timestamp: 2026-12-18T23:52:50.878020+00:00
depends_on:
- 01MA4W1HHZT706YQNNPXBY99RH
position_column: done
position_ordinal: ffffffffffffc680
title: 'Audit: merge each job Multitool does through two or more implementations'
---
Audit sent to the ACP session (foundationmodelsacpagent-f4) on 2026-12-18. Fixes are tracked on the cards below.

User: "i didn't ask for two different ways to create sub agents". Find each place where Multitool does one job through two or more implementations; for each pair give files/lines, what differs, and the fix (one shared path, the other route calls it). Send the list to the ACP session (foundationmodelsacpagent-f4) BEFORE fixing; then fix with TDD. No special cases: merge the paths.

Candidates first:
- sessions start (Capabilities/Sessions/SessionsToolChangeOperations.swift ~78/117, SessionStartRequest startedBy: caller) vs sessions.sendMessage to an agent address: does Multitool build the start request two ways? (Router routes both to launchSubagent, card ^zq9dm8z.)
- A tool reached directly and through runCode: one instance, one decoder (see ^xby99rh).
- GraphQL groups vs op-style tools of the same noun (kanban, sessions, skills, files, shell): one implementation of a mutation and an op?
- Argument aliases / forgiving decoding: one shared normalizer or per-tool copies?
- Result shaping: output cuts (the Router attaching layer is now the one size rule; remove any other cut), pending envelope, error correctives.
- shell.run / execute / getLines / fullText: one command runner?

## Audit: duplicate paths

Audit of 2026-12-18. No source changed. Line numbers are as of commit 4baf06a0. Items are in order of impact.

- [x] **D1. A sub-agent is created two ways: `add session` / `addSession` and `send message` / `sendMessage` to `@<agent>`.** → ^7f3yk1s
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

- [x] **D2. Arguments are normalized one way for a snippet call and another way for a direct call.** → ^erj3p07
  - Implementation 1: `ToolInvoker.validated` (Invocation/ToolInvoker.swift:319-332). It renames arguments (`renamingArguments` 688-765), wraps a string into a string array (530-543), encodes an object or array into JSON text and joins a shell `command` array (561-605), maps enum synonyms (637-685), and validates layer 1. Only the snippet route runs it (MultiTool.swift:1741-1756 → `invokeNoting`). The model door `ToolInvoker.answer` (:235-243) runs it for a scripted stub model only.
  - Implementation 2: `FilesTool.normalized` (Capabilities/Files/FilesTool.swift:184-210). It reads spellings with `ParameterReader.read` plus the public `ToolInvoker.wrappingStringsInStringArrays` (ToolInvoker.swift:497-503). It runs on both `call` and `perform`, so a snippet `files` call reads the spellings three times.
  - Every other direct root tool does none of these steps: `ShellTool.call` (:158), `SessionsTool.call` (:245), Web, Ask, Snapshots and MCPServers pass the arguments straight to `OperationTool.call`.
  - Differences:
    - A direct `files` call gets the rename and the wrap only. Every other direct tool gets none. A direct `shell({command:[…]})` gets no join.
    - On a conflict, `FilesTool` uses `try?` and passes the arguments through; `ToolInvoker` throws `conflictingParameter`.
    - Tests that drive `ToolInvoker.answer` check behavior that a real model does not get.
  - Fix: Make the schema-driven steps of `validated` one function over an `OperationDescriptor` and its payload. Call it in one wrapper at the root-tool boundary that both the direct mount (`makeSessionTools`, MultiTool.swift:360-390) and `OperationVerbTool.call` pass through. Then:
    - Delete `FilesTool.normalized` and the public `wrappingStringsInStringArrays(_:of:toolName:)`.
    - `ToolInvoker.answer` becomes that wrapper's `call`, or is deleted.

- [x] **D3. Multitool has its own output-size rule (`ModelTextRoom`) beside the Router's `ToolOutputAttaching`.** → ^xmfde73
  - The Router rule (FoundationModelsRouter/Sources/FoundationModelsRouter/Session/ToolOutputAttaching.swift:62-260):
    - A String tool result, `runCode` included, that is over `TokenBudget.toolOutputLimit` is written whole to `attachments/`.
    - The model gets a stub: the path, the size, a head and tail preview, and how to read the rest.
    - The Router gives its tools no `ToolContext.modelTextBudget`, so the Multitool cuts never fire under the Router. They fire under any other host that sets a budget, and in tests.
  - The Multitool machinery: Rendering/ModelTextRoom.swift:93-417, Rendering/ModelTextRoom+Pages.swift:55-137, Rendering/FullTextStore.swift, plus the Extras `Page.fitted` and `ModelText.fitted`. Its callers:
    - Shell `run`: Shell/Execute.swift:443-451, 686-693 (`fittedReportFields` → `fittingTailCount`, `tailNote` 762-765) and 793-799 (`rendered` → `fit`).
    - Shell search: Shell/GrepHistory.swift:168-197 (`fitPage`, `lineCut`).
    - The `runCode` answer: MultiTool.swift:604, 613, 664-666, 807 (`answer.text(in: modelTextBudget, keepingFullTextsIn:)`), Rendering/SnippetAnswer.swift:105-223, the `fullText(id)` global (MultiTool+SandboxGlobals.swift:160, 373-386), and MultiTool+Forking.swift:42.
    - MCP: `MCPTool.call` at MCP/MCPTool.swift:135-147 (the rest of the text is lost), and `MCPServersToolText.fittedPage` at MCPServersToolOperations.swift:912-925.
    - Web: Web/Fetch.swift:200-245 (`fitting`), and Web/WebToolSearchOperation.swift:118-126.
    - Files: Files/FilesToolText.swift:270-305 (`FilesPage.cut`/`fit`), used by FilesToolOperations.swift:81 and :140.
    - Git: Git/Diff.swift:335-420, Git/Commit.swift:214-217 and 280-290, Git/Log.swift:232-235 and 306-315. These are dead in production, because `GitGraphResolver.unbudgeted` (GitGraphSchema.swift:141-145) clears `ToolContext`.
    - Sessions: Sessions/SessionsToolPageText.swift:58-178. This is a third copy of the doubling-then-halving search, beside `ModelTextRoom+Pages.largestFittingCount` and Extras `Page.fitted`. Also SessionsToolExternalOperations.swift:442-445 and 482-487 (`fullCheck`/`isFull`).
    - Discovery: Discovery/SearchToolsTool.swift:330-337.
  - Differences from the Router rule:
    - The Multitool cuts per result to the free room of the context; the Router uses the smaller of a token limit and that room.
    - The Multitool loses the rest of the text, or keeps it in memory only (`FullTextStore`, gone after a restart or a fork); the Router keeps a durable file.
    - The Multitool cuts inside fields and moves cursors; the Router replaces the whole result with a stub.
  - Fix:
    - Delete every call above, so each verb returns its whole result.
    - Delete ModelTextRoom.swift, ModelTextRoom+Pages.swift, FullTextStore.swift, the `fullText` global with its declaration and description, the `fullTexts` fork copy, the `SessionsToolPageText` search, `fullCheck`/`isFull`, and `GitGraphResolver.unbudgeted`.
    - Reduce `SnippetAnswer.text(in:)` to the whole text.
    - Remove the fields and texts that only a cut sets: `GitDiffResult.isContentCapped` and Diff.swift:690; the "Showing the last N" `outputNote` case and Execute.swift:914-922; Fetch.swift:366; `SessionsToolPageText.restOfItem`. Keep the unread-output note.
    - Ask the Extras owner whether `Page.fitted` and `ModelText.fitted` go too.
    - Not size rules, so keep them: model paging (`files.read` offset/limit, `read shell` start/end, `search shell` limit/cursor, blame/log/commit `limit`, `web.read` `maxCharacters`), `ListPaging.defaultSize`, the `WebFetchPolicy.maxBytes` download cap, and the `outputLimitNames` shim (it ignores `maxChars` with a note).
    - Two fixed caps for the user to decide on: `maximumShownHits = 3` (Sessions/SessionsToolText+Search.swift:57, 198), which limits the hits shown in each session row; and `summaryDescriptionCharacterLimit = 2_000` (Surface/APISurface.swift:170, 220-238), which applies to the selection-prompt text, not to a tool result.

- [x] **D4. MCP server add and update are written twice, and the GraphQL side skips the user approval.** → ^gnyvazp
  - Op: `add mcp server` (MCP/Registry/MCPServersToolOperations.swift:325-339) runs `MCPServersToolText.entry` (1011-1023) + `envMap`/`headerMap` (1030-1060) → `registry.validate` → `requireApproval` → `registry.add`. `edit mcp server` (398-417) runs `registry.changed` → `requireApproval` when `changesWhatRuns` → `registry.edit`.
  - GraphQL: `addMCPServer` (MCPServersGraph.swift:350-361) runs `MCPServersGraphAddInput.entry()` (MCPServersGraphTypes.swift:332-349) → `registry.add`. `updateMCPServer` (:371-381) runs `registry.update`.
  - Differences:
    - GraphQL asks the user for no approval for an add, or for a change of command, args or url, and the agent can reach that endpoint.
    - The op refuses a stdio server with headers; GraphQL drops the headers without a word.
    - The op reads `NAME=value` text; GraphQL reads `{name, value}` objects.
    - The op validates twice: `validate`, then `add` validates again.
  - Fix: One function on `MCPServersToolContext` (or a shared registry-side context) takes a neutral entry shape. It builds the entry, validates once, asks for the approval and makes the registry call. Both resolvers call it. The GraphQL caller's approval policy (the agent through GraphQL must be approved; a client may be pre-approved) is for the user to decide.

- [x] **D5. A root-tool group call `tools.<root>({op})` resolves the op in a JS table, not with the Extras resolver.** → ^5m91f20
  - Implementation 1: MultiTool+RootToolGroups.swift:42-44 (`opKey`), 73-81 (`verbsByOpKey`) and 99-128 (the JS `f` and `opKey`). An unknown op throws a `TypeError` with its own text.
  - Implementation 2: a direct call → Extras `OperationTool.call` → `matchAndResolve`, with `defaultVerbAliases`, noun-table verb aliases, `VerbFamilies`, op inference from the keys, and the first list page for a `show` with no id. For sessions there is also `SessionsPayloadReader.opString(named:)` (SessionsPayloadReader.swift:239-251).
  - Differences: `tools.sessions({op:"unshare session"})`, `create`→`add`, and a call with no `op` on a tool with several verbs all resolve on a direct call and throw in a snippet.
  - The corrective is also written twice. The JS text "has no op … Its verbs …" (RootToolGroups.swift:118-119) lists every verb, with no cap and no discovery pointer. `UnknownToolHint.groupCallResolution`/`groupCallText` (Discovery/UnknownToolHint.swift:345-360, 433-450) caps the list and points to searchTools/docs. A direct call gets a third text, Extras `OperationError.unknownOperation`.
  - Fix:
    - The group function sends the whole payload, `op` included, to one host function. That function resolves it with `parent.operationDescriptor(for:)` (the Extras resolver), then calls the verb binding.
    - Delete `verbsByOpKey`, `RootToolGroup.opKey`, the JS `opKey`, and the JS error texts. An unknown op gets the Extras `unknownOperation` corrective on both routes.
    - `groupCallResolution` stays only for a group that is not a root tool.

- [x] **D6. Files: one file is read two ways (`read file` vs GraphQL `File.text`).** → ^94b3f6p
  - Op: `ReadFile.execute` (Files/FilesToolOperations.swift:258-267) runs `LineRange.repair` → `Read.call` (Read.swift:213-236). That is `windowViolation`, then `pathGuard.validate(path, for: .read)` (a regular-file check), then `PathCorrective.readData`, then a UTF-8 decode. It gives numbered lines, a `hash` and a window `note`.
  - GraphQL: `Query.file` (FilesGraphSchema.swift:209-211) uses `guardedURL` with no `.read` target check. `File.text` (FilesGraphCatalog.swift:332-351) then does its own `Data(contentsOf:)` and UTF-8 decode, and calls `Read.windowText`.
  - Differences:
    - GraphQL has no regular-file check and no `windowViolation`, although the doc at Read.swift:257-266 says it has.
    - A binary file gives a correction in the op and `null` in GraphQL.
    - A read error is a correction in the op and `UNREADABLE_FILE` in GraphQL.
    - A window past the end gives a note in the op and an empty string in GraphQL.
    - GraphQL gives no hash.
  - Fix: Split the guard, read and decode steps out of `Read.call` into one function (for example `Read.content(at:) -> Result<(content, hash), PathViolation>`), and have `File.text` call it and `windowViolation`. Pick one answer for a binary file, and use it on both routes.

- [x] **D7. Files: each GraphQL mutation runs a second path guard in front of the verb's own guard.** → ^94b3f6p
  - Op side: each verb guards its own path. `Write.swift:159` uses `validate(path, for: .write)`. Edit, Delete, RemoveDirectory, MakeDirectory and `Patch.apply` use `context.pathGuard`. `TrashFile.execute` (FilesToolOperations.swift:459-473) also runs its own `validatePath` and `isDirectory`.
  - GraphQL side (FilesGraphMutations.swift) runs `guardedURL` (`absentFolders: .accepted`), `existingURL` (460-467) or `removableURL` (477-487) first:
    - `addFile` 185-197, `updateFile` 214-233, `addFolder` 377-389, `removeItem` 425-436.
    - `trashFile` 294-309 guards three times.
    - `applyPatch` 335-351 parses the patch a second time and guards each path (340-342) before `Patch.apply` parses and guards again.
    - `addFile` checks for an existing item twice: `item(at:)`, then `AtomicWriter.DestinationExistsError`.
  - Differences:
    - GraphQL throws `PATH_REFUSED`/`NOT_FOUND` before the verb runs; the op returns the verb's correction.
    - The two guards run with different `absentFolders` and target rules, so they can disagree.
  - Fix: The verbs hand back their typed `PathViolation` (in the result, or as a `Result`). The resolvers map it to `PATH_REFUSED`/`NOT_FOUND`, and the pre-guards and the second patch parse are deleted.

- [x] **D8. Files: search by name and by text is written twice (`search files` vs `Query.glob` / `Query.grep`).** → ^94b3f6p
  - Op: FilesToolOperations.swift:73-141. `searchByName` (123-141) refuses `type`/`contextLines`/`outputMode` without a pattern, runs `Glob.checkPage`, then pages. `textHits` (96-113) refuses `respectGitIgnore:false`, builds `GrepArguments` (with `caseInsensitive = !caseSensitive`), then pages.
  - GraphQL: FilesGraphSearch.swift:78-88 (`glob`) and 98-110 (`grep`) each run `guardSearchPath` and build their own arguments. `Query.search` (FilesGraphCatalog.swift:283-301) already calls `SearchFiles.textHits`, so GraphQL has two text searches.
  - Differences:
    - GraphQL `grep` does not page, takes `caseInsensitive` directly, and has no `respectGitIgnore` refusal.
    - A path outside the session gives `PATH_REFUSED` in GraphQL and the verb's correction in the op.
    - The op's corrections use the operation names (`withOwnNames`); GraphQL keeps the verb names.
  - Fix: Delete GraphQL `grep`, because `search` already calls `SearchFiles.textHits`. Split a by-name function out of `searchByName`, and have both the op and GraphQL `glob` call it.

- [x] **D9. Files: "the items of one folder" has two meanings (`list files` vs `Query.files`).** → ^94b3f6p
  - Op: FilesToolOperations.swift:411-418 → `List.call` (List.swift). It reads with `readDirectory`, filters by the host exclude patterns only, and puts `/` after a folder name.
  - GraphQL: FilesGraphCatalog.swift:265-268 → `listedFolder` (FilesGraphSchema.swift:185-200, which runs `List.readDirectory` for validation only) → `FilesGraphTreePage.read` (FilesGraphTreePage.swift:58-70) over `FilesGraphLevels`/`FilesTreeWalk`, with `FilesGraphTree.items` (378-450) as a fallback.
  - Differences: GraphQL applies the git ignore rules and the index, hides hidden files, shows a package as a leaf, and gives kind, size and date. The op lists every name. Paging also differs: limit/cursor in the op, first/after/filter/under in GraphQL.
  - Fix: The GraphQL level reader is the one meaning; it matches the ignore rules of the search verbs. `ListFiles.execute` calls the one-level read and renders `name` or `name/`. Delete `List.call`'s own listing.

- [x] **D10. Snapshots: take and rollback are written twice (op vs `takeSnapshot` / `rollbackSnapshot`).** → ^yn7gers
  - Op: TakeSnapshot.swift:44-49 and RollbackSnapshot.swift:55-60 → `SnapshotsContext.perform` (SnapshotsContext.swift:79-95). It takes the key and owner from `HookSession.current`, calls `store.take`/`rollback`, turns an error into an in-band correction, and shapes the result with `modelCheckpoint` (40-46).
  - GraphQL: SnapshotsGraphCatalog.swift:217-223 and 236-243 → `rollback`/`changeTimeline` (SnapshotsGraphSchema.swift:223-266). It uses `sessionKey(sessionId)`, the owner from `liveOwner` (`storeOwner(sessionId) ?? sessionId`), a `requireAvailable` pre-check (:327), and coded errors. It shapes the result with `SnapshotsGraphSnapshot.init`, whose owner mapping (208-210) is a copy of `modelCheckpoint`'s.
  - Differences:
    - The op has no live-owner mapping after a model switch, and no `requireAvailable` check.
    - A call with no session gives a correction in the op and `NOT_FOUND` in GraphQL.
    - `RollbackSnapshotOperation` is named as the identity of the mutation (SnapshotsGraphGroup.swift:93-96), but the mutation does not call it.
  - Fix: Move `changeTimeline` into `SnapshotsContext` as the one path. The op resolves its session from `HookSession.current`, calls it, and turns the coded error into its correction. Share one owner mapping.

- [x] **D11. The argument aliases of one verb come from two sources: the descriptor and `AliasTableOwning.aliasTables`.** → ^kgnz7bn
  - Source 1: `OperationVerbTool.declaredArgumentAliases` (Surface/OperationVerbTool.swift:413-416) reads `descriptor.parameters[].aliases`. Extras fills these from `resolver.acceptedAliases`.
  - Source 2: `OperationVerbTool.aliasTable` (:398-404) reads `AliasTableOwning`, with conformances at ShellTool.swift:217, SessionNames.swift:290 and MCPServerNames.swift:54. Each lists again the tables it already gives `OperationResolver(nouns:)` (ShellTool.swift:112, SessionsTool.swift:181, MCPServersTool.swift:120). `ArgumentSpellings.renames` (Invocation/ArgumentSpellings.swift:72-76) merges the two sources again.
  - Differences: The fallback uses its own `hasSameWordsInEitherNumber` lookup and skips the shared tables. Files, Web and Snapshots do not conform and get the same result from the descriptor alone.
  - Fix: `OperationVerbTool` builds `ParameterSpellings` from `descriptor.parameters` only, as `FilesTool.spellings(of:)` does. Delete `AliasTableOwning` and its three conformances.

- [x] **D12. An enum value is matched forgivingly two ways: `ToolInvoker` and GraphQL `EnumValueMatch`.** → ^kgnz7bn
  - Implementation 1: `ToolInvoker.mappingEnumValueSynonyms` (Invocation/ToolInvoker.swift:625-685). It ignores letter case, reads a synonym table (`class`→`type`, `fn`→`function` …), takes the first match, and adds a note.
  - Implementation 2: `EnumValueMatch` (GraphQLComposition/EnumValueMatch.swift:40-89). It ignores letter case, `_` and `-`, needs a unique match, has no synonyms, and warns with `ENUM_VALUE_MATCHED`.
  - Differences: `kind:"class"` works only in a snippet. `get_symbol` matches only in GraphQL. With two candidates, one takes the first and the other refuses.
  - Fix: One `EnumValueMatch.match(_:among:)`. It uses `OperationKeys.normalized`, needs a unique match, and reads the shared synonym table. The ToolInvoker step and the GraphQL walk both call it.

- [x] **D13. GraphQL argument-name aliases are a word list of their own, apart from the noun alias tables.** → ^kgnz7bn
  - Tables: Extras `NounAliasTable.Search.parameterAliases` (`query` ← text, q; `limit` ← first), `FileNames.patternAliases` (Files/FileNames.swift:158), and `SharedArgumentNames.table` (Invocation/SharedArgumentNames.swift:24-30).
  - GraphQL: `pageSizeWords` (GraphQLComposition/PageSizeArgument.swift:22) and `searchWords` (SearchArgument.swift:21), applied by `ArgumentRename.renamed` (PageSizeArgument.swift:74-100).
  - Differences: `top`/`take`/`max` rename only in GraphQL; `regex`/`expression` rename only on the tool. GraphQL ignores letter case only, not `OperationKeys.normalized`.
  - Fix: Put the page-size and search words in the Extras alias tables, and have `ArgumentRename` read each field's aliases from them (`NounAliasTable+FieldAliases`).

- [x] **D14. The "op key" normalization is written six times.** → ^kgnz7bn
  - The shared one: Extras `OperationKeys.normalized` (lowercase, no `_` or `-`).
  - The copies:
    - `RootToolGroup.opKey` (MultiTool+RootToolGroups.swift:42-44) and the JS `opKey` (:116) also remove whitespace.
    - `SessionsPayloadReader.words(of:)` (SessionsPayloadReader.swift:177-179) also removes whitespace.
    - `EnumValueMatch.normalized` (EnumValueMatch.swift:86-88) is a verbatim copy.
    - The JS `norm` (MultiTool+ForgivingBindings.swift:328) is a copy.
    - `OperationVerbTool.opKey = "op"` (OperationVerbTool.swift:51) duplicates `OperationKeys.opFieldName`.
  - Differences: Whitespace counts in some copies and not in others.
  - Fix: Add `OperationKeys.normalizedOp` (whitespace-insensitive) in Extras and use it in place of the Swift copies. Use `OperationKeys.normalized` in `EnumValueMatch` and `opFieldName` in `OperationVerbTool`. Emit the JS helper from one Swift string. Many of these copies go away with D5 and D12.

- [x] **D15. Shell output lines are numbered in three places, and `run` reads the stored output twice.** → ^mbmnaqx
  - Implementation 1: `Execute.setOutput` (Shell/Execute.swift:703-711) gives `"N: text"`. `snippetValue` → `addWholeOutput` (207-266) reads every stored line a second time into `__wholeOutput`.
  - Implementation 2: `GetLines` (Shell/GetLines.swift:149) builds `"N: text"` on its own.
  - Implementation 3: the JS shim (MultiTool+ForgivingBindings.swift:394-399) strips `/^\d+: /` and builds `${n}: ${l}` again.
  - Differences: Today the report is a tail cut to the budget and the snippet gets the whole output from the second read. With D3 done, the first read already holds every line. The comments at Execute.swift:229 and ForgivingBindings.swift:32 speak of a "32-line tail" that no constant gives any more.
  - Fix: One line formatter (for example `LogLine.numberedText`) used by Execute and GetLines. The report carries the lines once, and the shim builds `lines` from them. Delete `addWholeOutput`'s second read and `wholeOutputField`.

- [x] **D16. An answer text is parsed as JSON twice, and `plainText` is applied in each tool.** → ^erj3p07
  - Implementation 1: `OperationVerbTool.output`/`isJSONContainer` (Surface/OperationVerbTool.swift:368-381) uses `JSONSerialization`.
  - Implementation 2: `ArgumentMarshaler.jsonContainer` (Invocation/ArgumentMarshaler.swift:384-394) decodes `InterpreterValue`. The snippet route runs both, one after the other (`SnippetOutput.value` → `renderOutput`).
  - `OperationToolAnswer.plainText` (Surface/OperationToolAnswer.swift:18-20) is called by hand in the `call`/`perform` of Shell, Sessions, Web, Ask and MCPServers, and not in Files or Snapshots.
  - Differences: For well-formed JSON the two parses agree. Whether a JSON-string answer is unwrapped depends on the tool, not on the route.
  - Fix: `OperationVerbTool.call` returns the text, and `jsonContainer` does the one parse. Apply `plainText` once, in the shared wrapper of D2.

### Already one path (checked; no change)
- Sessions op and mutation pairs (MT-10) share their work: send, reply, update message, trash, restore, change, fork, share and external all go through `SessionsToolContext` functions, which are `context.actions` on the GraphQL side. The GraphQL side adds only `requireExisting`. Errors: `coding`/`codedError` reuse `SessionsToolText.corrective(for:)`.
- A tool reached directly and from a snippet is the same instance. `RegistrySource.verbs(of:)` builds each `OperationVerbTool` over the root tool, and its `call` is `parent.perform`. The argument handling is the duplicate (D2).
- `SearchToolsTool`: one instance is mounted and also bound as `tools.searchTools` (MultiTool.swift:383-388).
- Shell: one spawn, `ShellRunner.swift:451` (`Subprocess.run`), whose only production caller is `Execute.swift:431`. `RunShell`/`ReadShell`/`SearchShell` forward to Execute, GetLines and GrepHistory. Lines are split in one place (ShellCommandOutput.swift:136). There is no GraphQL shell group. `ShellExitGate` and `StdioServerProcess` (a long-lived JSON-RPC server) do other jobs. Git uses libgit2 and Web uses URLSession; neither spawns a process.
- The pending envelope is built by the Extras engine through `RunBinding`. `PendingInnerCalls` and `InFlightInnerCalls` do different jobs.
- `ToolInvokerRefusal` wraps `ToolInvokerError`: one builder.
- `ResultRenderer.serialize` is shared by SnippetAnswer, ToolReturnLedger, ToolErrorRecord, Execute and ShellToolOperations. `ToolContentRenderer` does not cut.
- Files write, edit and patch: the op and the mutations call `Write.write`, `Edit.call` and `Patch.apply`. GraphQL `search` and `trashFile` call `SearchFiles.textHits` and `TrashFile.execute`. Apart from that, D7 still applies.
- MCP servers list, search, show, trash, restore, empty, enable, disable, tag, untag and diagnostics call one registry function each.
- Git and Environment are GraphQL only. Kanban and skills are not in this package; `BuiltinSkills.swift` only finds the `skills/` folder.

## Audit: nil with meaning

The scope is runtime structures only. Configuration types and raw `@Generable` input that is resolved at the boundary are left out. Each item: where it is, what `nil` means, the enum that replaces it, and where the value is resolved. There are 58 items, covering about 290 fields; sections N56-N58 are the bulk patterns. Line numbers are as of commit 4baf06a0.

### Conflicts for the user to decide before the fix
- GraphQL nullable OUTPUT fields (N26, N38, N48, N57) are a published schema contract. The enum must still encode to `null`, or the user changes the schema.
- JSON Schema bounds (N50) follow JSON Schema, where a missing bound means unbounded.
- `@Generable` result types (N56): it is not yet checked whether they can hold an enum with associated values.

### Core invocation, composition and context
- [x] **N1.** `MultiTool.Registry.innerCallCheck` (MultiTool.swift:46), `RegistrySource.innerCallCheck` (Surface/RegistrySource.swift:119) and `SandboxNoticeOutbox.gate` (Invocation/SandboxNoticeOutbox.swift:117). → ^qgca6hc
  - `nil` means no check before an inner call. Use: MultiTool.swift:745 `innerCallCheck.map {…}`.
  - Enum: `InnerCallGate { case unchecked; case checked(InnerCallCheck) }`.
  - Resolve in `Registry.init` (MultiTool.swift:115).
- [x] **N2.** `MultiTool.LiveTool.journalOp` (MultiTool.swift:1024), `APISurface.Entry.group` (Surface/APISurface.swift:21) and `UnknownToolHint` `group` (:265). → ^qgca6hc
  - `nil` means a standalone tool. Use: MultiTool.swift:1038 `journalOp ?? tool.name`.
  - Enum: `EntryPlacement { case standalone; case grouped(group: String, journalOp: String) }`.
  - Resolve in `APISurface.addGroup`/`addTool`.
- [x] **N3.** `InnerCallName.identifierField` (Invocation/PendingInnerCalls.swift:22) and the pending call's `identifier` (:60). → ^qgca6hc
  - `nil` means no run-id field, or no id given. Use: MultiTool.swift:1039.
  - Enums: `RunIDField { case none; case field(String) }` and `RunIdentifier { case unidentified; case identified(String) }`.
  - Resolve where `LiveTool` is built (MultiTool.swift:1035-1040).
- [x] **N4.** A bare run is `ToolContext? == nil`: `InFlightInnerCalls.context` (:65) and `.lease` (:53, where `nil` has two meanings), `OutputProgressCollector.context` (Shell/OutputProgressCollector.swift:63), and `MCPServer+Call` `context`/`lease` (:80, :90). → ^qgca6hc
  - Use: InFlightInnerCalls.swift:154 `guard let context`.
  - Enums: `CallHost { case bare; case session(ToolContext) }` and `CallLease { case snippetRunning; case bare; case held(BackgroundWork) }`.
  - Resolve where `ToolContext.current` is read once, at the start of runCode and of an MCP call.
- [x] **N5.** `JSCInterpreter` `hookSession` (Interpreter/JSCInterpreter.swift:688). → ^qgca6hc
  - `nil` means no session is bound. Use: :747.
  - Enum: the `CallHost`-style enum of N4.
  - Resolve in the init (:721).
- [x] **N6.** The GraphQL caller is `GraphQLViewer?`: `GroupRunContext.viewer` (GraphQLComposition/GroupRunContext.swift:52), `ComposedGraphQLSchema+Search.swift:33`, `MCPServersGraphContext.viewer` (MCPServersGraph.swift:223) and `SessionsVisibility.viewer` (SessionsVisibility.swift:23). → ^qgca6hc
  - `nil` means the agent. Use: SessionsVisibility.swift:122 `guard viewer == nil`; SessionsToolContext.swift:102.
  - Enum: `GraphQLCaller { case agent; case client(GraphQLViewer) }`.
  - Resolve at the run entry of the composed endpoint (ComposedGraphQLSchema+Run.swift:198).
- [x] **N7.** The call session is `String?`: `GroupRunContext.session` (:55), `ComposedGraphQLEndpoint.session` (:51), `ComposedGraphQLSchema+Search.swift:36`, `GroupScopeCheck.session` (:18), `SnapshotsGraph.callSession` (SnapshotsGraph.swift:123) and `SnapshotsGraphContext.callSession` (SnapshotsGraphSchema.swift:175). → ^qgca6hc
  - `nil` means no session. Use: ComposedUnifiedSearch.swift:280; SnapshotsGraphCatalog.swift:177.
  - Enum: `CallSession { case none; case session(String) }`.
  - Resolve in `ComposedGraphQLEndpoint.init` and `SnapshotsGraph.serving(session:)`.
- [x] **N8.** `ComposedGraphQLGate.sessionGroups` (ComposedGraphQLGate.swift:21). → ^qgca6hc
  - `nil` means every group. Use: GroupScopeCheck.swift:48; ComposedUnifiedSearch.swift:280.
  - Enum: `GroupScope { case allGroups; case only(Set<String>) }`.
  - Resolve in UnifiedGraphQLSurface.swift:89.
- [x] **N9.** `UnifiedSearchRequest` (ComposedUnifiedSearch.swift:363-369). → ^qgca6hc
  - `nouns` `nil` = all nouns, `after` `nil` = the first rows, `folder` `nil` = no folder. Use: :418, :438.
  - Enums: `NounSelection { case all; case only([String]) }`, `PageStart { case first; case after(String) }`, `ClientFolder { case none; case folder(String) }`.
  - Resolve in `UnifiedSearchRequest.init(arguments:)` (:384).
- [x] **N10.** Package and schema plumbing: → ^qgca6hc
  - `PackageDocument.typenameAlias` (:82) → `TypenameRequest { case none; case alias(String) }`.
  - `GroupSelectionPlan.document` (GroupRunContext.swift:202) → `PackageSelection { case nothing; case document(PackageDocument) }`.
  - `ComposedGraphQLSDL` `queryRootField`/`mutationRootField` (:64, :67) → `RootField { case absent; case field(String) }`.
  - The search group result's `unknownKeys` (ComposedGraphQLSchema+Search.swift:69, `nil` = failed), `rowHits` (:108) and `UnifiedSearchSection.error` (UnifiedSearchHits.swift:101) → `GroupSearchOutcome { case failed(SectionError); case ran(unknownKeys:, page:, rowHits: RowHits) }`, with `RowHits { case notSupported; case hits([…]) }`.
- [x] **N11.** Discovery wiring: → ^qgca6hc
  - `RegistryBundle.discoverySearcher` (:87).
  - `RegistryBundle` `case configured(selection: SelectionConfig?)` (:26).
  - `SearchToolsTool` `case shared(holder:, limit: Int?)` (:93).
  - `SearchToolsTool.sample` (:110, `nil` = signatures only).
  - Enums: `DiscoveryMode { case off; case searching(MetadataSearcher) }`, `SampleMode { case signaturesOnly; case runnable(SampleSnippetConfig) }`, and a resolved `limit: Int`.
  - Resolve where `RegistryBundle` is built.
- [x] **N12.** Rendering, repair and failure values: → ^qgca6hc
  - `SnippetAnswer` `case result(_, notice: String?)` / `case failure(_, toolErrors: String?, …)` (Rendering/SnippetAnswer.swift:12, 17) → `Notice { case none; case text(String) }`.
  - `SnippetRepair` `case fails(line: Int?)` (:63), `InterpreterError.line` (Interpreter.swift:221) → `SourceLine { case unknown; case line(Int) }`.
  - The `ToolInvoker` failure `field` (:61) → `FailureSubject { case wholeArguments; case field(String) }`.
- [x] **N13.** `OutputLossRecord.readFailure` (Invocation/OutputLossRecord.swift:39). → ^qgca6hc
  - `nil` means every read was good. Use: Execute.swift:269.
  - Enum: `ReadHealth { case good; case failed(String) }`.
- [x] **N14.** `MultiToolBuilder.spawnObserver` (Surface/MultiToolBuilder.swift:229) and the captured `instrumentationContext` (Diagnostics/MultitoolTelemetry+Tracing.swift:133). → ^qgca6hc
  - Enums: `SpawnObservation { case none; case observe(SpawnObserver) }` and `CapturedInstrumentation { case none; case context(InstrumentationContext) }`.

### Sessions
- [x] **N15.** `SessionsToolContext` host services (SessionsToolContext.swift:18-40): `exporter`, `searcher`, `sharer`, `externalSessionHost`, `messageSource` and `reasoningEffortHost`. → ^1wkndwv
  - `nil` means the feature is unavailable.
  - Enum: `HostService<S> { case notProvided; case provided(S) }`.
  - Resolve in `SessionsToolContext.init` (:64).
- [x] **N16.** `SessionStartArguments` (SessionsToolChangeOperations.swift:89-102), which the work uses. → ^7f3yk1s
  - `agent` `nil` = the default agent, `folder` `nil` = the starter's folder, `tags` `nil` = none, `title` `nil` = none. `request(by:)` (:116) copies them unchanged into Extras `SessionStartRequest`.
  - Enums: `AgentChoice { case folderDefault; case agent(String) }`, `StartFolder { case starter; case path(URL) }`, `SessionTitle { case untitled; case titled(String) }`, and `tags: Set<String>`.
  - Resolve in `request(by:)`. The Extras type needs the same change. This goes with D1.
- [x] **N17.** `SessionChanges` (SessionsToolEditOperation.swift:136-148), `Tags.add`/`remove` (:82, :85) and `ChangedSession.reasoningEffort` (:166). → ^1wkndwv
  - `nil` means no change. Use: :201-228.
  - Enum: `FieldChange<T> { case keep; case set(T) }`, and the tags as sets that are never optional.
  - Resolve in `EditSession.call` and the `editSession` input.
- [x] **N18.** `SessionSearchArguments` (SessionSearchRequestReader.swift:21-43). → ^1wkndwv
  - `filter`, `limit`, `callerFolder`, `session` and `cursor`: `nil` = none, the default, none, every session, and the first page. Use: SessionQueryRequestReader.swift:178.
  - Enums: `SearchFilter`, a resolved `limit: Int`, `CallerFolder`, `SessionScope { case allVisible; case one(ULID) }`, and `PageStart`.
  - Resolve in `searchArguments()` and in the search op.
- [x] **N19.** `SessionQueryRequest` (SessionQuerySearcher.swift:96-125). → ^1wkndwv
  - `visible` `nil` = EVERY session, while an empty set = no session. Also `filter`, `preferredFolder`, `session` and `cursor`. Use: SessionQueryRequestReader.swift:187, 194.
  - Enum: `Visibility { case all; case only(Set<ULID>) }`, plus the enums of N18.
  - Resolve in `queryRequest(for:query:filter:)`.
- [x] **N20.** The match `field` of a session query result (SessionQuerySearcher.swift:293). → ^1wkndwv
  - `nil` means a match by meaning.
  - Enum: `MatchSource { case meaning; case field(String) }`.
- [x] **N21.** The external-session argument structs (SessionsToolExternalOperations.swift:39-117). → ^1wkndwv
  - `source`/`folder` `nil` = each, `automated` `nil` = false, `limit` `nil` = all, `callerFolder` `nil` = none, `fromTurn` `nil` = the first, `turns` `nil` = each, `name` `nil` = the default. Use: :861, :865.
  - Enums: `SourceFilter { case all; case source(String) }`, `FolderFilter { case all; case caller; case path(URL) }`, `Limit { case all; case most(Int) }`, `TurnStart { case first; case turn(Int) }`.
  - Resolve in the builders at SessionsGraphExternal.swift:64/86/126 and the ops (:267, :314, :399, :540). Extras `ExternalSessionQuery.folder`/`limit` need the same change.
- [x] **N22.** `TranscriptPageRequest` (SessionsToolReadOperation.swift:22-31). → ^1wkndwv
  - `offset` `nil` = 1, `entry` `nil` = none (an entry wins over the offset), `limit` `nil` = all. Use: :137-149.
  - Enum: `TranscriptStart { case first; case offset(Int); case entry(String) }`, plus `Limit`.
  - Resolve in the init (:264; SessionsGraphTranscript.swift:152).
- [x] **N23.** Transcript and page state: → ^1wkndwv
  - `nextMessage` (SessionsToolReadOperation.swift:88).
  - External `lastTurnOfSession`/`turnBefore` (SessionsToolExternalOperations.swift:155, 160).
  - `SessionsToolPageText.next` (:32).
  - `summary` (:145; SessionsToolReadOperation.swift:192).
  - Enums: `PageEnd { case more(next:); case end }` and `IndexEntry { case notIndexed; case indexed(ExternalSessionSummary) }`.
- [x] **N24.** `SessionsGraphMutations.toolOpString` (:123). → ^1wkndwv
  - `nil` means no tool op does this work.
  - Enum: `OpRules { case own; case sharedWith(String) }`.
- [x] **N25.** GraphQL inputs whose `nil` means the caller session, passed down unchanged: the share input `id` (SessionsGraphShare.swift:156, 173, 191; use :269), `SessionsGraphForkInput.id` (SessionsGraphTypes.swift:513), and `SendInput.fromSession` (:529; use SessionsGraphMutations.swift:509). → ^1wkndwv
  - Enum: `SessionTarget { case caller; case reference(ToolkitID) }`.
  - Resolve in the resolver.
- [x] **N26.** Session domain output (SessionsGraphTypes.swift:164-208, 248-252, 439-450; SessionsGraphMessagePages.swift:195; SessionsGraphExternal.swift:209, 321, 375): → ^1wkndwv
  - `pinnedAt`, `trashedAt`, `recap`/`recapAt`, `lastUsedAt`, `importedFrom`.
  - `parentID`, which means both "subagent of" and "fork of".
  - The message pair `sessionID`/`clientId`.
  - The receipt `messageId`/`reason`/`targetID`.
  - The page `target`, `folderIndexState` and `filePath`.
  - Enums: `PinState`, `TrashState`, `Recap { case none; case made(text:, at:) }`, `Lineage { case root; case subagentOf(ULID); case forkOf(ULID) }`, the existing `SessionMessageSender` for the sender pair, and `SendReceipt { case sent(id:, note:); case refused(reason:); case noTarget }`.
  - The schema conflict applies.
- [x] **N27.** `SessionSearchHit` (SessionSearchHit.swift:60-87). → ^1wkndwv
  - `entryID`/`messageNumber` `nil` = a session hit, or not known.
  - Fix: move them into `Kind`: `case session; case message(entryID:, number: MessageNumber)`, with `MessageNumber { case unknown; case number(Int) }`.
- [x] **N28.** Export `path` (SessionsToolExportOperation.swift:35). → ^1wkndwv
  - `nil` means the default file.
  - Enum: `ExportDestination { case defaultFile; case path(String) }`.

### Shell
- [x] **N29.** `CommandRecord` (Shell/ShellState.swift:67-92). → ^e407cpf
  - `exitCode` `nil` = still running (and `-1` = timed out). `completedAt`/`completedAtWall` duplicate `status`. `owner` `nil` = no session. `holdingRunToken` `nil` = none. `reportReadFailure`. Use: Execute.swift:646.
  - Fix: move the end facts into `CommandStatus { case running; case exited(code:, at:, wall:); case timedOut(at:, wall:) }`, and add `CommandOwner { case unowned; case session(String) }`, `RunHolder`, and `ReadHealth` (N13).
- [x] **N30.** `ShellRunner.Request.workingDirectory`/`timeout` (ShellRunner.swift:231, 238), passed through from `@Generable` (Execute.swift:355-369). → ^e407cpf
  - Use: ShellRunner.swift:694.
  - Enums: `WorkingDirectory { case runnerDefault; case path(String) }` and `TimeLimit { case unlimited; case after(Duration) }`.
  - Resolve in `Execute.call` (:364).
- [x] **N31.** Runner fields: → ^e407cpf
  - `defaultWorkingDirectory` (:172, `nil` = the current directory of the process; use :567).
  - `outputChunkStream`/`callerOutputChunkStream` (:133, :150).
  - The `sessionID` closure (:183; ShellCapability.swift:147).
  - Enums: `DefaultDirectory { case processCurrent; case path(String) }` and `OutputTee { case none; case stream(ShellOutputChunkStream) }`.
  - Resolve in `ShellCapability`.
- [x] **N32.** Shell results and output: → ^e407cpf
  - `sessionID`/`incompleteOutput`/`unreadCommands`/`note` (GrepHistory.swift:85, 110, 114; GetLines.swift:79, 95, 100).
  - `ShellCommandOutput.loss` (:254) and the state `handles`/`failure` (:512, :518).
  - `outputLoss` (OutputChunkStream.swift:225, 280; use Execute.swift:652).
  - Enums: `OutputCompleteness { case complete; case lost(ShellOutputLoss) }` and `OutputFiles { case open(Handles); case ended; case failed(Failure) }`.
- [x] **N33.** The shell store page `after: PageCursor?` (ShellState.swift:869). → ^e407cpf
  - Enum: `PageStart`.

### Files
- [x] **N34.** `EditEngine` request `occurrence` + `replaceAll` (EditEngine.swift:94, 134; use :500). → ^c49qs44
  - Enum: `OccurrenceSelector { case unique; case all; case nth(Int) }`.
  - Resolve in `Edit.call` and the `editFile` mutation.
- [x] **N35.** `PathGuard.workspaceRoot` (PathGuard.swift:97; use :337). → ^c49qs44
  - `nil` means no confinement.
  - Enum: `Confinement { case unconfined; case roots(primary: URL, additional: Set<URL>) }`.
  - Resolve in `PathGuard.init` (:140).
- [x] **N36.** Tree, walk and cursor state: → ^c49qs44
  - `FilesGraphLevels.git` (:62).
  - `FilesGraphTree` `pathInSession`/`sessionInRoot`/`sessionNames` (:74-89).
  - `FileWalker.listedWalkRoot` (:111).
  - `GlobPageHeap.cursorPlace` (:54).
  - `FilesTreeWalk` `cursor`/`cursorItem` (:67, :228, :234).
  - Enums: `RootRepository { case none; case git(…) }`, `RootRelation { case disjoint; case rootInSession(String); case sessionInRoot(String, names:) }`, `WalkSource { case plain; case gitListed(root:) }`, and `PageStart`.
- [x] **N37.** Engine outcomes written as "`nil` for the other case": → ^c49qs44
  - Grep `matches`/`files` (GrepEngine.swift:116, 120; Grep.swift:157, 161; use Grep.swift:249) → `GrepItems { case content([GrepLine]); case files([String]); case count }`.
  - Catalog hit `line`/`text`/`isMatch` (FilesGraphCatalog.swift:44-51) → `Hit { case name(path); case line(path, line, text, isMatch) }`.
  - `EditOutcomeProjection` (:157-165).
  - `FileChangeSet` `destinationPath`/`oldContent`/`newContent` (:81-87) → `FileChange { case add(new); case modify(old, new); case delete(old); case move(to, …) }`.
  - The outcome and plan fields of `PatchEngine` (:90-135, 305-323, 378), and Patch `movedTo`/`bytesWritten`/`hash` (Patch.swift:108-118).
  - The edit result `bytesWritten`/`encoding`/`lineEndings`/`hash`/`skipped`/`note` (Edit.swift:140-159) → `Commit { case none; case committed(…) }`.
  - `AtomicWriter.permissionBits` (:93).
  - `FileTransaction` `case made(URL, FileIdentity?)`/`case replaced(…, FileIdentity?)` (:36, :40).
  - `PatchParser` `case updateFile(movePath: String?)` (:111) → `UpdateTarget { case inPlace; case moveTo(String) }`.
  - Trash `trashPath`/`filesTrashed` (FilesToolOperations.swift:487, 491).

### Snapshots
- [x] **N38.** Snapshot output `trigger`/`toolCallId`/`files`/`at`/`owner` (SnapshotsGraphSchema.swift:66-83; use :123). → ^da255mt
  - `nil` means the baseline.
  - Enum: `SnapshotOrigin { case baseline; case taken(trigger:, toolCall:, files:, at:, owner:) }`.
  - The schema conflict applies.
- [x] **N39.** `TakeSnapshot`/`RollbackSnapshot` `checkpoint` + `correction` (TakeSnapshot.swift:24, 32; RollbackSnapshot.swift:33, 42; SnapshotsVerbResult.swift:23; use SnapshotsContext.swift:49), and `label` (SnapshotsToolTakeOperation.swift:33; SnapshotsGraphCatalog.swift:90). → ^da255mt
  - Enums: `SnapshotOutcome { case made(SnapshotRecord); case refused(String) }` and `Label { case none; case text(String) }`.
- [x] **N40.** The snapshot argument `sessionId` has one `nil` with two meanings. → ^yn7gers
  - It means the caller session in SnapshotsGraphCatalog.swift:66 and every session in SnapshotsGraphChanges.swift:274, where the code still falls back to the call session first (:286).
  - Enum: `SnapshotScope { case caller; case allSessions; case session(String) }`.
  - Resolve in the resolver.

### Git
- [x] **N41.** HEAD state: → ^da255mt
  - `GitRepositoryState.Head` `branch`/`commit` (GitRepositoryState.swift:38, 41).
  - `GitStatusReader.branch` (:71), where `nil` means detached, unborn, OR unreadable.
  - `Branches` `current`/`main` (Branches.swift:52, 56, 101; use Changes.swift:364 `branch ?? ""`).
  - Enums: `HeadState { case unborn; case detached(commit:); case onBranch(name:, commit:); case unreadable }` and `MainBranch { case none; case named(String) }`.
- [x] **N42.** `GitRepositoryState` file `size`/`modified` (:53, :57). → ^da255mt
  - Enum: `DiskPresence { case absent; case present(size:, modified:) }`.
- [x] **N43.** `GitGraphChanges` `location`/`state` (:94, :104; use :273, :373). → ^da255mt
  - `state` `nil` means not read yet OR the read failed.
  - Enums: `WatchTarget { case noRepository; case repository(GitRepositoryLocation) }` and `ReadState { case notRead; case failed; case read(GitRepositoryState) }`.
- [x] **N44.** Git line and stat data: → ^da255mt
  - Blame `sha`/`author`/`date` (Blame.swift:114-123) → `BlameOrigin { case uncommitted; case commit(sha:, author:, date:) }`.
  - Commit file `additions`/`deletions` (Commit.swift:103, 108; LibGit2CommitDetail.swift:69, 73) → `LineStats { case binary; case text(additions:, deletions:) }`.
  - `LibGit2MergeTarget.distance` (:94, :215) → `Distance { case uncountable; case commits(Int) }`.
  - `LibGit2Log.total` (:65).
  - `Changes` `parentBranch`/`range`/`parent` (Changes.swift:93, 123, 140).
- [x] **N45.** Git runtime specs: → ^da255mt
  - `DiffFileSpec.ref` (Diff.swift:236) → `FileSide { case workTree; case ref(String) }`.
  - LibGit2 log `path`/`message` (LibGit2Log.swift:150, 154) → `Filter { case all; case matching(String) }`.
  - Semantic `beforeContent`/`afterContent`/`isStructuralChange`/`commitSHA`/`author` (SemanticChange.swift:56-76; SemanticFileChange.swift:46-52; SemanticDiffer.swift:124-127; EntityMatcher.swift:153-189) → `EntityChange { case added(after); case deleted(before); case modified(before, after, structural:) }` and `Attribution { case none; case commit(sha:, author:) }`.

### MCP
- [x] **N46.** `MCPServerUpdate` (MCPServerRegistry.swift:36-64; use :455). → ^gnyvazp
  - `nil` means keep the field.
  - Enum: `FieldChange<T> { case keep; case set(T) }`.
  - Resolve in the op and mutation inputs. This goes with D4.
- [x] **N47.** `MCPServer` runtime state: → ^c5tny9z
  - `callTimeout` (MCPServer.swift:180; use MCPServer+Call.swift:504) → `TimeLimit`.
  - `identity` (:217) → `ConnectionHistory { case neverConnected; case connected(ServerIdentity) }`.
  - `currentClient` (:131) and `transportFactory` (:269).
  - The attempt `transport`/`client`/`failure` (MCPServer+ClientLifecycle.swift:95, 99; MCPServer+Connection.swift:694, 698) → `AttemptPhase`.
  - `DropObservingTransport` `requestID`/`refusal` (:184, :188).
  - `StdioServerProcess` `pid` (:908) → `ProcessSlot`, and `ledger` (:965) → `HostService`.
  - `MCPSessionConnections.transports` (:109) → `HostService`.
- [x] **N48.** MCP output records: → ^c5tny9z
  - The state `reason` (MCPServersGraphTypes.swift:50) → `ServerState … case fault(reason:)`.
  - `command`/`url` (:77, :86) → `Transport { case stdio(command:); case http(url:) }`.
  - `trashID`/`trashedAt` (:101, :104) and `MCPServersPages.trash` (:121; use MCPServersPages.swift:148) → `Liveness { case live; case trashed(id:, at:) }`.
  - The schema conflict applies.
- [x] **N49.** Trash selections carried into the work: → ^c5tny9z
  - MCP restore `trashID` (`nil` = newest) and empty-trash `ids` (`nil` = all) (MCPServersGraphTypes.swift:411, 417; use MCPServerRegistry.swift:716).
  - Sessions empty-trash `ids` (SessionsGraphTrash.swift:35, use :109; SessionsToolTrashOperations.swift:90).
  - Enums: `TrashSelection { case all; case ids([ToolkitID]) }` and `RestorePick { case newest; case record(ToolkitID) }`.
- [x] **N50.** JSON Schema mirrors: `SchemaConverter` `case numericRange(minimum: Decimal?, maximum: Decimal?)` and `case count(minimum: Int?, maximum: Int?)` (:122, :137), and `BoundParameter.maximum` (Files/BoundParameter.swift:31). → ^c5tny9z
  - `nil` means unbounded.
  - Enum: `Bound<T> { case unbounded; case at(T) }`.
  - Conflict: JSON Schema.

### Web and Ask
- [x] **N51.** `WebSearchQuery` (Web/Providers/SearchProviderAdapter.swift:88-94): `count`, `freshness`, `site`, and the provider's `maximumCount` (:245). → ^c5tny9z
  - Use: BraveAPIProvider.swift:123; SearchProviderSupport.swift:313.
  - Enums: `ResultCount { case providerDefault; case exactly(Int) }`, `Freshness { case any; case within(SearchFreshness) }`, `SiteFilter { case allHosts; case host(String) }`.
  - Resolve in `Search.call` and the search op.
- [x] **N52.** Fetch `PageRequest.maxCharacters` (Fetch.swift:344). → ^c5tny9z
  - `nil` means the whole text.
  - Enum: `CharacterLimit { case whole; case most(Int) }`.
  - Resolve in `Fetch.call`.
- [x] **N53.** `stoppedAtByteLimit` (WebFetcher.swift:56, 296, 341; WebPageReader.swift:87; use Fetch.swift:326). → ^c5tny9z
  - Enum: `BodyCompleteness { case whole; case stoppedAt(bytes:) }`.
  - The result `notes` (Search.swift:84; Fetch.swift:126; WebToolSearchOperation.swift:35) become arrays that are never optional.
- [x] **N54.** `WebSearchChainError` `case keyNotSet(variable: String?)` (WebSearchChain.swift:474). → ^c5tny9z
  - Enum: `KeySource { case unnamed; case variable(String) }`.
- [x] **N55.** Ask `requestedSchema` (AskToolFormOperation.swift:67; use :90). → ^c5tny9z
  - Enum: `AnswerForm { case free; case form(schemaJSON: String) }`.

### Patterns that recur across many types
- [x] **N56.** The `correction: String?` result shape, in 21+ types: Snapshots Take/Rollback; Web Fetch, Search, WebToolSearchOperation; MCPServersGraphTypes.swift:476; Files Grep, MakeDirectory, RemoveDirectory, Write, Patch, Read, FilesToolText:246, Glob, Delete, FilesToolOperations:172/494, List, Edit; Environment Variables, Now; Git Blame, Log, Diff, Commit, Branches, Changes. Also Patch.swift:76/82, Commit.swift:165 and the `CorrectiveEncodable` projections (:45, :48). → ^2bz3at7
  - `nil` means success, and the success fields are filled with placeholder values when there is a correction.
  - Enum: `VerbOutcome<Success> { case success(Success); case corrective(String) }`, encoded through `CorrectiveEncodable`.
  - Conflict: `@Generable` compatibility.
- [x] **N57.** Paging results, 39 fields: `nextCursor`/`nextOffset`/`nextStartLine` (`nil` = the last page) and `total` (`nil` = not counted). For example GlobEngine.swift:43; FilesGraphCatalog.swift:27/34/78/85; GitGraphPage.swift:30/35; Blame.swift:162; Log.swift:173/181; MCPServersPages.swift:17/25; SessionsGraphSearch.swift:226/242; SessionsGraphTranscript.swift:114/121; UnifiedSearchHits.swift:95/98; SessionsGraphExternal.swift:314/326 (always `nil`); SessionQuerySearcher.swift:192/210. → ^2bz3at7
  - Enums: `NextPage { case end; case cursor(String) }` and `Total { case uncounted; case count(Int) }`.
  - The schema conflict applies.
- [x] **N58.** Raw input passed straight into the work, about 90 fields: → ^2bz3at7
  - `GrepEngine.run` resolves `type`/`glob`/`outputMode` inside the engine (GrepEngine.swift:359-390).
  - The git args `ref` (`nil` = HEAD), `path`, `limit` and `startLine` are read with `??` in the verb bodies (Blame.swift:363; Log.swift:267; Commit.swift:211).
  - The files GraphQL `path` (`nil` = the session folder) and `respectGitIgnore` (`nil` = yes) (FilesGraphSearch.swift:21-62; FilesGraphCatalog.swift:104-116; FilesGraphMutations.swift:59-116).
  - Environment `timeZone` (Now.swift:37; EnvironmentGraphSchema.swift:21).
  - Fix: Each verb builds a `Resolved…` struct at its top, with an enum for each meaning, as `Glob.swift:119 private struct Resolved` already does.

### Function parameters and returns whose `nil` has a meaning (not stored; fix with the type they feed)
- `SessionsToolContext.send(… sourceSession: ULID? = nil)`.
- `SessionsToolInput.sessionID`/`folder`/`agentID`/`nonBlank`/`pageSize` return `nil` for "not given".
- `SessionsGraphMutations.refusalKind(of:)` returns `nil` for NOT_FOUND.
- `SessionsToolContext.callerSession(of:)` returns `nil` for a client.
- `GrepEngine.run(… outputMode: = nil)`.
- `ShellState.startCommand(owner: = nil, holdingRunToken: = nil)`.
- `MultiTool.invokeAsync(journalOp: = nil)`.
- `isInSession`/`scopedGroups(session:sessionGroups:)`.
- The `SnapshotsContext.hostSession` and `ShellRunner.sessionID` closures.
- `PathGuard.init(workspaceRoot: = nil)`.
- `SessionsToolContext.init`, where every service defaults to `nil`.
- From other packages, filled by Multitool: Extras `SessionStartRequest` (`agentID`, `workingDirectory`, `title`, `requestedByClient`), Extras `ExternalSessionQuery` (`folder`, `limit`), and the `HookSession.current`/`ToolContext.current` task-locals.