---
comments:
- actor: claude-code
  id: 01m96nx2kj80c9sqqr2wxd1v6v
  text: |-
    ### implement — changed
    - evidence: the branch `session-catalog`, commit "feat(sessions): add session and addSession start a session". `SessionNames.swift`, `SessionsToolChangeOperations.swift` (`AddSession`, `SessionStartArguments`), `SessionsGraphMutations.swift`, `SessionsGraphTypes.swift`, `SessionsGraphSchema.swift`, `SKILL.md` 1.18.0 and the golden. Full `swift test`: 3537 tests, all pass.
    - decisions: the host can set `title` and `tags` at the start, so `add session` has the two. `startSession` is not an alias: its input type has the fields `agentId` and `cwd`, and an old document can name the type `StartSessionInput` in a variable. It stays as its own field, with the bare alias `start`, and its description tells the caller to use `addSession`. The rule for an external client stays (`UNTRUSTED_CLIENT`).
    - next: review
  timestamp: 2026-12-06T21:59:31.186319+00:00
depends_on:
- 01M96KVAP4WYMHX221940S4WQ9
position_column: review
position_ordinal: '8180'
title: 'Session catalog 2: add session and addSession'
---
## Context

A session is a catalog noun (decision of the user, 2026-12-06). Read the section "The session" of `TestudoApp/features/catalog-contract.md` (TestudoApp `eef8a689` or later) before you start; it is the contract of this task. The code of the `sessions` tool and endpoint is in `Sources/FoundationModelsMultitool/Capabilities/Sessions/`. The names are in `SessionNames.swift` (a `NounAliasTable` of Extras).

General rules: no caller breaks (rule 3: an old name stays as an alias when its arguments and its result agree; if they do not agree, the old field stays as its own field). The tool and the endpoint have the same parameter names and aliases. Make each test deterministic. One build at a time.

## What

- `add session` starts a session. `create`, `new` and `start` are aliases of the verb. Its parameters are those of `start session` today (`agent`, `folder`, `message`), plus `title` and `tags` if the host can set them at the start; if it cannot, state that in the task and do not add them.
- Endpoint: `addSession(input:)` with the alias `createSession`. `startSession` is an alias of `addSession` only when its arguments and its result agree. If `startSession` does not take `input:`, it stays as its own field, and its description tells the caller to use `addSession`.
- The payload of `addSession` gives the session, as the payload of each catalog add does.

## Tests

- `start session` and `add session` give the same result.
- The tool and the endpoint accept the same names for each parameter.
- An old `startSession` call still works. #tool-consistency