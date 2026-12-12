---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n25g8chgw9ypeta5q2fsz2
  text: 'Closed by the sweep (2026-12-12), DONE (decided): the tool has secretHeaderNames and secretEnvNames with no alias (test theSecretNamesHaveNoAlias, MCPServersCatalogTests.swift:719); the endpoint keeps headerSecrets/envSecrets as name plus value; UNTRUSTED_CLIENT is gone, only a secret value is gated. Open point (tool env is [String], endpoint env is {name value}) moved to card 7pwgsht.'
  timestamp: 2026-12-12T12:03:12.268986+00:00
position_column: done
position_ordinal: fffffffffff980
title: 'The mcpServers tool and its endpoint: the names of the secrets and of env'
---
## Why
- Order of the user (2026-12-07), "All verbs, also work": each operation of a tool has a query or a mutation in the GraphQL endpoint of the same package. It has the same parameter names, the same aliases and the same result. Contract: TestudoApp origin/main f06aadeb, `features/catalog-contract.md`, rule 5 and the paragraph after the first one, and rule 1.
- Source: the audit of 2026-12-07 on Multitool 80cbc5be. Each row below is verified on origin/main 4dca9278. Paths are below `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/`.
- For each difference, the card names the two sides. The main session decides which side changes, unless the contract decides it.

## Different
- `add mcp server`. Tool: `MCPServersToolOperations.swift:124`. Endpoint: `Mutation.addMCPServer` (`MCPServersGraphSchema.swift:63`, input `:198-209`).
  - Tool `secretHeaders` and `secretEnv` (`MCPServersToolOperations.swift:152-153`): names only, and the user gives the values. Endpoint `headerSecrets` and `envSecrets` (`MCPServersGraphSchema.swift:207-208`): a name and a value.
  - `env`: a list of `NAME=value` texts in the tool, a list of objects `{name value}` in the endpoint (`:202`).
  - `headers` and `enabled` are only in the endpoint.
- `edit mcp server`. Tool: `MCPServersToolOperations.swift:181`. Endpoint: `Mutation.updateMCPServer` (`MCPServersGraphSchema.swift:67`, input `:218-229`). The same differences as the add.
- Information: `setMCPServerEnabled` is a separate mutation (`MCPServersGraphSchema.swift:77`). The catalog contract puts enable and disable as `enabled` in the update input. `mcpServers` is not a catalog endpoint, so the contract does not decide this. The main session decides.
- Information: the endpoint refuses each call of a viewer with the trust `external` with `UNTRUSTED_CLIENT` (`MCPServersGraph.swift:170-175`). Other endpoints use `EXTERNAL_CLIENT_READ_ONLY`. The main session decides if this stays.
- Not read by the audit: if the endpoint asks the user for approval as the tool does. Verify it first.
- `mcpServers` has no `GraphQLCatalogConformance` test. `Tests/FoundationModelsMultitoolTests/MCPServersGraphTests.swift:93` calls only `GraphQLEndpointConformance`. Card 01M95X11FDSRW7XBCYESHTRJSG (review) recorded the one-sided names in `MCPServersNameTests`.

## Siblings that read this
- TestudoApp: `Sources/TestudoKit/Library/MCPServerLibrary.swift`, `Sources/TestudoKit/State/MCPServerDraft.swift`, `Sources/TestudoKit/State/ToolsModel+MCPServers.swift` (they send `headerSecrets` and `envSecrets`).
- FoundationModelsACPAgent: `Sources/FoundationModelsACPAgent/RoutedACPAgent.swift:290`, `:711`.

## Work
- [ ] Read the approval path of the endpoint mutations. Write the fact on this card.
- [ ] Send the decisions to the main session: the names of the secrets, the form of `env`, `headers` and `enabled` in the tool, `setMCPServerEnabled`, `UNTRUSTED_CLIENT`. Wait for the answer.
- [ ] Make the decided change. An old name stays as an alias on the two sides (contract rule 3).
- [ ] Put the names and the aliases in the one table `MCPServerNames.swift:29`.
- [ ] Add a conformance test that compares each of the 7 operations with its field.

## Acceptance
- [ ] The add and the edit have the same parameter names and aliases on the two sides, or a stated exception with its reason.
- [ ] No caller breaks: each old name works as an alias.
- [ ] A test fails when a new operation has no field.
- [ ] The TestudoApp files above build before the push.