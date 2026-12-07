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
depends_on:
- 01M96MB2X8XRYCFGSF83SZPSZN
position_column: todo
position_ordinal: 8f80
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