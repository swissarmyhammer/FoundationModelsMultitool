---
depends_on:
- 01M96KVP579J2NJJHF8KADH1G6
position_column: todo
position_ordinal: '8580'
title: 'Session catalog 6: the conformance check of the sessions tool and endpoint'
---
## Context

A session is a catalog noun (decision of the user, 2026-12-06). Read the section "The session" of `TestudoApp/features/catalog-contract.md` (TestudoApp `eef8a689` or later) before you start; it is the contract of this task. The code of the `sessions` tool and endpoint is in `Sources/FoundationModelsMultitool/Capabilities/Sessions/`. The names are in `SessionNames.swift` (a `NounAliasTable` of Extras).

General rules: no caller breaks (rule 3: an old name stays as an alias when its arguments and its result agree; if they do not agree, the old field stays as its own field). The tool and the endpoint have the same parameter names and aliases. Make each test deterministic. One build at a time.

## What

- A test runs `GraphQLCatalogConformance.problems(tool:endpoint:rules:noun:columns:oneSided:)` of Extras (`origin/main` f246351 or later) for the noun `session`, with `columns: []`.
- Each name that only one side has is a `GraphQLCatalogOneSidedName` with its reason (for example a parameter that only the endpoint has because the tool uses the caller).
- The test expects an empty list. If the check gives a wrong problem for a correct shape, do not hide it: send the text to the coordinator, who gives it to the Extras session.
- Update `docs` of the package: the session is a catalog noun; the table of the operations; the operations that only a session has.

## Tests

- The conformance test.
- The existing `SessionsAliasTests` stay green. #tool-consistency