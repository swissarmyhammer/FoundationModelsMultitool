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
- actor: wballard
  id: 01m988cgkygye9m7j1cwe5zgt8
  text: |-
    Iteration 2 on branch first-sentences-2 (from fd36f182, commit 93e78591). Each of the 6 findings of 2026-12-06 21:25 is done:
    - archive session, remove session, edit session: "stop all its work, also its background runs". The answer of the archive, the mutation texts, the skill and the guide say the same.
    - stop sharing: "with no undo: its link opens nothing, and a new share has a new link" (tool, endpoint, skill).
    - unarchive session: "after which the messages that wait can start a turn", and the stopped work does not start again (tool, answer, endpoint).
    - fork session: "Copy the history of a session to a new session in the same folder, which starts work at once when you give a message and can change files." (tool, endpoint, skill).
    - tag session: "can reach it".
    - edit mcp server: the text of the correction of the finding.
  timestamp: 2026-12-07T12:41:45.854756+00:00
- actor: wballard
  id: 01m988ks7wmyh6yt888ts688dz
  text: |-
    ### implement — changed
    - evidence: first-sentences-2 8587145c (merge of origin/main 498be0c5); swift test: 3874 tests in 324 suites passed, with Extras ef3ec29
    - next: review
  timestamp: 2026-12-07T12:45:44.060027+00:00
- actor: claude-code
  id: 01m9890wthcgbes21vzwe6njqt
  text: |-
    ### review — findings (93e78591 on first-sentences-2 8587145c, the part by hand)
    - evidence: 1 finding in the section of 2026-12-07 06:52: SessionsToolForkOperation.swift:29, with SessionsToolChangeOperations.swift:332 and SessionsGraphMutations.swift:1185. It has the same cause as the fourth finding of iteration 1. The five rule scripts gave no result on the 14 changed Swift files.
    - earlier findings of 2026-12-06 21:25: the six are corrected with the text of each correction. Their boxes stay checked.
    - verified in Router origin/main 23a58815: archiveLive calls cancelAll, and performCancelAll starts the sweep of the background runs. unarchiveLive calls scanInbox. A recorded session gets its waiting files at the next open. A fork with a message puts it in the mail queue of the fork.
    - verified in TestudoApp origin/main 37d2e8b6: CloudShareStore.stop deletes the zone, and share makes a new zone with a new ULID.
    - verified in ACPAgent origin/main 1310adb9: saveServers deletes each Keychain item that no server uses, so "each with its secrets and with no undo" is true for a given env and for a change between command and url.
    - the merge 8587145c keeps the three-step line and the RESYNC_REQUIRED line of main, and loses no line of the branch.
    - siblings: no test or golden of a sibling reads a changed text. The public API did not change.
    - safe to push: yes.
    - not checked: the engine part. No build and no test ran.
    - next: correct the finding, then run the engine review.
  timestamp: 2026-12-07T12:52:53.713734+00:00
- actor: wballard
  id: 01m989bram3bnzyafn8ebbkdx2
  text: |-
    Iteration 3 (commit e60f8708): fork session says that a fork of a session that is not live opens the source, and the messages that wait in its inbox can then start a turn there (tool, endpoint, skill). unarchive session says that a session that is not live stays recorded until a client or a fork opens it, and then the messages that wait can start a turn (tool, endpoint).
    ### implement — changed
    - evidence: first-sentences-2 e60f8708; swift test --filter of the session, share, text, golden and guide suites: 285 tests in 18 suites passed; the full run is with the coordinator
    - next: review
  timestamp: 2026-12-07T12:58:49.556838+00:00
- actor: claude-code
  id: 01m989qss3p20pkeybgk27k4sz
  text: |-
    ### review — findings (engine part of 3003d416: 0 engine findings)
    - range: `review sha 6cfe1ca5..498be0c5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 3 findings confirmed, 4 refuted. None is on this card.
    - 3003d416: 0 engine findings on the Swift files.
    - not read by the engine, because no validator matches: the goldens `operation-tool-first-sentences.txt` and `operation-tool-shared-parameters.txt`, and the sessions `SKILL.md`.
    - The card stays in review: it has 1 open box (`SessionsToolForkOperation.swift:29`, the section of 2026-12-07 06:52, by hand), and the branch first-sentences-2 has newer commits for this card (93e78591 and e60f8708, 2026-12-07).
    - next: correct the open finding, and do the engine part of the commits of first-sentences-2 when they are on main.

    step: review
    outcome: findings
    evidence: 0 engine findings on this card, 1 open box by hand; 42 tasks attempted, 0 failed, 0 skipped
    task: ^qjhcx8k
  timestamp: 2026-12-07T13:05:24.259887+00:00
- actor: claude-code
  id: 01m98fk7mfwx09hddss8keh7bt
  text: |-
    ### review — findings (engine part of 93e78591 and e60f8708)
    - range: `review sha 498be0c5..3d3ce35d`, all validators, run one time
    - tasks: 56 attempted, 0 failed, 0 skipped. Full range: 3 findings, 3 confirmed, 16 refuted.
    - findings of this card in this run: 0. No new section is added.
    - open box before this run: 1, `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolForkOperation.swift:29` in the section of 2026-12-07 06:52. This run does not change a box. Thus the card does not go to done.
    - not read by the engine: the golden `operation-tool-first-sentences.txt`, `sessions.graphql`, `SKILL.md` of the sessions and `docs/GUIDE.md` (no validator matches).
    - next: the implementer examines the open box and marks it. The card stays in review.

    step: review
    outcome: findings
    evidence: 0 new findings; 1 open box — Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolForkOperation.swift:29
    task: ^qjhcx8k
  timestamp: 2026-12-07T14:47:46.063919+00:00
- actor: claude-code
  id: 01m98pc7hah4t4c798ds4jjzfk
  text: |-
    ### review — by hand
    - evidence: e60f8708, which is on origin/main b0b3384d. Files read on origin/main: `SessionsToolForkOperation.swift`, `SessionsToolText+Parameters.swift`, `SessionsGraphMutations.swift`, `Resources/skills/sessions/SKILL.md`, `Goldens/sessions.graphql`, `Goldens/operation-tool-first-sentences.txt`. No build and no test ran.
    - verdict, `SessionsToolForkOperation.swift:29`: NOT CORRECTED.
      - Done: the false sentence "The source does not change." is gone. The SECOND sentence of `fork session` now tells that a fork of a session that is not live opens the source, and that the messages that wait in its inbox can then start a turn of the source. The tool, the endpoint (`SessionsGraphMutations.swift:1016`) and the skill say this. The unarchive text names the fork (`SessionsToolText+Parameters.swift:53`, the `archived` field of `edit session` on main now, and `SessionsGraphMutations.swift:979`).
      - Not done: the correction tells to put this in the FIRST sentence. The first sentence did not change: "Copy the history of a session to a new session in the same folder, which starts work at once when you give a message and can change files." (`operation-tool-first-sentences.txt:28`). e60f8708 does not change this golden. The model reads only the first sentence in the text of `op` (card, Why). Thus the failure of the finding stays: a model forks the recorded session B with no message, and it does not expect that B starts a turn.
    - test: no test proves the change. e60f8708 changes no test. Only the golden `sessions.graphql` follows the new endpoint text. The first-sentence golden has no change, so it does not hold the effect on the source.
    - other places: the two other "The source does not change." on main (`SessionsGraphExternal.swift:905`, `SKILL.md:240`) are for `continue external session`. Its source is a file of another agent, so the sentence is true there.
    - rules: no limit, no time, no new declaration, no forEach in e60f8708.
    - new findings: none.
    - next: put the effect on the source in the first sentence of `fork session`, and make the golden `operation-tool-first-sentences.txt` again. The box stays open.
  timestamp: 2026-12-07T16:46:16.618718+00:00
- actor: claude-code
  id: 01m98xcfp54hy1ehzyrmg4fat4
  text: |-
    ### review — clean, done
    - SessionsToolForkOperation.swift:29: the review by hand of e60f8708 found it not corrected (the effect on a recorded source was only in the second sentence). Corrected by cb801b60 (on main): the first sentence names that a source that is not live opens and that its waiting messages can then start a turn; the golden operation-tool-first-sentences.txt holds it. The box is ticked.
    - Engine `review sha 6c541dcc..cb801b60`: 1 finding (SessionsGraphMutations.swift:700, a `default:` with a trap over SessionDirectoryError), corrected by a027151e (each case is named). Engine `8fce391e..a027151e`: its findings are corrected by 89ce96b2. All on main 89ce96b2. No box is open.
  timestamp: 2026-12-07T18:48:44.997933+00:00
position_column: done
position_ordinal: ffffffffcb80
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

- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolChangeOperations.swift:278`, `:302` and `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolEditOperation.swift:24` (card, Work: the first sentence names the worst effect) — The sentences of `remove session`, `archive session` and `edit session` say that the archive stops the turn. It stops more. Evidence: `RouterSessionDirectory.archiveLive(_:by:)` calls `session.cancelAll()` and then `session.close()`. `performCancelAll()` of Router starts a sweep that cancels each background run and rejects each open question, and an unarchive does not start them again. The text of main has the same gap. Failure: a session is idle, and its test run works in the background. A model reads "delete nothing: stop its turn", sees that no turn runs, and archives the session. The test run stops, and its result is lost. Correction: "Archive a session: stop all its work, also its background runs, and hide it from the lists until `unarchive session`." For `edit session`: "archived true stops all its work and hides it".
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolShareOperations.swift:137` (card, Acceptance: "if it can be undone") — The sentence of `stop sharing` does not tell that the stop is final. Evidence: the host deletes the zone of the share (`CloudShareStore.stop` of TestudoApp), and a later share makes a new zone with a new ULID, so it has a new link. Failure: a model stops a share and shares the session again, for example to change `thoughts`. Each person who has the old link loses the session, and nothing can bring the link back. Correction: "Stop the share of a session with no undo: its link opens nothing, and a new share has a new link."
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolChangeOperations.swift:330` (card, Work: the first sentence names the worst effect) — The sentence of `unarchive session` tells only what does not start, and not what can start. Evidence: `unarchiveLive(_:by:)` of Router calls `scanInbox(of:)`, which delivers the messages that waited while the session was archived. For a recorded session, the next open delivers them. Failure: the user opens an archived session in the app, and three messages wait in its inbox. A model unarchives it only to show it in the lists. The messages start a turn, which can change files. Correction: "Show an archived session again in the lists, after which the messages that wait can start a turn." The second sentence can tell that the stopped turn does not start again.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolForkOperation.swift:28` (card, Work: the first sentence names the worst effect) — The sentence of `fork session` does not tell that a fork with a `message` starts work at once and can change files in the folder of the source. The sentence of `add session` tells it for the same effect. Evidence: `ForkSession.execute` gives `message` as the first prompt, and the document of `SessionDirectory.fork(_:)` says that a first prompt starts the first turn and that the fork works in the folder of its source. The sentence is also not clear: in "a copy of the history of a session, which does not change, to work alone", a model cannot tell which session works alone. Failure: a model selects `fork session` for a second way, with a message, and continues its own turn. The two sessions change the same files at the same time. Correction: "Copy the history of a session to a new session in the same folder, which starts work at once when you give a message and can change files."
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolChangeOperations.swift:143` (card, Work: "is true alone") — "so that a message to one of these tags reaches it" is false for a session that is not live. Evidence: the document of `SessionAddress.tag` says "Each live session that has the tag, but not the sender", and `tag session` also accepts a recorded session and the full id of an archived session. Failure: a model tags a recorded session, sends a message to the tag, and thinks that the session got it. Correction: "so that a message to one of these tags can reach it".
- [x] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersToolOperations.swift:184` (card, Acceptance: "what the user can lose" and "if it can be undone") — The sentence of `edit mcp server` names the secrets only for `env`. For a change between command and url it says only "removes the old settings", and it does not tell that there is no undo. Evidence: `MCPServerUpdate.applied(to:)` uses `headers ?? [:]` or `env ?? [:]` for the new transport, so the references of the old secrets go away. `SettingsMCPServerStorage.saveServers` of ACPAgent then deletes each Keychain item that no server uses. Failure: a server has a url and a secret header. A model gives it a command as a test, and then gives the url again. The token of the header is deleted, and the user must get a new one. Correction: "Change the given fields of one MCP server, where a given env replaces the whole old env, and a change between command and url removes the old settings, each with its secrets and with no undo."

## Review Findings (2026-12-07 06:52)

Part by hand, range 93e78591~1..93e78591 on the branch first-sentences-2. The lines are those of 8587145c. The engine part is open. This is iteration 2 of this card. The finding has the same cause as the fourth finding of iteration 1: the text of `fork session` does not tell all the work that the call can start.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolForkOperation.swift:29` (card, Work: the first sentence names the worst effect and is true alone) — The new sentence "The source does not change." is false for a source that is recorded and not live, and the first sentence does not tell that a fork can start work in the source. Evidence: `forkSource(of:)` of Router origin/main restores a recorded source through `SessionLauncher.restoreSession(id:)`, and ACPAgent restores it with `restoreSessionForDirectory(id:)`. The doc comment of the registration in `RouterSessionDirectory` says that a session that a host restores registers itself and starts the watcher of its inbox. `SessionInboxWatcher.start()` calls `onChange()` one time at once, so `scanInbox(of:)` delivers each file that waits in the inbox, and its mail starts a turn. A send to a recorded session writes such a file (receipt `sent`). The same cause is in "A session that is not live stays a recorded session until a client opens it" of `unarchive session` (`SessionsToolChangeOperations.swift:332` and `SessionsGraphMutations.swift:1185`): a fork also opens it. Failure: a session sent a message to the recorded session B, and the message waits in the inbox of B. A model forks B with no message to look at a side question, because it reads that the source does not change and that only a message starts work. The restore of B delivers the waiting message, and B starts a turn that can change files in the folder. Correction: tell in the first sentence that a fork of a recorded session opens it, and that the messages that wait in its inbox can then start a turn. Remove "The source does not change", or write that only its history does not change. In the text of `unarchive session`, write that a fork can also open the session. (corrected by cb801b60: the first sentence names that a source that is not live opens and its waiting messages can start a turn; golden operation-tool-first-sentences.txt; review 2026-12-07)