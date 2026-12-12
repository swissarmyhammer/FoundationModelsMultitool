---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ha97dgz14nzchnxnvdhtcp
  text: |-
    ### review — clean
    - evidence: main 7d12439f (5566 passed, 1 known issue); sah review: 0 findings
    - already fixed by ^cwftyje; tests now pin that the host check, and the second readPaths question, get canonical parameter names
  timestamp: 2026-12-11T01:08:05.168399+00:00
position_column: done
position_ordinal: ffffffffffd980
title: The check of a snippet call sees the parameter names of an operation, not its aliases
---
## Why
Review of the inner call check (card 01M98R9BJ3CM55FQHP8DRZAP7Y), finding B (MINOR). `OperationVerbTool` (Surface/OperationVerbTool.swift) does not conform to `ArgumentAliasing`, and `ToolInvoker.validate` ignores keys that are not in the schema. Thus an `@OperationParam(aliases:)` name reaches the check of the host as it is, and Extras renames it later in `parent.perform`.

Failure: `tools.sessions.forkSession({ id: "…", prompt: "rm -rf …" })`: the check gets the key `prompt`, but the fork runs with `message`. A host rule that reads `message` does not find it. The facts are still right (`[.change, .delegate]`), so a rule on the facts works.

## Why not in the same step
The fix changes the alias resolution of each operation verb in code mode: `renamingArgumentSynonyms` would rename by the descriptor aliases before the call. An alias can be the name of another parameter of the same operation (the noun tables of sessions have such names), so the change needs its own tests on each operation tool (sessions, mcpServers, agents).

## Work
- [ ] `OperationVerbTool: ArgumentAliasing` with the aliases of each parameter of its descriptor; an alias that is the name of another parameter is not an alias.
- [ ] A test: `forkSession` with `prompt` gives the check `message`; each operation tool keeps its answers (the alias suites of sessions and mcpServers).