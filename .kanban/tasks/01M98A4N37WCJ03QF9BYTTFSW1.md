---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m98dt74y5atkrdx8v17s1qaf
  text: |-
    **Design of the web endpoint (design only, no code; Multitool origin/main 2c0f11da)**

    The endpoint: `web`, scope `server`, given by the web capability in `graphQLEndpoints`. One alias table `WebNames` (contract rule 2) through the parameter reader (card 01M96ZDBNBGWP8B8TY0CWFTYJE).

    Query or mutation: both are mutations, with the mark "not safe for an external viewer". Reasons: each call goes to the network with the keys of the user (a cost and a quota), and `fetch` can reach an address that only this Mac reaches (a local service, a private network). An external client must not use the Mac as a proxy. A mutation refuses `external` with `EXTERNAL_CLIENT_READ_ONLY`. Both wait for the id of the host rule.

    The fields:
    - `Mutation.searchWeb(input: {query, count, freshness, site})`, aliases `search` and `findWeb` (`find` is the universal alias of `search`). Result `WebSearchResult`: the `SearchResult` of the tool (`provider`, `results` of `WebHit`, `notes`, `correction`). Not a page: no provider gives a cursor, and each call costs. A stated exception of the page rule: `count` stays, with no `first` and no `after`. The maxima of the providers stay those of the tool.
    - `Mutation.fetchPage(input: {url, format, offset, maxCharacters})`, alias `fetch`. Result `WebPage`: the `FetchResult` (`url`, `status`, `contentType`, `title`, `content`, `totalCharacters`, `nextOffset`, `notes`, `correction`). One text with an offset: no page.

    Error codes: the same `correction` in the result as the tool; `EXTERNAL_CLIENT_READ_ONLY` for an external client; the codes of the toolkit for a wrong document.

    The keys: the field uses the same provider chain and keys as the tool, and no result has a key. A test checks that no field of the schema and no answer holds a key.

    What the host must give: nothing new beyond the web context of the tool; the host rule applies the deny rules and hooks of the tool call to the mutation. The host rule of ACPAgent reads one mark on each field: "safe for an external viewer" or "not safe". No field with the mark "not safe" goes to main before the id of that rule.
  timestamp: 2026-12-07T14:16:37.790584+00:00
- actor: claude-code
  id: 01m9n24crda7b2z44cm6434192
  text: 'Closed by the sweep (2026-12-12), OBSOLETE: step 5 made web a tool-only noun on purpose. Web/WebTool.swift:12 "the web has no GraphQL group"; operations state exposure: .tool; shown as tools.web.search and tools.web.read; search web pages with limit and cursor.'
  timestamp: 2026-12-12T12:02:35.917465+00:00
position_column: done
position_ordinal: fffffffffff280
title: The web verbs have a GraphQL endpoint
---
## Why
- Order of the user (2026-12-07), "All verbs, also work": each operation of a tool has a query or a mutation in the GraphQL endpoint of the same package. It has the same parameter names, the same aliases and the same result. A verb that runs work is a mutation, and the endpoint refuses a viewer with the trust `external` for it. Contract: TestudoApp origin/main f06aadeb, `features/catalog-contract.md`, rule 5 and the paragraph after the first one. Rule 5 names the web verbs.
- A decision of the user (2026-12-07): work that a person starts through GraphQL gets the same checks as the tool call (deny rules and hooks). An external viewer gets no mutation that runs work.
- Today a GraphQL mutation does not go through the permission path of a tool call. FoundationModelsACPAgent designs ONE host rule in its tunnel, with FoundationModelsExtras. A mark on each field from the package drives the rule: the host refuses the field unless the mark says that it is safe for an external viewer.
- The design of the fields can start now. No field that runs work goes to main before the id of that host rule is known. Each field gets the mark when its shape is known.
- The audit of 2026-12-07 (Multitool 80cbc5be) found no endpoint for the web. Verified on origin/main 4dca9278: the folder `Capabilities/Web` has no graph file.

## Design first
Send the design to the main session before code. The main session sends it to the coordinator. The design gives:
- Query or mutation for each verb. The two verbs read the network. The contract names the web verbs in its list of operations that run work. The main session decides. A mutation refuses `external`.
- The keys of the providers: the field uses the same provider and keys as the tool, and never gives a key in a result.
- The one alias table of the noun (contract rule 2; card 01M96ZDBNBGWP8B8TY0CWFTYJE).
- `search` is a search: the page form of the endpoint pages card, if the providers permit a cursor (the pagination audit did not decide this), and the alias `find` (card of the alias `find`).

## The verbs
Paths are below `Sources/FoundationModelsMultitool/Capabilities/`. Each line gives the parameters, then the arguments type and the call.
- `search`: `query`, `count`, `freshness`, `site`. `Web/Search.swift:23`, `:217`. The count is the default of the provider; maxima 20 (Brave API, Tavily), 100 (Exa), 1024 (Kagi) (`Web/Providers/SearchProviderAdapter.swift:230`, `:276`). No cursor.
- `fetch`: `url`, `format`, `offset`, `maxCharacters`. `Web/Fetch.swift:37`, `:354`. One page of text with a character offset, not a list.

## Siblings that read this
- FoundationModelsACPAgent `Sources/FoundationModelsACPAgent/Agent/GraphQLTunnel.swift:220` publishes each endpoint of a tool, and it gets the host rule.
- FoundationModelsExtras: the field mark of the host rule, the conformance check.
- TestudoApp: no reader on origin/main.

## Work
- [ ] Write the design and send it to the main session. Wait for the answer.
- [ ] Make the alias table and the endpoint with the 2 fields.
- [ ] Give each field the mark of the host rule.
- [ ] Add the golden SDL file, the guide text and the descriptions.
- [ ] Add a conformance test that compares each verb with its field.

## Acceptance
- [ ] The 2 verbs have fields with the same parameter names, the same aliases and the same result.
- [ ] A test fails when a new web verb has no field.
- [ ] Each field has the mark of the host rule (safe or not safe for an external viewer).
- [ ] No field that runs work is on main before the id of the host rule is on this card.
- [ ] A field that runs work goes through the same checks as the tool call (deny rules and hooks). A test with a deny rule proves it.
- [ ] A mutation refuses a viewer with the trust `external`.
- [ ] No result gives the key of a provider.