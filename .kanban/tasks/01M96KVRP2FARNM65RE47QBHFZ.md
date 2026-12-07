---
comments:
- actor: claude-code
  id: 01m96nxy1qjbeaa5vgjc69k6aj
  text: |-
    Facts from the TestudoApp coordinator (2026-12-06). The check for the noun `session` is on the Extras branch `catalog-held` (worktree /Users/wballard/github/swissarmyhammer/FoundationModelsExtras/.claude/worktrees/catalog-held, commits 2c390f8 and ef49bb2). It is not on the Extras origin yet.
    - `NounAliasTable.session` has the names of a session. State `columns: []` (or `[.search]`) and `hostMakesKey: true`.
    - `.search` asks for `search <nouns>` and `search<Nouns>(query:first:after:)`.
    - Operations that a noun has on top of the core give no problem.
    - State a mutation with its own access rule for an external client: `ownAccess: [GraphQLCatalogOwnAccess("updateSession", reason: "...")]`. The check gives a problem when a stated mutation refuses with EXTERNAL_CLIENT_READ_ONLY or does not exist.
    - The check SENDS each stated mutation with placeholder values, so `addSession` can start a session. Use an endpoint that is only for the test. Our own tests prove the access rule itself.
    - Build this task against that worktree. Do not push a dependency on it before the coordinator says that Extras is on origin.
  timestamp: 2026-12-06T21:59:59.287913+00:00
- actor: claude-code
  id: 01m96qy8ngm0cct5e9nzkc2mza
  text: |-
    ### The Extras branch catalog-held has new ids (2026-12-06)
    The coordinator rebased the branch `catalog-held` of FoundationModelsExtras. The old ids 2c390f8 and ef49bb2 are not valid now. The new ids: 948e4a2 (search and session), 63a8504 (`layer`), a1c1c6a (own access). Use the worktree of that branch, not the ids. The rule stays: do not push a dependency on it before the coordinator says that it is on origin.
  timestamp: 2026-12-06T22:35:07.312284+00:00
- actor: claude-code
  id: 01m96s84d54ncekx3vdjm3jbqf
  text: |-
    ### Released: the conformance check is on origin (2026-12-06)
    FoundationModelsExtras origin/main 9451f89 has the search and session commit (d89c69a: the conformance check knows the noun `session` and the `search` column) and the own access commit. The hold on a dependency on the branch `catalog-held` is over. Use Extras origin/main. This task starts after the error codes (^kadh1g6), on the same branch.
  timestamp: 2026-12-06T22:57:59.205979+00:00
depends_on:
- 01M96KVP579J2NJJHF8KADH1G6
position_column: doing
position_ordinal: 9d80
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