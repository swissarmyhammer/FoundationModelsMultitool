---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9fvqr2qab770ctjgqwgscq5
  text: 'STALE: the surface of 2026-12-08 decides that MCP server tools are FOUND only (searchTools, then runCode), with no GraphQL field.'
  timestamp: 2026-12-10T11:34:37.911940+00:00
position_column: done
position_ordinal: ffffffffffae80
title: The tools of a connected MCP server are available through GraphQL
---
## Why
- Order of the user (2026-12-07), "All verbs, also work": each operation of a tool has a query or a mutation in the GraphQL endpoint of the same package. It has the same parameter names, the same aliases and the same result. A verb that runs work is a mutation, and the endpoint refuses a viewer with the trust `external` for it. Contract: TestudoApp origin/main f06aadeb, `features/catalog-contract.md`, rule 5 and the paragraph after the first one. Rule 5 names the MCP server verbs.
- A decision of the user (2026-12-07): work that a person starts through GraphQL gets the same checks as the tool call (deny rules and hooks). An external viewer gets no mutation that runs work.
- Today a GraphQL mutation does not go through the permission path of a tool call. FoundationModelsACPAgent designs ONE host rule in its tunnel, with FoundationModelsExtras. A mark on each field from the package drives the rule: the host refuses the field unless the mark says that it is safe for an external viewer.
- The design of the fields can start now. No field that runs work goes to main before the id of that host rule is known. Each field gets the mark when its shape is known.
- The audit of 2026-12-07 (Multitool 80cbc5be): each tool of a connected server (`tools.<server>.<tool>`) has no field. The `mcpServers` endpoint is the registry of the servers, not the calls. Verified on origin/main 4dca9278.

## The facts
- `Sources/FoundationModelsMultitool/Capabilities/MCP/MCPTool.swift:60`: `MCPTool` is a plain tool for each tool of a server. Its arguments are `GeneratedContent` from the schema of the server. It sends them to `MCPServer.call(name:arguments:)` and renders the answer with `ToolContentRenderer`. The server checks the call; `isError` reaches the model in band.
- The count of the verbs is not fixed. Each server decides its tools, and the server decides if a tool reads or writes.
- The `mcpServers` endpoint refuses each call of a viewer with the trust `external`, also a query, with `UNTRUSTED_CLIENT` (`MCP/Registry/MCPServersGraph.swift:170-175`). The other endpoints use `EXTERNAL_CLIENT_READ_ONLY`.

## Design first
Send the design to the main session before code. The main session sends it to the coordinator. The design gives:
- The shape. A field for each tool needs a schema that changes when a server connects. One mutation (for example a call with the server, the tool and the arguments as JSON) and one query for the tools of a server is another way. The main session decides.
- The result: the same content as the tool gives, and `isError`.
- A question from the server (elicitation). The tool sends it through `ToolContext.elicit`. The design says what the field does with no tool context.
- The trust rule: each call is a mutation that runs work, so it refuses `external`. The mark of the host rule is "not safe for an external viewer".
- The list of the tools of a server is a list: the page form of the endpoint pages card.

## Siblings that read this
- FoundationModelsACPAgent `Sources/FoundationModelsACPAgent/RoutedACPAgent.swift:290`, `:711` (`mcpServersEndpoint`) and `Agent/GraphQLTunnel.swift:220`.
- TestudoApp `Sources/TestudoKit/Library/MCPServerLibrary.swift`, `Sources/TestudoKit/State/ToolsModel+MCPServers.swift`.
- FoundationModelsExtras: the field mark of the host rule.

## Work
- [ ] Write the design and send it to the main session. Wait for the answer.
- [ ] Wait for the id of the host rule before a field that calls a tool goes to main.
- [ ] Make the fields, with the mark of the host rule.
- [ ] Add a test over the scripted test server: a call through GraphQL gives the same content and `isError` as the tool.
- [ ] Add the golden SDL file, the guide text and the descriptions.

## Acceptance
- [ ] Each tool of a connected server can be called through GraphQL with the same arguments and the same result as the tool.
- [ ] Each field has the mark of the host rule (safe or not safe for an external viewer).
- [ ] No field that runs work is on main before the id of the host rule is on this card.
- [ ] A call through GraphQL goes through the same checks as the tool call (deny rules and hooks). A test with a deny rule proves it.
- [ ] A call refuses a viewer with the trust `external`.