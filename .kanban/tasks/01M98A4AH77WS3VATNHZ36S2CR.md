---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n24dx3xyv3ekrtamqbh00k
  text: 'Closed by the sweep (2026-12-12), OBSOLETE: the shell has no GraphQL endpoint by decision. ShellNames.swift:12; run, read and search state exposure: .tool (ShellToolOperations.swift:80,126,173); execute goes through the tool permission path with host deny rules and hooks. A GraphQL execute would be a new decision.'
  timestamp: 2026-12-12T12:02:37.091478+00:00
position_column: done
position_ordinal: fffffffffff380
title: The shell verbs have a GraphQL endpoint on the permission path of the tool
---
## Why
- Order of the user (2026-12-07), "All verbs, also work": each operation of a tool has a query or a mutation in the GraphQL endpoint of the same package. It has the same parameter names, the same aliases and the same result. A verb that runs work is a mutation, and the endpoint refuses a viewer with the trust `external` for it. Contract: TestudoApp origin/main f06aadeb, `features/catalog-contract.md`, rule 5 and the paragraph after the first one. Rule 5 names the shell.
- A decision of the user (2026-12-07): work that a person starts through GraphQL gets the same checks as the tool call (deny rules and hooks). An external viewer gets no mutation that runs work.
- Today a GraphQL mutation does not go through the permission path of a tool call. FoundationModelsACPAgent designs ONE host rule in its tunnel, with FoundationModelsExtras. A mark on each field from the package drives the rule: the host refuses the field unless the mark says that it is safe for an external viewer.
- The design of the fields can start now. No field that runs work goes to main before the id of that host rule is known. Each field gets the mark when its shape is known.
- The audit of 2026-12-07 (Multitool 80cbc5be) found no endpoint for the shell. Verified on origin/main 4dca9278: the folder `Capabilities/Shell` has no graph file.

## Design first
Send the design to the main session before code. The main session sends it to the coordinator. The GraphQL path MUST use the same permission path as the tool. The design gives:
- The permission path of the tool today, and how the field uses the same one. Facts on origin/main: the verb has no gate on a command of its own (`Shell/Execute.swift:26-30`). A host that must not give a shell does not register the capability, and in the `sandboxed` tool mode the builder refuses it. The deny rules and the hooks of the host apply to the tool call. The field must get the same deny rules and hooks, the same command and environment checks, and the same sandbox. It must not exist when the capability is not registered.
- How a long command answers. The tool declares a background mount (`BackgroundTool`, `Shell/Execute.swift:32-43`): after the settle time it gives a pending envelope, and the report comes later as mail. The design says what the field gives in that case.
- Which session owns a run of the field, and which runs `getLines` and `grepHistory` can read.
- The one alias table of the noun (contract rule 2; card 01M96ZDBNBGWP8B8TY0CWFTYJE).
- `grepHistory` is a search: the page form of the endpoint pages card, and the alias `find` (card of the alias `find`).

## The verbs
Paths are below `Sources/FoundationModelsMultitool/Capabilities/`. Each line gives the parameters, then the arguments type and the call.
- `execute`: `command`, `timeout`, `workingDirectory`, `environment`. `Shell/Execute.swift:80`, `:965`. It runs work: a mutation. It refuses `external`.
- `getLines`: `commandID`, `start`, `end`. `Shell/GetLines.swift:42`, `:231`. The lines of one output, not a page.
- `grepHistory`: `pattern`, `literal`, `commandID`, `limit`. `Shell/GrepHistory.swift:32`, `:185`. Default 10 (`Shell/ShellState.swift:756`, used at `:782`), `shown` and `total`, no cursor.

## Siblings that read this
- FoundationModelsACPAgent `Sources/FoundationModelsACPAgent/Agent/GraphQLTunnel.swift:220` publishes each endpoint of a tool, and it gets the host rule.
- FoundationModelsExtras: the field mark of the host rule, the run plane, the conformance check.
- TestudoApp: no reader on origin/main.

## Work
- [ ] Write the design and send it to the main session. Wait for the answer.
- [ ] Wait for the id of the host rule before `execute` goes to main.
- [ ] Make the alias table and the endpoint with the 3 fields.
- [ ] Give each field the mark of the host rule.
- [ ] Make `grepHistory` a page.
- [ ] Add the golden SDL file, the guide text and the descriptions.
- [ ] Add a conformance test that compares each verb with its field.

## Acceptance
- [ ] Each of the 3 verbs has a field with the same parameter names, the same aliases and the same result.
- [ ] A test fails when a new shell verb has no field.
- [ ] Each field has the mark of the host rule (safe or not safe for an external viewer).
- [ ] No field that runs work is on main before the id of the host rule is on this card.
- [ ] `execute` through GraphQL goes through the same checks as the tool call (deny rules and hooks). A test with a deny rule proves it.
- [ ] `execute` refuses a viewer with the trust `external`.
- [ ] With no shell capability, or in the `sandboxed` mode, the field does not exist.