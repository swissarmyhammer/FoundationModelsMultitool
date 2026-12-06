---
position_column: todo
position_ordinal: '8680'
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