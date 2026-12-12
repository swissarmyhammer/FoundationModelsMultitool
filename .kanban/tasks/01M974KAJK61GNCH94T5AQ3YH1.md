---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m975s4txbfcc7pj2ym5hc4y3
  text: |-
    ### A rule for the filter (coordinator, 2026-12-06)
    - A `filter` of a list is a test and uses `SearchQuery.matches`. Only a search uses `search` of the registry. The reason: with an embedder, `search` ranks each item that has a vector with no lower limit, and its trigram signal finds an item by one shared group of three letters. A list that uses it as a filter holds wrong items.
    - Registry main 459007c has the parent metadata: `SearchableMetadata.keysFromParent`, `MetadataParent(noun:id:metadata:)`, `update(parents:removing:)` and `SearchQuery.matches(_:defaultQuery:parent:)`. The design of this card says if a session uses it for its parent.
  timestamp: 2026-12-07T02:36:59.613901+00:00
- actor: claude-code
  id: 01m98aa4a5p3ja1trvp3p3z9ep
  text: 'Audit of 2026-12-07 (Multitool 80cbc5be, verified on origin/main 4dca9278), order of the user "All verbs, also work" (contract TestudoApp f06aadeb, rule 5). The DIFFERENT row of `list sessions` is on this card, not on a new one: flat `cwd`, `agent`, `tag`, `kind`, `state`, `parent`, `startedBy`, `includeRecorded`, `limit`, `cursor` in the tool (`Capabilities/Sessions/SessionsToolOperations.swift:23`) against `filter: SessionFilter` with `agentId`, `parentId`, `startedById` in the endpoint (`SessionsGraphSchema.swift:402`, `:595`), and the pages in `sessionPage` (`SessionsGraphPages.swift:107`). The page part (default 10, `first` and `after`, `SessionPage` with `items`) is card 01M98A8HVE0Z6WPPV6E1FF5WEC. The other session differences are card 01M98A63DVE14D6C5BHJYDBDHV.'
  timestamp: 2026-12-07T13:15:24.869285+00:00
- actor: claude-code
  id: 01m99et8vbtyj3ecewk8rszpy1
  text: |-
    ### Two decisions for this design (coordinator, 2026-12-07)
    - OPEN QUESTION, for Router and ACPAgent: where does the searchable item of a session live, so that `query.matches(item, defaultQuery: nil)` can test a session in the list filter?
      - Option 1: the registry gives a session item type (SearchableMetadata) that each host fills.
      - Option 2: Router's `SessionSummary` conforms to `SearchableMetadata` (the Router has each field of the list).
      Multitool has no item type now and makes none before this decision.
    - The flat filters of `list sessions` (cwd, agent, tag, kind, state, parent, startedBy, includeRecorded) stay beside `filter` ONLY until this card. This card removes them: no old forms after it (a corrective names the query text for each).
    - Until then, the tool `ListSessions.filter` reuses the one query-text reader `SessionsVisibility.query(of:callerFolder:timeZone:)` (lane H); the endpoint change waits for this card.
  timestamp: 2026-12-07T23:53:22.539425+00:00
- actor: claude-code
  id: 01m99ev99z43v9c8x6m5fc26fq
  text: |-
    ### Option 3 (ACPAgent, 2026-12-07): the host gives the metadata of a session
    - Neither the registry (generic, knows no nouns) nor the Router (knows no query syntax) learns the session keys.
    - The keys of a session are already ONE `SearchMetadata` value in the host: the parent metadata that its index gives the registry for the message chunks (`update(parents:removing:)`, `keysFromParent`).
    - The session port of the host gets ONE call; Multitool wraps each value in a small `SearchableMetadata` item (id = the session id) for `query.matches(item, defaultQuery: nil)`. The list and the search read the same keys from the same source. The list asks the host, not the index (the index has only live sessions).
    - Multitool's view: agree, with ONE batch call per page, not one call per session: `func metadata(ofSessions ids: [ULID]) async throws -> [ULID: SearchMetadata]` (a session that the host does not know is absent from the result and matches no filter that names a key). Waiting for the decision of the coordinator.
  timestamp: 2026-12-07T23:53:55.775152+00:00
- actor: claude-code
  id: 01m99evw5a77c81wqws2jgg590
  text: |-
    ### Option 2 by the Router, and the combined recommendation (2026-12-07)
    - Router: `SessionSummary` is an Extras type; the REGISTRY (owner of `SearchableMetadata`, depends on Extras) declares `SessionSummary: SearchableMetadata`. Fields: id, workingDirectory, agentID, tags, kind, state, parentID, startedBy, title, createdAt/updatedAt, pinnedAt, lastUsedAt, origin, and trashedAt after trash-sessions (`trashed` = trashedAt != nil). Key names: the registry's.
    - Multitool's recommendation (replaces the batch port above): the registry's conformance is the ONE source of the session keys; ACPAgent builds the parent metadata of its index from that same conformance; Multitool tests `query.matches(summary, defaultQuery: nil)` on the summaries that the session directory already gives (no new host call). Waiting for the coordinator.
  timestamp: 2026-12-07T23:54:15.082087+00:00
- actor: claude-code
  id: 01m99exzc0tm4v7e1tav8265qs
  text: |-
    ### Agreement and one open choice (2026-12-07)
    - Router, ACPAgent and Multitool agree: the registry's `SessionSummary: SearchableMetadata` is the one source of the session KEYS; no new port call. Every flat filter of `list sessions` maps to a SessionSummary field (cwd→workingDirectory, agent→agentID, tag→tags, kind, state, parent→parentID, startedBy, includeRecorded→origin; title, pinnedAt, the dates, trashedAt).
    - Open, for the coordinator: ACPAgent's search item (`TranscriptSessionMetadata`) also has the TEXT `slug`, `recap` and `lastSummary`. (A) put them into SessionSummary; (B) the keys come from the conformance and the host's item keeps the text as its body. Multitool recommends (B): long text in every list item and change feed is a cost, and it is search text, not a filter key.
  timestamp: 2026-12-07T23:55:23.904646+00:00
- actor: claude-code
  id: 01m9aqngbacp0s2e3frbm5x349
  text: |-
    Registry 26fcbdd (2026-12-08, needs Extras 5bf1fa5+) gives the session item as a WRAPPER: `SearchableSession: SearchableMetadata, Equatable`, with `init(_ summary: SessionSummary)` and `summary`, and `id = String(describing: summary.id)`. Wrap the items for `SearchQuery.listPage`, and map the page back with `page.map(\.summary)` (Extras Page.map).
    Keys (constants in `SearchableSession.Key` and `SearchableSession.agentNoun`):
    - cwd → workingDirectory (url.path);
    - agent → agent (name OR id), agent.id, agent.name;
    - tag → tags;
    - kind, state, origin (raw values, for example state:needsInput);
    - parent → parentID;
    - startedBy;
    - title (also name);
    - created, updated;
    - pinnedAt, lastUsedAt;
    - trashed (from trashedAt; hidden by the default not:trashed).
    There is no archivedAt. slug, recap and lastSummary are not keys, and renderBody is nil.
    The branch catalog-list-filters-sessions (de2063f2) takes this after the pin lane (01M99XNA2PBHYEF6E90H80HSBY) is merged. Then the K2 known issue for the sessions tool goes.
  timestamp: 2026-12-08T11:47:17.994554+00:00
- actor: claude-code
  id: 01m9dyk0qtaddfb25kppst2z75
  text: Extras step 4 (our branch `extras-step4` 0d7d35bd) removes `GraphQLCatalogConformance.problems(tool:endpoint:)`, so the known issue "list sessions has no filter" is no longer in a test after the step-4 window. This card stays open; the fix needs its own test.
  timestamp: 2026-12-09T17:45:59.802956+00:00
- actor: wballard
  id: 01m9fvj2gg4h2ny4gk2hc65cd4
  text: 'Waits for the step 5 lane (step5-old-surface edits SessionsToolOperations.swift: list sessions goes to exposure .graphQL) and the filter text of lists lane. On origin/main a7a795e6 the endpoint is done (SessionFilter is gone, SessionsGraph version 5, SearchableSession pages); the tool list sessions still has the flat filters cwd, agent, tag, kind, state, parent, startedBy, includeRecorded.'
  timestamp: 2026-12-10T11:31:31.984813+00:00
- actor: claude-code
  id: 01m9gvvx8w7q2f8rgxyxkr8r63
  text: |-
    ### review — clean
    - evidence: main de549287 (full run sq-full: 5430 passed, 1 known issue); sah review with root = worktree: 0 findings
    - the tool list sessions takes only filter, limit, cursor; tool and Query.sessions read one list (SessionsList.swift); an old field gets INVALID_QUERY with the query term; with no filter the tool now lists recorded sessions too
    - next: step5-old-surface will conflict on the ListSessions @Operation block: keep the new parameters with exposure .graphQL
  timestamp: 2026-12-10T20:56:08.732837+00:00
depends_on:
- 01M96MB2X8XRYCFGSF83SZPSZN
position_column: done
position_ordinal: ffffffffffcd80
title: The list of sessions takes the one query text, and SessionFilter goes away
---
## Why

The contract (catalog-contract.md, the search section) says: "No noun has a query parser, a key list or a filter of its own", and the `filter` argument of a `list` is the one query of the registry. Our `Query.sessions(filter: SessionFilter)` is an object with 9 fields, so it is a filter of its own. The conformance check of Extras is correct to report it. The check does not change (coordinator, 2026-12-06).

Until this task is done, `SessionsConformanceTests` has one named exception (the parameter `agent` of `list sessions`) and 8 one-sided names. This task removes them.

## What

- `Query.sessions(filter: String, ...)` and the tool operation `list sessions` take the one query text. It is parsed with `SearchQuery(parsing:timeZone:)`, and applied with `SearchQuery.matches(_:defaultQuery:)` over the `searchMetadata` of a session.
- The keys are the same as in the search: `agent`, `folder`, `archived`, `tags`, `created`, `updated`, and the references for a parent and a starter.
- `SessionFilter` and the list parameters that repeat it go away, with no old form.
- A hidden id: a term with the id of a session that the client cannot see matches as an id that does not exist. This is the rule of ^aphff0e, and it must hold in the new form for each term, also for a name and for a term in a negation.

## The design comes first

Send the design to the main session before code. The main session sends it to the coordinator. The design has:
- Each of the 9 fields with its query form.
- Each field that the query cannot say today. This becomes a request to the registry, or a real argument that stays, with its reason.
- The callers that change. TestudoApp sends `SessionFilter` today. Examine origin/main of each sibling.
- The order of the pushes, because the old form does not stay.

## When

With the second search port (^3szpszn) or directly after it.

## Tests

- Each of the 9 fields has a test that the new query form gives the same sessions as the old field.
- The conformance test passes with no exception and no one-sided name for a filter.
- The tests of ^aphff0e for a hidden id in a filter pass with the query text. #tool-consistency