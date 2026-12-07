---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m978286j571m5q6qab65z433
  text: |-
    ### implement — changed
    - evidence: 3003d416 on the branch first-sentences. The head e7489900 has main eaccf579, Extras 413f458 and swift-sdk 0286fc26. swift test: 3865 tests in 323 suites passed.
    - Read-only: list, show, read and search of sessions, list, count and read of external sessions, list and show of mcp servers. No other operation has the mark.
    - The golden operation-tool-first-sentences.txt has the sentence of each of the 25 other operations.
    - next: review
  timestamp: 2026-12-07T03:16:55.122662+00:00
- actor: claude-code
  id: 01m978dnzjkj3qnz86wzxagm54
  text: |-
    ### review — findings (3003d416, the part by hand)
    - evidence: 5 findings in the section of 2026-12-06 21:25: SessionsToolChangeOperations.swift:278 with :302 and SessionsToolEditOperation.swift:24, SessionsToolShareOperations.swift:137, SessionsToolChangeOperations.swift:330, SessionsToolForkOperation.swift:28, SessionsToolChangeOperations.swift:143. The five rule scripts gave no result on the 23 changed Swift files of the two commits.
    - verified, the read-only marks: the 9 marked operations were followed into Router and ACPAgent of origin/main. They change only caches: the index of the external sessions can start a find, and the directory keeps the ledger of an inbox in memory. No message becomes read, and no server process starts. One note: Router writes the default title of a recorded root session with no title to its index.md at the first read, for each client. It is the same for each later read, so it counts as a cache. No unmarked operation only reads.
    - verified, the other sentences: the five of mcpServers, read inbox, send, reply, add, untag, rename, pin, unpin, export, share, update share, continue and rebuild agree with the code. A remove of an MCP server also deletes its Keychain items, so "with no undo" is true.
    - verified, the ends of the sentences: no sentence of the golden ends at an abbreviation or a name.
    - verified, the tests by a read: a new operation with no mark fails the golden, also when it has a description, and with no description it also fails the mark check. A false mark fails the exact list of the read-only operations for each verb, also for verbs that the write verbs of Extras do not have, for example send, share and fork.
    - verified, "a folder" in the tool description: a path with no at sign reads as a short id and is refused, so a folder is no target.
    - a fault of TestudoApp, not of this card: `CloudKitShareCloud.saveShare` always sets `publicPermission = .readOnly` and does not read `anyoneWithLink`. So a share with `anyoneWithLink` false is open to anyone with the link. The text of this package is correct for the contract of `SessionSharer`.
    - safe to push: yes. The public API did not change, and no sibling uses a changed symbol.
    - not checked: the engine part. No build and no test ran.
    - next: correct the 5 findings before step 3 of Extras, then run the engine review.
  timestamp: 2026-12-07T03:23:09.682377+00:00
- actor: claude-code
  id: 01m978h0xbhnmh2vfstz0xamha
  text: |-
    ### review — findings (a correction of the step record before this one)
    - evidence: the section of 2026-12-06 21:25 has 6 findings, and not 5. The sixth is MCPServersToolOperations.swift:184, `edit mcp server`.
    - the step record before this one says that the five sentences of mcpServers agree with the code. That is wrong for `edit mcp server`. The other four agree.
    - safe to push: yes, with no change.
    - next: correct the 6 findings before step 3 of Extras, then run the engine review.
  timestamp: 2026-12-07T03:24:59.179165+00:00
- actor: claude-code
  id: 01m978hk2na1cv3s284ryfxq98
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 9 read-only marks and 25 first sentences
    - test: green — swift test on fd36f182, 3874 tests in 324 suites
    - commit: 3003d416, on main in fd36f182
    - review: findings by hand — 6 open items, all in the first sentences of write operations
    - next: the branch first-sentences-2, before step 3 of Extras. The engine part is open.
  timestamp: 2026-12-07T03:25:17.781666+00:00
position_column: review
position_ordinal: '9680'
title: A model reads the worst effect of each operation that changes something
---
## Why
In a fused tool, a model reads only the name of an operation, and not its description. For `reset marketplaces` nothing says that other marketplaces go away. Extras adds one line for each write operation to the text of `op` (its step 3). For this, each operation needs a mark and a first sentence that is true alone.

## Work, with Extras 413f458 or later, for `sessions` and `mcpServers`
- [x] Mark each operation that only reads with `isReadOnly: true`. It is `true` only when a call changes nothing that the user, another session or a later call can see. A cache and a log are not a change. `read inbox` is not read-only. When it is not sure, give no mark. No mark means that the operation changes something.
- [x] The first sentence of each other operation names its worst effect, is true alone, and is short, because it is in each prompt. It ends at the first full stop, exclamation mark or question mark with a space or a new line after it. Thus an abbreviation such as e.g. ends it. Look at `rebuild external session index` first.
- [x] A test over `tool.operationDescriptors`: `OperationMarkCheck.operationsWithNoFirstSentence(in:)` is empty, and `OperationMarkCheck.readOnlyOperationsWithWriteVerb(in:)` is equal to a list in the test with a reason for each entry.
- [x] A golden of the op string and `OperationDescriptor.firstSentence` of each operation with no mark.
- [x] The text of `id` of `fork session` tells the cut for the own session of the caller.
- [x] Send the coordinator the id, the list of the read-only operations, and the sentences, old and new.

## Later, not in this card
- After step 3 of Extras: the root description of the schema goes away by default, so the goldens change one time. Then the direct mode of `runCode` gets the same line for each verb that changes something.

## Acceptance
- [x] One full run is green, and each sentence was compared with the code of its operation: what the user can lose, what stops, and if it can be undone.

## Review Findings (2026-12-06 21:25)

Part by hand, range 3003d416~1..3003d416. The lines are those of e7489900. The engine part is open. This is iteration 1 of this card.

- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolChangeOperations.swift:278`, `:302` and `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolEditOperation.swift:24` (card, Work: the first sentence names the worst effect) — The sentences of `remove session`, `archive session` and `edit session` say that the archive stops the turn. It stops more. Evidence: `RouterSessionDirectory.archiveLive(_:by:)` calls `session.cancelAll()` and then `session.close()`. `performCancelAll()` of Router starts a sweep that cancels each background run and rejects each open question, and an unarchive does not start them again. The text of main has the same gap. Failure: a session is idle, and its test run works in the background. A model reads "delete nothing: stop its turn", sees that no turn runs, and archives the session. The test run stops, and its result is lost. Correction: "Archive a session: stop all its work, also its background runs, and hide it from the lists until `unarchive session`." For `edit session`: "archived true stops all its work and hides it".
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolShareOperations.swift:137` (card, Acceptance: "if it can be undone") — The sentence of `stop sharing` does not tell that the stop is final. Evidence: the host deletes the zone of the share (`CloudShareStore.stop` of TestudoApp), and a later share makes a new zone with a new ULID, so it has a new link. Failure: a model stops a share and shares the session again, for example to change `thoughts`. Each person who has the old link loses the session, and nothing can bring the link back. Correction: "Stop the share of a session with no undo: its link opens nothing, and a new share has a new link."
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolChangeOperations.swift:330` (card, Work: the first sentence names the worst effect) — The sentence of `unarchive session` tells only what does not start, and not what can start. Evidence: `unarchiveLive(_:by:)` of Router calls `scanInbox(of:)`, which delivers the messages that waited while the session was archived. For a recorded session, the next open delivers them. Failure: the user opens an archived session in the app, and three messages wait in its inbox. A model unarchives it only to show it in the lists. The messages start a turn, which can change files. Correction: "Show an archived session again in the lists, after which the messages that wait can start a turn." The second sentence can tell that the stopped turn does not start again.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolForkOperation.swift:28` (card, Work: the first sentence names the worst effect) — The sentence of `fork session` does not tell that a fork with a `message` starts work at once and can change files in the folder of the source. The sentence of `add session` tells it for the same effect. Evidence: `ForkSession.execute` gives `message` as the first prompt, and the document of `SessionDirectory.fork(_:)` says that a first prompt starts the first turn and that the fork works in the folder of its source. The sentence is also not clear: in "a copy of the history of a session, which does not change, to work alone", a model cannot tell which session works alone. Failure: a model selects `fork session` for a second way, with a message, and continues its own turn. The two sessions change the same files at the same time. Correction: "Copy the history of a session to a new session in the same folder, which starts work at once when you give a message and can change files."
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolChangeOperations.swift:143` (card, Work: "is true alone") — "so that a message to one of these tags reaches it" is false for a session that is not live. Evidence: the document of `SessionAddress.tag` says "Each live session that has the tag, but not the sender", and `tag session` also accepts a recorded session and the full id of an archived session. Failure: a model tags a recorded session, sends a message to the tag, and thinks that the session got it. Correction: "so that a message to one of these tags can reach it".
- [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersToolOperations.swift:184` (card, Acceptance: "what the user can lose" and "if it can be undone") — The sentence of `edit mcp server` names the secrets only for `env`. For a change between command and url it says only "removes the old settings", and it does not tell that there is no undo. Evidence: `MCPServerUpdate.applied(to:)` uses `headers ?? [:]` or `env ?? [:]` for the new transport, so the references of the old secrets go away. `SettingsMCPServerStorage.saveServers` of ACPAgent then deletes each Keychain item that no server uses. Failure: a server has a url and a secret header. A model gives it a command as a test, and then gives the url again. The token of the header is deleted, and the user must get a new one. Correction: "Change the given fields of one MCP server, where a given env replaces the whole old env, and a change between command and url removes the old settings, each with its secrets and with no undo."