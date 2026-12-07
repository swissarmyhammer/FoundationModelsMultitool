---
comments:
- actor: claude-code
  id: 01m96rb6dhpkyay8v6rchgf6v3
  text: |-
    ### The parser part is released (2026-12-06)
    The coordinator: the metadata registry has the one search and the one parser on main, 3bb2ab5 (parser ed3ab17, metadata d5a8331).
    - `SearchQuery(parsing:timeZone:)` replaces `SessionSearchQueryParser`. The text of the `query` guide comes from the registry.
    - The search runs in ACPAgent, and ACPAgent takes the new registry only after its Search 6. Thus this task has two steps.
    - Step 1, now: the port and the request types take the query of the registry. Multitool resolves `folder:.` before the search, as QUERY.md says.
    - Step 2, later: delete what ACPAgent no longer needs.
    - Send the port change to the coordinator before code, because ACPAgent must agree. The design is in work.
  timestamp: 2026-12-06T22:42:10.993983+00:00
- actor: claude-code
  id: 01m96rkkf7eja9784dcrcejg8r
  text: |-
    ### design of step 1 — sent to the coordinator (2026-12-06)
    From a read of Multitool ec7c8a80, registry 3bb2ab5 and ACPAgent 31e4434b. No build was run.

    The port
    - A second port, `SessionQuerySearcher: SessionTranscriptSearcher`, has `search(_ request: SessionQueryRequest)`. The request has `query: SearchQuery`, `visible: Set<ULID>?`, `preferredFolder`, `session`, `limit` and `cursor`.
    - `SessionsVisibility.search` uses it when the searcher of the host conforms to it. If not, the path of today stays. So ACPAgent needs no change now, and its own later commit (A1) turns on the new syntax.

    Who resolves what
    - Multitool: the time zone (`.current`), `folder:.`, `~` and an absolute path (in the expression, not in the text), `@` names to a full ULID, the `folder` argument, `archived: true` as `(is:archived || not:archived)`, and the errors (`.empty` is a blank query; each other problem is INVALID_QUERY with the text of the registry).
    - The registry: tags, `agent:`, `from:`, dates, on the metadata of ACPAgent.
    - Access is never a term of the query. `visible` is separate, and the registry tests it before the expression. For an external client it is always a set, and an empty set gives no session. The check after the search stays.
    - An added term goes into the top "and", with no nested "and".

    No version conflict: all three packages use the registry with `branch: main`, and no repository tracks Package.resolved. The gate before code is one build of ACPAgent with registry 3bb2ab5 or later.

    Sequence: M1 (Multitool, new port and tests), R4 (registry, the guide text, its Search 4), A1 (ACPAgent conforms, after Search 6), M2 (Multitool, guide, schema text, deprecations, a default for the old method), T1 (TestudoApp uses SearchQuery; it uses our parser directly today, ClientTranscriptIndex.swift:87-126), A2 (ACPAgent removes the old types), M3 (Multitool deletes them; this is step 2).

    Differences that a caller sees only after A1: two `from:` terms mean both (write `||`), `is:archived` gives only archived sessions, a tag ignores the letter case, `-` and a key exclude the key, quoted values work, and unbalanced brackets are refused.

    Files of M1: SessionTranscriptSearcher.swift, SessionQueryRequestReader.swift (new), SessionsToolSearchOperation.swift, SessionsVisibility.swift, SessionTranscriptSearcherFixtures.swift, SessionQueryRequestTests.swift (new).
  timestamp: 2026-12-06T22:46:46.503285+00:00
- actor: claude-code
  id: 01m96rn1gjvtmd4n23svp4w26n
  text: |-
    ### design of step 1 — accepted, with a hold (2026-12-06)
    - The coordinator accepted points 1, 2, 4, 5 and 6 as recommended. Point 3 (`@x` and the session item of x) goes to the registry as a general rule. Write no special case here.
    - HOLD: ACPAgent and TestudoApp keep the registry at 6514a953 until the registry has the stored format version 3 (its Search 5 and 6). Each new format makes them embed approximately 100,000 items again. A public type of our main that uses `SearchQuery` forces the new registry on them. So write the second port on a branch, with its tests, and do NOT merge it into main until the coordinator sends the registry commit with version 3.
    - Our main does not need a registry after 6514a953. The main checkout and all the worktrees build with 6514a953. Only the branch of this task updates the registry pin.
    - Multitool already has an own type `SearchQuery` for the web search (Capabilities/Web/Search.swift). Solve the two names clearly, for example with a new name for the web type.
    - TestudoApp gets its own task to use `SearchQuery` in ClientTranscriptIndex.swift.
  timestamp: 2026-12-06T22:47:33.650406+00:00
- actor: claude-code
  id: 01m96tcqb4gp9rmc6q32fqysas
  text: |-
    ### implement — changed (step 1 only)
    - evidence: 4653edf5 on the branch session-query-port, 34 files. Full swift test: 3710 tests in 307 suites passed. The registry pin of the run is 3bb2ab5.
    - New: the port SessionQuerySearcher, SessionQueryRequest, SessionQueryRequestReader.swift and SessionQueryRequestTests.swift. The internal type of the web search is now WebSearchQuery.
    - Open: with registry 3bb2ab5 the build gives deprecation warnings for `search(intent:limit:)` (SearchToolsTool.swift, UnknownToolHint.swift and tests). The design puts these in M2, so this commit does not change them.
    - next: the HOLD stays. Do not merge the branch into main before the coordinator sends the registry commit with the stored format version 3. Step 2 (delete the old parser) comes later.
  timestamp: 2026-12-06T23:17:58.244047+00:00
- actor: claude-code
  id: 01m96w0cdxzeg77jfztwq327dq
  text: 'When the hold of the branch session-query-port ends: ^kadh1g6 (5383e306 on session-catalog) replaces the codes `BLANK_TEXT` and `INVALID_SESSION_ID`. The session query port (4653edf5) uses these two codes: `BLANK_TEXT` for an empty query, and `INVALID_SESSION_ID` for an unknown `@` name below a "not". Change them to the new codes of ^kadh1g6 when you merge main into the branch. Do not change the branch before that.'
  timestamp: 2026-12-06T23:46:11.005259+00:00
- actor: wballard
  id: 01m96yt6d8ssft3m227efejkn4
  text: |-
    From the findings of the card kadh1g6 (dac0247c): two parts of the catalog contract for a search are not done there, and belong to this card.
    - INVALID_QUERY must tell the place of the error in the query. Today it tells only the token and its rule.
    - INVALID_CURSOR for a cursor that is not valid or that belongs to a different query. Today each error of the searcher is SEARCH_FAILED, because the port `SessionTranscriptSearcher` has no error for a cursor. The tool text already starts with INVALID_QUERY and INVALID_CURSOR.
    - The state of the index in the answer of a search.
  timestamp: 2026-12-07T00:35:13.960294+00:00
- actor: wballard
  id: 01m970s8pf75mj6w5mpxphwbdq
  text: 'Correction of the last comment: the port has an error for a cursor now, `SessionSearchError.invalidCursor` (81222e79). The endpoint gives INVALID_CURSOR for it. The operation `search sessions` still has no cursor. The place of the error in the query and the state of the index stay on this card.'
  timestamp: 2026-12-07T01:09:40.687559+00:00
- actor: claude-code
  id: 01m973p6eg6csykkxj60dnj126
  text: |-
    ### The design is accepted (coordinator, 2026-12-06)
    - New public names beside the first port: `SessionQuerySearcher`, `SessionQueryRequest`, `SessionQueryPage`, `SessionQueryResult`, `ExternalSessionQueryResult`. The request has the parsed `SearchQuery` of the registry, and this package applies no filter. The results have no score.
    - `limit` is required. It is the maximum of each list. One cursor is over the two lists.
    - `score` of `searchSessions` is nullable with the push of this card, and null with the new port.
    - The answer of a search has no index state.
    - The documents of the port say the rule of `includesExternalSessions`: the query can match an external session. This means no `@` term, no term with the key tags, agent or folder, no folder argument and no `session`. A later key needs a decision.
    - TestudoApp uses the order of the list for its merge before ACPAgent turns the new port on. The coordinator gives that task.
    - LAST STEP of this card, after ACPAgent and TestudoApp do not use them: delete the first port, `SessionSearchQuery(parsing:)` and the field `score` in one commit. Two parsers must not stay. Check origin/main of the two repositories first.
  timestamp: 2026-12-07T02:00:25.808462+00:00
- actor: claude-code
  id: 01m976na9a0xc5bgmjw0xazv56
  text: |-
    ### The steps for FoundationModelsACPAgent (commit 84bc8d3c, branch session-query-port-2)
    **Do not turn on the new port before the registry has two corrections: the parser with no recursion, and the visibility test on the target of a reference.**

    The source is a read of ACPAgent origin/main and of the registry sources on 2026-12-06. Nothing was compiled in ACPAgent.

    **A. A long query (registry e242ce4)**
    - This package needs no change.
    - A searcher reports `embeddingTokenLimitUnknown` one time, and now a query can also cause it. The embedder wrapper of ACPAgent must forward `tokenLimit()` and `tokenCounts(of:)`. If it does not, a long query is not cut.

    **B. When ACPAgent moves its pins (with ^ze55bj7)**
    - B1. `Search/TranscriptSearchIndex+Catalog.swift`, `TranscriptSearchDiagnostics.log`: the switch needs the cases `embeddingTokenLimitUnknown` and `parentMetadataMissing`.
    - B2. `Tools/ProfileEmbedding.swift`: `IdentifiedEmbedding` and `embeddingOwner` are gone. The wrapper conforms to `PooledEmbedding` and gives `var embeddingIdentity: EmbeddingIdentity? { embedder.embeddingIdentity }`.
    - B3. `ToolCatalogTests.swift`: `SearchIndexCache`, `indexCache:`, `sharedEmbeddings` and `liveSharedEmbeddings` are gone. A test that needs the vectors calls `waitForEmbeddings()`.
    - The first search port continues to work with no change.

    **C. The new port**
    - C1. `AgentTranscriptSearcher` conforms to `SessionQuerySearcher`: `func search(_ request: SessionQueryRequest) async throws -> SessionQueryPage`. When it conforms, this package calls only this method. The method of the first port stays until the last step of this card.
    - C1, request: `SessionQueryRequest(query: SearchQuery, visible: Set<ULID>?, preferredFolder: URL?, session: ULID?, limit: Int, cursor: String?, includesExternalSessions: Bool)`.
    - C1, page: `SessionQueryPage(sessions: [SessionQueryResult], externalSessions: [ExternalSessionQueryResult], nextCursor: String?, unavailableFolders: [URL], unknownKeys: [String])`.
    - C1, results: `SessionQueryResult(session: ULID, hitCount: Int, hits: [SessionSearchHit])` and `ExternalSessionQueryResult(session: ExternalSessionSummary, field: String?)`. There is no score.
    - C2, `searchMetadata` of a chunk item: `from` (the raw value of the kind), `created` and `updated` (the date of the chunk), and the reference `MetadataReference(noun: "session", id: <the ULID in upper case>, role: MetadataReference.Role.parent)`.
    - C2, `searchMetadata` of a session item: `name` (the title), `aliases` (the slug), `tags`, `folder`, `agent`, `archived` (true or false), `created`, `updated`. It has no reference to itself (E1).
    - C2, `folder` is `standardizedFileURL.path`. The test is for an equal text, so a subfolder does not match.
    - C2, `agent` is `SessionSummary.agentID`, as in the first port, and not the display name. `TranscriptSessionMetadata` has only `agentName` now. It needs the agent id, the archive state and the dates.
    - C2, `searchMetadata` of an external item: `name` (the title) and the dates. It has no `tags`, no `agent` and no `folder`. The folder and the branch can stay in the body.
    - C3. The facts of a session are there one time: `static var keysFromParent: Set<String> { ["tags", "folder", "agent", "archived"] }`, and `MetadataParent(noun: "session", id:, metadata:)` in `parents:` at each start, because the parents are not stored. After a change, call `update(parents:removing:)`.
    - C4. The `defaultQuery:` of the searcher is `not:archived -from:thought`. Each term applies only when the query does not name its key. The argument for archived sessions adds `is:archived || not:archived`.
    - C5. The search is `searchGroups(query:limit:hitsPerGroup:snippetLength:cursor:visible:)`. With `session` it is `search(query:limit:snippetLength:cursor:visible:)` over the items of that session. That page has no total, so `hitCount` needs the count from `searchGroups`.
    - C5. Do not filter and do not sort after the search. `collectSessions` removes some trigram matches after the search today. ACPAgent must check if this is still necessary with the corrected registry.
    - C6. A text that `SearchCursor(_:)` does not read, and `SearchCursorMismatch`, become `SessionSearchError.invalidCursor(<the cursor of the request>)`. Each other error is SEARCH_FAILED, also `TranscriptSearchError.invalidCursor`. One cursor has the place in the two lists, and a list at its end is empty on a later page.
    - C7. With one search for the sessions and one for the external sessions, `unknownKeys` has only the keys that are unknown in the two.

    **D. The two privacy rules for the host**
    - D1. `visible` is the access rule: `nil` is each session, and an empty set is no session. Apply it in the `visible:` closure of the registry through the session of the item, and never after the search. It does not apply to external sessions. Only `includesExternalSessions` decides about them, also on a later page.
    - D2. WAITS FOR A REGISTRY ID. A reference to a session has its id and no moniker, so that `parent:<name>` cannot test the name of a hidden session. With no moniker, the registry uses the id. The visibility test on the target of a reference in the registry becomes the one protection.

    **E. The order and the groups**
    - E1. WAITS FOR A REGISTRY ID. The registry will put an item into the group of its own id when other items refer to it as `parent`. No item gets a reference to itself.
    - E2. Decided: the preferred folder comes first (D207 (d)). The comment "The answers for D2, E1 and E2" has the rules and the tests that ACPAgent must have.
  timestamp: 2026-12-07T02:52:22.698291+00:00
- actor: claude-code
  id: 01m976qhayx2qvvzs70gsevens
  text: |-
    ### The answers for D2, E1 and E2 (coordinator, 2026-12-06)
    This comment replaces D2, E1 and E2 of the list "The steps for FoundationModelsACPAgent".

    **E2 is decided: the preferred folder comes first (D207 (d), a decision of the user).**
    - With `preferredFolder`, each list of the page is two groups, each in the order of the registry: first the sessions of that folder, then the others. With no `preferredFolder` there is one group. The same is true for the external sessions.
    - The form is two searches with one cursor. The cursor says the group and the place in the group, for each list.
    - `folder:` stays a filter beside it. A request can have the two.
    - ACPAgent must test: a page border inside the first group, exactly at its end, and inside the second group; a session never comes two times; a cursor of a different query or of a different `preferredFolder` gives `SessionSearchError.invalidCursor`.

    **E1 is decided: no item gets a reference to itself.**
    - The registry will put an item into the group of its own id when other items refer to it as `parent`. So a session item needs no `parent` reference for the grouping.
    - This waits for a registry id.

    **D2 stays open until a registry id.**
    - The registry is asked for a visibility test on the target of a reference. Until then the rule stays: a reference to a session has its id and no moniker.
    - This package gets a test with a host that gives a moniker to a hidden parent. It is a known issue that names this card, and it fails when the fault is gone.
  timestamp: 2026-12-07T02:53:35.454308+00:00
- actor: claude-code
  id: 01m976yt463tqqjcbyerj5b0j4
  text: |-
    ### review — findings
    - evidence: 9 open findings from a review by hand of 84bc8d3c. SessionQueryRequestReader.swift:141, :140, :157, :73, :200; SessionsToolText+Search.swift:72; SessionQuerySearcher.swift:152, :70; SessionsGraphSearch.swift:306. The first three show a hidden session to an external client. The fourth stops the server.
    - The five rule scripts give no result on the 11 changed Swift files.
    - The moniker: a part of the protection is possible here. A moniker can match only in a `key:value` term, because an `@` term is already an id, and a word or a phrase does not read the references. For an external client, a value of `parent:` or `session:` that is not a visible id can become the unknown id. This does not protect a different role, so the visibility test of the registry on the target is still necessary. That test must also apply to `unknownKeys`.
    - Not checked: no build and no test of this repository was run, and the review engine was not called. The steps for ACPAgent in the comments were not verified against its source.
    - next: correct the findings, send the two general rules (the target test and the recursive parser) to the registry, then run the engine part. Do not move the card to done before that.
  timestamp: 2026-12-07T02:57:33.830953+00:00
- actor: claude-code
  id: 01m976zm762m5tdt9jf8qj6jsh
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — the second search port with the query of the metadata registry
    - test: red — the filtered run of 914 tests had 2 issues, "current date" and "what time is it" of `EnvironmentSearchTests`. They wait for the registry. There is no full run.
    - commit: 84bc8d3c (session-query-port-2), not pushed
    - review: findings — by hand, 9 findings: SessionQueryRequestReader.swift:141, :140, :157, :73 and :200, SessionsToolText+Search.swift:72, SessionQuerySearcher.swift:152 and :70, SessionsGraphSearch.swift:306. The engine part is open.
    - decision: the visibility test on the target of a reference in the registry is the one protection. The replacement of a hidden id goes away completely when that registry id comes.
    - precondition of the push: the registry has the parser with no recursion, the order and trigram rules, and the visibility test on the target
    - precondition of ACPAgent: it does not turn on the new port before the registry has the parser and the visibility test
  timestamp: 2026-12-07T02:58:00.550200+00:00
- actor: claude-code
  id: 01m977yk4p6qjaefdmmqw1nfc9
  text: |-
    ### implement: stuck (waits for the registry)
    - evidence: 83476660 (the findings of the review) and b8dd4d03 (merge of origin/main eaccf579) on the branch session-query-port-2. Filtered run of b8dd4d03 with Extras de9e760 and registry f22ede3e: 888 tests in 81 suites, 2 failures and 11 known issues. No full run yet.
    - the 2 failures: "current date" and "what time is it" of `EnvironmentSearchTests`. They wait for the order rule of the registry (^ze55bj7).
    - the 11 known issues name this card. 10 wait for the visibility test on the target of a reference: the cursor, the tag, the Kelvin sign, the moniker, and the hidden id that the reader replaces. 1 waits for the parser with no recursion.
    - corrected findings: the place of the error, `unknownKeys` with only the keys that the caller wrote, the text for `not:<key>`, the order of the two groups over all the pages, and the description of `searchSessions`.
    - open findings: the cursor, the tag, the Kelvin sign and the stack overflow. Only the registry can correct them. The refusal of a hidden name after `@` needs one read of the directory, as a missing name does.
    - discovery: a parser with no recursion is not sufficient for the stack overflow. `SearchQuery.Expression` is a nested indirect enum. With a copy of its form, the release of 1000 levels of "not" stops the process, and the JSON encoding of 200 levels stops it.
    - next: when the registry has the visibility test, remove the replacement of a hidden id (`noSessionID`, `isHidden`) and each `withKnownIssue`. Then one full run.
  timestamp: 2026-12-07T03:14:55.254805+00:00
position_column: review
position_ordinal: '9480'
title: Session search has no parser of its own
---
## Context

Decision of the user (2026-12-06): search is general. FoundationModelsMetadataRegistry has the one query syntax and the one search, and it works the same for each noun. No noun has a query parser, a key list or a filter of its own. The purpose of a general metadata registry is that search does not work differently for each noun.

The metadata of an item is general: its YAML metadata (each key and value), `name`, `description`, `tags`, and the dates `created` and `updated`. A `key:value` term of a query matches the metadata key of the item, whatever the noun is. A noun adds nothing to the syntax: it only gives the metadata of its items to the registry.

The contract is the section "The search" of `TestudoApp/features/catalog-contract.md` (TestudoApp, newest `main`). Read it before you start.

General rules: no caller breaks; `search(intent:limit:)` and an item with no metadata work as before. Make each test deterministic. Write file content in ASD-STE100 Simplified Technical English.

## What

- Delete the session query parser: `SessionSearchQueryParser.swift` and the parse rules of `SessionSearchQuery.swift`. Its rules and tests moved to `SearchQuery` of the registry.
- `search sessions` and `searchSessions` give the text of the query, the page and the viewer to the searcher port of the host. The port type carries the text or a `SearchQuery` of the registry, not a session-specific query type. Change `SessionSearchRequest` with care, because ACPAgent and TestudoApp use it; say in the task how no caller breaks.
- What was session syntax is now metadata of the items, with no code here: `agent:`, `folder:`, `from:` and `is:archived` are metadata keys of the session items and the chunk items; `@<session>` is the general `@<id>` term; `#tag` is general.
- Two things stay here, and they are not query syntax: the resolve of a value that depends on the caller before the search (`folder:.` is the folder of the caller; a short id or a slug in `@` becomes the id), and the access rule (the sessions that the viewer can see), which goes to the search as `visible:`.

## Tests

- Each test of the session search stays green, or moves to the registry with its rule.
- The same query gives the same sessions as before, for the cases of the tests.

## Rules

- This package writes no query parser, no key list and no filter after the search. If a case looks special, do not write code for it: send it to the coordinator (session `swissarmyhammer-92`), who gives it to the registry session as a general rule.
- Do this after FoundationModelsMetadataRegistry has pushed its tasks Search 1 to Search 3; the coordinator sends the commit id.

## Review Findings (2026-12-06 21:10)

Review by hand of 84bc8d3c (range 84bc8d3c~1..84bc8d3c). The engine part is open. The evidence for the first four items is a small program outside the repository. It has the parser, the metadata tester and the cursor of the registry at c5fdab06, the ULID package, and a copy of the replacement rule of the reader. The folder of the source files is `Sources/FoundationModelsMultitool/Capabilities/Sessions`.

A hidden session shows to an external client:

- [ ] `SessionQueryRequestReader.swift:141` and `SessionQueryRequestReader.swift:144` — The cursor tells if a hidden session exists. The id of a hidden session becomes `noSessionID`, but an id that no session has stays. `SearchCursor` of the registry has the SHA-256 of the resolved query, and it refuses a cursor of a different query. Failure: a client that can see two sessions searches `-@X` with `first: 1`. It then uses `nextCursor` with the query `-@00000000000000000000000000`. The server accepts the cursor when X is a hidden session, and gives INVALID_CURSOR when X does not exist. The program gives equal digests for a hidden id and for `noSessionID`, and different digests for an unknown id. `isHidden` (line 156) also reads the directory one time for an unknown id and two or more times for a hidden id. Correction: give the same query form and the same number of reads for a hidden id and for an unknown id. When the registry has the visibility test on the target of a reference, remove the replacement and leave the id as it is. Until then, replace each id that is not in the visible set, with one read of that set. The test `anUnknownIDStays` (`SessionQueryRequestTests.swift:556`) requires this fault, so change it. Add a test that compares the cursor of the two cases.
- [ ] `SessionQueryRequestReader.swift:140` — The replacement in a tag or a name tells if a hidden session exists. The reader replaces the value below each key, also `tags` and `name`, which are not references. An external client can put a tag on a session that it owns, and `SessionsToolInput.tagSet` accepts each text. Failure: the client puts the tag X on its own session, where X is an id, and searches `tags:X`. It finds its session when X does not exist, and it finds nothing when X is a hidden session. The same occurs with the title and `name:X`. The program gives false for the hidden id and true for the unknown id. Correction: the result for a value must not depend on the existence of a hidden session. The correction of the first item also corrects this one.
- [ ] `SessionQueryRequestReader.swift:157` — A different form of the letter K goes around the replacement. The reader accepts only an ASCII id, because `ULID(ulidString:)` needs 26 bytes. The registry compares with the Unicode equality of Swift and with `compare(options: .caseInsensitive)`. The Kelvin sign (U+212A) is equal to K there. Failure: a session of the client refers to a hidden session whose id has a K. The client searches `parent:<hidden id>` with U+212A in the place of K. The reader does not change the term, and the registry gives the session of the client. So the client learns that the hidden session is its parent. The program gives a match for this form, and no match for the normal form. Correction: the correction in the registry (a visibility test on the target) removes the cause. Until then, normalize the value with the same equality as the registry before the test of the id. Add this form to the arguments of `aHiddenIDMatchesAsAnUnknownID`.

The server stops:

- [ ] `SessionQueryRequestReader.swift:73` — A short query stops the server. The reader gives the text to `SearchQuery(parsing:timeZone:)` with no check. The parser of the registry is recursive for each `(` and each `!`. Failure: a query of 400 `(`, one word and 400 `)` stops an optimized program with a stack overflow on a thread of a Swift task. A debug program stops at 200. The same text parses on a thread with a large stack, so the stack is the cause. The parser of the first port is not recursive, so the new port adds this fault. An external client can send the query. Correction: the registry must parse with no recursion, or refuse a nesting that is too deep with a `SearchQueryError`. A limit needs a named source. Send this to the coordinator as a general rule, and turn on no host with this port before the correction.

The other items:

- [ ] `SessionsToolText+Search.swift:72` — The place of the error is wrong by one at its end. `SearchQueryError.position` is a half-open range, and the text says "from character a to character b". Failure: `budget )` has 8 characters, 0 to 7, and the text says "from character 7 to character 8". Character 8 does not exist. Give the last character of the part, or say that the end is after the part. Change the test `aWrongQueryIsAnInvalidQuery`, which has the same text.
- [ ] `SessionQueryRequestReader.swift:200` with `SessionsGraphSearch.swift:240` and `SessionsToolText+Search.swift:91` — The answer can name keys that the caller did not write. The arguments `folder` and `archived` become terms of the query, and the registry puts each key of the query that no visible item has into `unknownKeys`. Failure: on a server with no session in the index, the tool call with the query `budget` and the folder `.` says "No session has the metadata of these keys of the query: folder" and tells the model to write the term in quotes. An external client that can see no session gets `unknownKeys: ["archived"]` for `archived: true`. Give only the keys that the text of the query has.
- [ ] `SessionQuerySearcher.swift:152`, `SessionsGraphSearch.swift:430` and `Goldens/sessions.graphql:519` — The text "A term with such a key matches nothing" is not correct. `unknownKeys` also has the key of `not:<key>`, and `not:<key>` matches each item that does not have the key. Failure: the query `not:error` gives each session and `unknownKeys: ["error"]`, and the schema says that the term matches nothing. Say that a `key:value` term matches nothing, as the text of the tool does.
- [ ] `SessionQuerySearcher.swift:70`, `SessionQuerySearcher.swift:135` and `SessionQuerySearcher.swift:139` — The documents of the port do not say the order rule of D207 (d) completely. "Its sessions come first in the page" permits a host to sort each page, and then a session of the preferred folder can come on page 2 after the other sessions of page 1. The documents of `externalSessions` say only "the best one first". Say the rule in the list of the protocol: with `preferredFolder`, each of the two lists is two groups, first that folder and then the others, each group in the order of the registry, over all the pages and with one cursor. A cursor of a different `preferredFolder` is not valid. The code of this package keeps the order of the host, and that part is correct.
- [ ] `SessionsGraphSearch.swift:306`, `SessionsGraphSearch.swift:256` and `Goldens/sessions.graphql:1094` — The description of `searchSessions` still says "each with its score and its hits". With the new port the score is null. The commit corrected the same sentence only in the comment at the start of the file.