---
depends_on:
- 01M96KVH6RTJP9E5D9R811ZVKS
position_column: review
position_ordinal: '8380'
title: 'Session catalog 4: remove session is archive session'
---
## Context

A session is a catalog noun (decision of the user, 2026-12-06). Read the section "The session" of `TestudoApp/features/catalog-contract.md` before you start; it is the contract of this task. The code is in `Sources/FoundationModelsMultitool/Capabilities/Sessions/`, and the names are in `SessionNames.swift`.

General rules: no caller breaks (rule 3). The tool and the endpoint have the same parameter names and aliases. Make each test deterministic. One build at a time.

## What

The user decided: remove is archive. `remove session` archives a session. Nothing deletes a session from the store, and this task adds no delete port.

- `remove session` is the same operation as `archive session`, with the same rules and the same refusals. `delete`, `rm` and `del` are aliases of the verb. `archive session` keeps its name. Use one code path.
- Endpoint: `removeSession(input:)` with the alias `deleteSession`. Its payload has `id` and the session after the archive. `archiveSession` is an alias of `removeSession` only when its arguments and its result agree; if they do not, it stays as its own field with a description that names `removeSession`.
- `unarchive session` puts the session back; it gets no new name.
- The description of `remove session` says that the session is archived and not deleted, so a model does not expect a delete.

## Tests

- `remove session`, `delete session` and `archive session` give the same state and the same answer.
- Each refusal of `archive session` applies to `remove session` (for example a session that is archived already).
- The id is in `changed` of the change feed, not in `removed`, because the session still exists.