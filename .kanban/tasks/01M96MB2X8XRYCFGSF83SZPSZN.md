---
position_column: todo
position_ordinal: '8680'
title: Session search uses the general query parser of the registry
---
## Context

Decision of the user (2026-12-06): the query syntax of a search and the fields `name`, `description` and `tags` are general concepts. They belong in FoundationModelsMetadataRegistry, not in the code of one noun. Today only the session search has a query syntax: Multitool parses it (`Capabilities/Sessions/SessionSearchQueryParser.swift`, `SessionSearchQuery.swift`), and ACPAgent filters the matches after the ranking (`Search/TranscriptSearchFilter.swift`). The registry has only `search(intent:limit:)` and reads each item as one opaque text (`SearchableMetadata.renderBlock()`). Skills, agents, rules and kanban tasks give the raw text to it.

The contract is the section "The search" of `TestudoApp/features/catalog-contract.md`. Read it before you start.

General rules: no caller breaks; `search(intent:limit:)` and an item with no declared field work as before. Make each test deterministic. Write file content in ASD-STE100 Simplified Technical English.

## What

- `SessionSearchQuery` is built from `SearchQuery` of the registry. The general rules (words, phrases, exclusions, `#tag`, `after:`, `before:`) are no longer parsed here. The session keys are the domain keys: `@<session>`, `agent`, `folder`, `from`, `is`.
- The public shape of `SessionSearchQuery` and of `SessionSearchRequest` stays, or changes with an alias, so ACPAgent and TestudoApp do not break. Say which one in the task.
- Each test of the session syntax stays green.

## Tests

- The existing parser tests, against the new code.
- A query gives the same `SessionSearchRequest` as before, for the cases of the tests.

Do this after FoundationModelsMetadataRegistry has pushed its tasks Search 1 to Search 3; the coordinator sends the commit id. #search-consistency