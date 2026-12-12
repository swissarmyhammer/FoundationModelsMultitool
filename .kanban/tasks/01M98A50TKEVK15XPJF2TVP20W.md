---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m98dt796y9x4n93m2sf5swmw
  text: |-
    **Design of the environment endpoint (design only, no code; Multitool origin/main 2c0f11da)**

    The endpoint: `environment`, scope `server`, given by the environment capability in `graphQLEndpoints`. One alias table `EnvironmentNames` (contract rule 2) through the parameter reader (card 01M96ZDBNBGWP8B8TY0CWFTYJE).

    Query or mutation: all three are queries; they change nothing.

    The fields:
    - `Query.variables(name, prefix, first, after)`: result `EnvironmentVariablePage` with `items` (each `EnvironmentVariable`: `name`, `value`), `nextCursor` and `correction`. A page of 10, in name order; the cursor is the name of the last item. The tool gets `limit` and `cursor` for the same page (today it gives each item). Mark: "not safe for an external viewer", because a value can be a secret (a token in the env of the process), and the verb has no redaction. An external viewer gets `UNTRUSTED_CLIENT`, as for the reads of `mcpServers`.
    - `Query.operatingSystem`, alias `os`. Result `OperatingSystem`: the `OperatingSystemResult` (`name`, `version`, `build`, `architecture`, `hostName`, `userName`, `homeDirectory`, `processorCount`, `physicalMemoryBytes`, `locale`). Mark: proposal "not safe for an external viewer" too, because `hostName`, `userName` and `homeDirectory` name the person and the Mac. The coordinator decides.
    - `Query.now(timeZone)`: result `Now`: the `NowResult` (`utc`, `date`, `time`, `weekday`, `timeZone`, `utcOffset`, `epochSeconds`, `correction`). Mark "safe for an external viewer".

    Error codes: the same `correction` as the tool; `UNTRUSTED_CLIENT` for an external viewer of `variables` (and of `operatingSystem` if decided); `INVALID_CURSOR` for a cursor whose name is gone.

    The change feed: none; a stated exception, as for git.

    What the host must give: nothing new; the environment context of the tool. The host rule of ACPAgent reads one mark on each field: "safe for an external viewer" or "not safe". No field with the mark "not safe" goes to main before the id of that rule.
  timestamp: 2026-12-07T14:16:37.926794+00:00
- actor: wballard
  id: 01m9fvqbvy7gr3psjnr7cwyeeg
  text: 'STALE: overtaken by card gn6mxr2 (done at e8b1bdd4): the environment group with now, os and variables, the same filter and secret handling as the verb, and the field marks of 394778ce.'
  timestamp: 2026-12-10T11:34:25.406007+00:00
position_column: done
position_ordinal: ffffffffffac80
title: The environment verbs have a GraphQL endpoint
---
## Why
- Order of the user (2026-12-07), "All verbs, also work": each operation of a tool has a query or a mutation in the GraphQL endpoint of the same package. It has the same parameter names, the same aliases and the same result. A verb that runs work is a mutation, and the endpoint refuses a viewer with the trust `external` for it. Contract: TestudoApp origin/main f06aadeb, `features/catalog-contract.md`, rule 5 and the paragraph after the first one.
- A decision of the user (2026-12-07): work that a person starts through GraphQL gets the same checks as the tool call (deny rules and hooks). An external viewer gets no mutation that runs work.
- Today a GraphQL mutation does not go through the permission path of a tool call. FoundationModelsACPAgent designs ONE host rule in its tunnel, with FoundationModelsExtras. A mark on each field from the package drives the rule: the host refuses the field unless the mark says that it is safe for an external viewer.
- The design of the fields can start now. No field that runs work goes to main before the id of that host rule is known. Each field gets the mark when its shape is known.
- The audit of 2026-12-07 (Multitool 80cbc5be) found no endpoint for the environment. Verified on origin/main 4dca9278: the folder `Capabilities/Environment` has no graph file.

## Design first
Send the design to the main session before code. The main session sends it to the coordinator. The design gives:
- Query or mutation for each verb. The three verbs only read.
- A risk: `variables` gives the environment variables of the process, and they can hold secrets. The design says if an external viewer can read them. The proposal is that the mark of the host rule says "not safe for an external viewer" for `variables`. The main session decides.
- The one alias table of the noun (contract rule 2; card 01M96ZDBNBGWP8B8TY0CWFTYJE).
- `variables` is a list: the page form of the endpoint pages card.

## The verbs
Paths are below `Sources/FoundationModelsMultitool/Capabilities/`. Each line gives the parameters, then the arguments type and the call.
- `variables`: `name`, `prefix`. `Environment/Variables.swift:27`, `:169`. Each item, no page (`:34-71`, `:103-112`).
- `os`: no parameter. `Environment/OperatingSystem.swift:27`, `:185`.
- `now`: `timeZone`. `Environment/Now.swift:30`, `:215`.

## Siblings that read this
- FoundationModelsACPAgent `Sources/FoundationModelsACPAgent/Agent/GraphQLTunnel.swift:220` publishes each endpoint of a tool, and it gets the host rule.
- FoundationModelsExtras: the field mark of the host rule, the conformance check.
- TestudoApp: no reader on origin/main.

## Work
- [ ] Write the design and send it to the main session. Wait for the answer.
- [ ] Make the alias table and the endpoint with the 3 fields.
- [ ] Give each field the mark of the host rule.
- [ ] Make `variables` a page.
- [ ] Add the golden SDL file, the guide text and the descriptions.
- [ ] Add a conformance test that compares each verb with its field.

## Acceptance
- [ ] The 3 verbs have fields with the same parameter names, the same aliases and the same result.
- [ ] A test fails when a new environment verb has no field.
- [ ] Each field has the mark of the host rule (safe or not safe for an external viewer).
- [ ] No field that runs work is on main before the id of the host rule is on this card.
- [ ] A test shows the decision of the main session for `variables` and a viewer with the trust `external`.