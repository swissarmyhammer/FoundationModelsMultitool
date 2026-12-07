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
position_column: doing
position_ordinal: 9a80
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