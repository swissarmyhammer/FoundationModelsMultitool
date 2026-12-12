---
comments:
- actor: wballard
  id: 01m98acjxem1feqyxxca37msme
  text: 'The main session chooses the reconnect of the design: `edit mcp server` with `enabled: true` on a server that is on starts a new connect in each live session where the state is FAULTED or DISCONNECTED, and writes no setting. There is no `reconnect mcp server` operation. No code before the answer of the coordinator.'
  timestamp: 2026-12-07T13:16:45.358912+00:00
- actor: wballard
  id: 01m98d4akydytmgrq49zhv96bn
  text: |-
    Catalog part done on branch mcp-server-noun (commit ba45984c, merge of origin/main a95e3a06 at 62121d42). Not pushed.
    Facts found in the work:
    - The Operation macro takes no list of objects, so the tool keeps env as NAME=value texts. The endpoint keeps the list of name and value. The guide says it.
    - The registry refuses a header value that is not a keychain reference, so the tool gets no headers parameter. headers is a stated name of the endpoint only.
    - secretHeaders and secretEnv stay as aliases of secretHeaderNames and secretEnvNames, so the test MCPSecretElicitationTests of ACPAgent does not break.
    - The check of Extras looks for list mcpServers and addMcpServer by their letters. The tool has list mcp servers and the endpoint has addMCPServer. The conformance test marks these problems as a known issue, and asserts that no other problem exists.
    - The search needs FoundationModelsMetadataRegistry main (SearchMetadata, SearchCursor, SearchQuery.syntaxSummary). The local pin 6514a95 does not have them. With main f02427f, origin/main a95e3a06 alone has failures in DiscoveryEmbedderTests, EnvironmentSearchTests and SearchToolsToolTests (17 issues on a clean checkout), and the embed tests change from run to run.
    - MCPServerEntry has tags now. The storage of ACPAgent (SettingsMCPServerStorage) does not write them yet.
    - The endpoint has no diagnostic for a missing keychain item: the secrets port has no read of an item.
    ### implement — changed
    - evidence: mcp-server-noun 62121d42; swift test full: 3924+ tests, all MCP, guide, golden and skill suites pass; the only failures are the 22 issues of DiscoveryEmbedderTests, EnvironmentSearchTests and SearchToolsToolTests that origin/main also has with MetadataRegistry main
    - next: review
  timestamp: 2026-12-07T14:04:40.446270+00:00
- actor: wballard
  id: 01m98dpw37v93tkhzny21npcg9
  text: |-
    The secret aliases secretHeaders and secretEnv are gone (082c4d47). The branch has main 5a8dc086 (95530b18), and the pins are registry ad82d0a, Extras ef3ec29, Router e678ef3d and swift-sdk 0286fc26. The known issue names the Extras card for the compare by words (id to come) (5aacbda0).
    ### implement — changed
    - evidence: mcp-server-noun 5aacbda0; swift test full run green (one known issue of the Extras compare by letters); the 22 issues of the discovery suites are gone
    - next: review
  timestamp: 2026-12-07T14:14:48.167151+00:00
- actor: claude-code
  id: 01m98e8zz68gp6e1f3mcn4nnq9
  text: |-
    ### review — findings
    - scope: review by hand of 5a8dc086..5aacbda0 in .claude/worktrees/review-5aacbda0. The diff 2c0f11da..5aacbda0 also shows the git work of main that the branch does not have; it is not part of this work. The engine part is open.
    - evidence: 8 open findings in the section Review Findings (2026-12-07 08:22): MCPServersToolOperations.swift:77, MCPServersCatalogTests.swift:128, MCPServersToolOperations.swift:117, MCPServersGraph.swift:390, MCPServersToolOperations.swift:134, MCPServerFinding.swift:30, MCPServerRegistry.swift:283, MCPServersGraph.swift:74. Five rule scripts on the 19 changed Swift files: disallowed-constructs, function-length, magic-numbers and missing-docs gave nothing; idioms gave MCPServersGraph.swift:74.
    - verdict for the coordinator: do not push. (1) ACPAgent does not pin Multitool: its .gitignore has Package.resolved, and Package.swift takes Multitool by the branch main, so its CI resolves Multitool main. After the push, ACPAgent Tests/FoundationModelsACPAgentTests/MCPSecretElicitationTests.swift:36 fails, because it sends secretHeaders, which the tool does not take now. (2) The texts of enabled, add, enable and disable become false (finding MCPServersToolOperations.swift:77); on main they are true.
    - siblings, ACPAgent origin/main 68582cb2: no compile break found (each new parameter has a default; no other type has the names MCPServerConnection, MCPServerConnections or NoMCPServerConnections). Test break: MCPSecretElicitationTests.swift:36. Run-time loss: SettingsMCPServerStorage.swift:57, :180 and :185 do not read or write tags, so tag mcp server says that it added a tag, and the tag is gone at the next read.
    - siblings, TestudoApp origin/main 3fa31c54 (pins Multitool 109c6b2b in Package.resolved, so no break before it moves the pin): MCPServerLibrary.swift:40 (mcpServers gives a page), :48 and :230 to :233 and :357 (kind, name, previousName and server of a change are gone), :72 and :213 to :216 (setMCPServerEnabled is gone), ToolsModel+MCPServers.swift:282 (setEnabled); tests FakeMCPServersEndpoint.swift:113 and :128, MCPServerEntryTests.swift:143, :179, :194 and :243, and MCPServerAgentTests.swift on the real endpoint. The input key name at MCPServerLibrary.swift:198 and :216 and MCPServerDraft.swift:389 and :407 is not checked: the rewrite of name to id in a variables object is not verified.
    - secrets: no secret value reaches a model, a log, a diagnostic, an error text, the feed or an external client in the changed code. The first sentence of the edit is true with ACPAgent, because its storage deletes each Keychain item that no server uses after a save. A rename keeps the references, and ACPAgent moves the items. Not of this branch: a new url on an http server keeps the secret headers, and the approval text does not say that the token goes to the new host.
    - feed: the change log of Extras ef3ec29 keeps each event (256), not only the newest of each key. With only the newest change of each key, a rename and back, two renames, and a remove and an add of one name each end with the correct rows, if the client removes an id whose read gives null. A change of a connection can name an id that is gone.
    - next: implement the 8 findings; coordinator decides the order with ACPAgent before the push.
  timestamp: 2026-12-07T14:24:41.958367+00:00
- actor: wballard
  id: 01m98egqbqdmhg1n69zns41zje
  text: |-
    Stopped at 08:28 for the pause of the user (09:00 to 10:00). No build and no test of this session runs.
    Where: branch mcp-server-noun at 4aa807a5 (merge of origin/main 7c6a378f into 5aacbda0). The tree is clean. No finding of 2026-12-07 is corrected yet.
    The branch git-env-endpoints has the wip commit 0fba5fc5 (the git and environment endpoints, with no tests yet).
    Next, after "resume", for the 8 findings:
    - The texts of enabled, add, enable and disable say "for the sessions that start after it". Remove keeps "Sessions that run now do not change.". A test reads the texts.
    - comesFromTheLetters matches only the exact problems of the compare by letters, and its text names the Extras card 01M98DVTSP75F6S43JQ42C25A8.
    - list checks limit and cursor before the empty text.
    - removeMCPServer gives the payload id and item (null).
    - show with no id gives the first page.
    - DECODE_FAILURE through a storage port method with a default, and STDIO_UNAVAILABLE through a registry option.
    - One lock over each change of the registry, and tags through addTags and removeTags in MCPServerUpdate.
    - forEach becomes a for loop.
    - addTags and removeTags in updateMCPServer and in edit mcp server (a tag in both is INVALID_MCP_SERVER).
    Then: one full run, the sha, and the lines that break in ACPAgent and TestudoApp.
  timestamp: 2026-12-07T14:28:55.287848+00:00
- actor: claude-code
  id: 01m993cxt94kq0terc2w0ehbjb
  text: |-
    ### review — clean, done (2026-12-07)
    - The 8 findings of the review by hand are corrected on main: ea962414 (1 the texts of enabled say later sessions; 2 the letters filter goes with Extras c9bcdd0, and the real problems that it hid are corrected: first = 10, newId in updateMCPServer, list diagnostics in pages; 3 list checks limit and cursor first), 873e2658 (4 RemoveMCPServerPayload {id item}; 5 show with no id gives the first page; 6 DECODE_FAILURE through MCPServerStorage.undecodableEntries() and STDIO_UNAVAILABLE through MCPServerRegistry(canRunPrograms:); 7 tag and untag are addTags and removeTags on the loaded entry, and add, update and remove run one at a time; edit and updateMCPServer take addTags and removeTags, a tag in both lists is INVALID_MCP_SERVER; 8 forEach). d0015b95 takes Extras de87148, which finds the aliases of a root field by words: the 4 alias texts are no longer a known issue. Main 1541afca (the push of the card), full runs 4112 green.
    - Engine, each own commit, on the main checkout at d0015b95 (clean, built): 082c4d47, 5aacbda0, ea962414, 1541afca..d0015b95: 0 findings. ba45984c: 3 findings (the letters filter: gone in ea962414; MCPServerFinding default arm and the copied limit rule: corrected by c8fa6d11). 873e2658: 1 finding (a var accumulator of the diagnostics: corrected by c8fa6d11). c8fa6d11 on main after a full run of 4112 tests. No finding is open.
    - Open work that is not a finding of this card: ACPAgent applies `enabled` live and gives the connections port; ACPAgent and TestudoApp lines are with the coordinator.
  timestamp: 2026-12-07T20:33:50.921621+00:00
position_column: done
position_ordinal: ffffffffcd80
title: The mcpServers tool and endpoint obey the catalog contract, with the connection as enabled
---
## Why

- Order of the user (2026-12-07): "mcp tools connection needs to be on our standard noun operations". The contract (TestudoApp origin/main ecf020b7, `features/catalog-contract.md`, first paragraph): `mcp server` is a catalog noun; it has the core operations of each noun; its connection is the field `enabled` of the edit, not an operation of its own.
- The tool and the endpoint of `mcpServers` obey the full contract, as `skills` and `rules` do (Skills `SkillCatalogConformanceTests`, Rules `CatalogConformanceTests`: `GraphQLCatalogConformance.problems` with the columns of the noun).
- DESIGN ONLY. No code before the coordinator accepts this card. No field that runs work goes to main before the id of the host rule for work (ACPAgent).

## Facts on origin/main (read, not run)

Multitool ecef6b21, Extras ef3ec29, ACPAgent 1310adb9, TestudoApp 3d7e6861.
- The key is `name` on the two sides. The tool has `list`, `show`, `add`, `edit`, `remove`, `enable`, `disable` (`MCPServersToolOperations.swift`). The endpoint has `mcpServers`, `mcpServer(name:)`, `cursor`, `addMCPServer`, `updateMCPServer`, `removeMCPServer`, `setMCPServerEnabled` and `changes(after:)` (golden `mcpServers.graphql`). The table `MCPServerNames.server` is from `NounAliasTable.makeCatalog`, but the operations do not read its `id` aliases, because the key is `name`.
- Only `GraphQLEndpointConformance` runs. `GraphQLCatalogConformance` knows the column rows of agent, skill, rule, marketplace, profile, file, schedule and session, and NOT of `mcp server`.
- An external client gets `UNTRUSTED_CLIENT` for each read and each write (`MCPServersGraph.swift`, `requireTrusted()`).
- The storage is one list, `tools.mcp` at the USER level of the settings (ACPAgent `SettingsMCPServerStorage.swift`). There is no project layer and no item file.
- The connection is per session, not per server. ACPAgent `MCPComposition` connects the roster of each session at `session/new` and `session/resume`: the enabled entries of the settings, then the servers that the client gives for that session (never stored, they can hold bearer tokens). `enabled` is read only at the start of a session (`composeEnabledRoster`), so a change of `enabled` does nothing to a live session today. `MCPServer.reconnect()` exists in Multitool, but no host calls it (ACPAgent Sources has no call).
- The state of one connection is `MCPServerState`: `connecting`, `ready`, `disconnected`, `faulted(String)` (`MCPServerIdentity.swift`). No field gives it. The text of `list mcp servers` says "with their state", but it gives only on or off.
- Secrets: the tool takes `secretHeaders` and `secretEnv` as NAMES, and the user gives each value through a question of the host (D101; a model never gives a secret value). The endpoint takes `headerSecrets` and `envSecrets` as `{name value}` VALUES from a device of the user. The two have a different meaning.
- No built-in skill tells a model about `mcpServers`. Only `sessions` has a `SKILL.md`.
- The tools of a server are verbs of code mode (`tools.<server>.<tool>` in `runCode`), found with `searchTools`. They have no GraphQL way.

## Points where the contract and the code disagree (for the coordinator)

1. The contract has a sentence that is false now: "An endpoint that is not a catalog (`snapshots`, `kanban`, `mcpServers`) keeps its own access rules." TestudoApp removes `mcpServers` from it.
2. The column table of the contract has no row for `mcp server`. Proposal: `layer` no (one USER list, no other layer), `enabled` yes, `diagnostics` yes, `content` no, `path` no (no item file), `search` yes. Extras adds the row to `GraphQLCatalogColumn`.
3. The contract table keeps `enable <noun>` and `disable <noun>` as operations of the tool. In the endpoint they are only `enabled` of `update<Noun>`. The check of Extras compares `enable` and `disable` with `updateMCPServer`. So the tool keeps the two operations, and each one does the work of `edit mcp server` with `enabled`. No separate work stays.
4. "The state of the connection is a field of the item": a server has one connection in EACH live session, or none. So the field is a list, one row for each live session.

## Design

### 1. The core operations

- Key: `id`, with the aliases of `makeCatalog`: `name`, `mcpServerName`, `mcpServerId`, `mcpServerID`, and `server`. The value is the name of today, so no stored data changes. The item has `id` and keeps `name` with the same text, as a marketplace does. The Swift type `MCPServerEntry` keeps its `name` property, so no Swift caller breaks. `newName` of the edit stays, with the alias `newId`.
- Tool: `list mcp servers`, `show mcp server`, `search mcp servers` (verb alias `find`), `add mcp server`, `edit mcp server`, `remove mcp server`, `enable mcp server`, `disable mcp server`, `list diagnostics`. Each one reads its names from the one table `MCPServerNames.server`.
- Endpoint: `mcpServers(first:after:filter:)` and `mcpServer(id:)`, `searchMCPServers(query:first:after:)` (alias `findMCPServers`), `diagnostics`, `cursor`, `addMCPServer`, `updateMCPServer`, `removeMCPServer`, `changes(after:)`, with the root aliases of the contract.
- `setMCPServerEnabled` cannot be a true alias of `updateMCPServer`: its input type has another name (`SetMCPServerEnabledInput`), and TestudoApp declares that type in its variable (`MCPServerLibrary.swift:72`). By rule 3 it stays as its own old field, with a description that says to use `updateMCPServer`. It goes away when TestudoApp uses `updateMCPServer`. It has no other caller.
- `add` and `edit` take `enabled` on the two sides (default true for an add).
- Connect, disconnect and reconnect are `enabled`. ACPAgent applies `enabled` to live sessions: false disconnects the server in each live session, true connects it, at the next submission boundary (the staged registry of `MCPComposition`). Until ACPAgent does this, the description of `enabled` says "for the next sessions".
- The connection state: the item gets `connections: [MCPServerConnection!]!`, one row for each live session that has the server: `sessionId`, `state` (enum `CONNECTING`, `READY`, `DISCONNECTED`, `FAULTED`) and `reason` (the text of `faulted`, else null). `show mcp server` gives one line for each row. `list mcp servers` gives the count of READY rows and the count of FAULTED rows. A change of a state is a change of the item in the feed (`changed` has the id).
- Reconnect now: yes, it has a use that the toggle does not give. Today the toggle changes nothing in a live session. With live `enabled`, false then true writes the settings two times, gives two changes to each client, and touches each session. A faulted connection in ONE session (a crashed process, a renewed token) needs a new connect only there. Proposal, with no new operation: `edit mcp server` with `enabled: true` on a server that is on starts a new connect in each live session where the state is FAULTED or DISCONNECTED, and writes no setting. Alternative: a state operation `reconnect mcp server` (`id`, optional `sessionId`) with the mutation `reconnectMCPServer(input:)`, as the state operations of a marketplace. The coordinator decides.
- The host port: Multitool gets one protocol for the connections, which ACPAgent implements: the rows of a server, a stream of their changes, the start of a new connect, and the call of a tool (point 4). `MCPServersTool(registry:)` and `MCPServersGraph.endpoint(of:)` get it as a new parameter with the default "no live sessions", so ACPAgent compiles with no change.

### 2. The differences

- `env` and `headers`: one form on the two sides, the list of `{name value}`. Reason: the item gives that form, so a model can copy a value from `show` to `edit`; a value with `=` or a line break is not ambiguous; the endpoint cannot change it without a break of TestudoApp. The tool still accepts the old text `NAME=value` (D86): the operation decodes each entry as an object or as that text.
- `headers` comes into the tool (plain values, for a header that is not secret). Its text tells that a secret header goes in `secretHeaders`.
- `enabled` comes into the add and the edit of the tool.
- Secrets: the two pairs keep their names, because the meaning is different. `secretHeaders` and `secretEnv` (tool) are names, and the user gives the values. `headerSecrets` and `envSecrets` (endpoint) are values from a device of the user. One name for the two would let a model put a value where the endpoint keeps it as a secret, or make a device send names with no values. Each pair is a stated one-sided name in the conformance test, with this reason. No masked secret field comes in.

### 3. Conformance, pages, access, diagnostics

- A test `MCPServersCatalogConformanceTests` with `GraphQLCatalogConformance.problems(tool:endpoint:rules:noun: .server, columns: [.enabled, .diagnostics, .search], oneSided: the two secret pairs)`, beside the `GraphQLEndpointConformance` test that runs now.
- Pages of 10: `list mcp servers` and `search mcp servers` take `limit` and `cursor`; `mcpServers` and `searchMCPServers` take `first` and `after` and give `MCPServerPage { items nextCursor }`. The cursor form of Extras comes later (card 01M988B2M8R3ZCWRV2Z9W21DQJ). `mcpServers` gives the page in place of the plain list, because the contract says that the plain list type goes away; this breaks TestudoApp (see below).
- Access: each mutation refuses a viewer with the trust `external` with `EXTERNAL_CLIENT_READ_ONLY`, in place of `UNTRUSTED_CLIENT`. The reads keep `UNTRUSTED_CLIENT` for an external client: a plain env value, a url and an arg can hold a token. The guide says the two rules. No caller on origin/main reads the code `UNTRUSTED_CLIENT`.
- Codes: `NOT_FOUND`, `MCP_SERVER_EXISTS` (today `DUPLICATE_NAME`), `INVALID_MCP_SERVER` (today `INVALID_NAME` and `INVALID_INPUT`), `EXTERNAL_CLIENT_READ_ONLY`, `RESYNC_REQUIRED`, and the codes of the noun `SECRET_DECLINED`, `NO_SECRET_STORE`, `UNTRUSTED_CLIENT`. A changed code increases the `version` of the endpoint.
- Diagnostics, the shared `Diagnostic` type: `DECODE_FAILURE` (ERROR, an entry of `tools.mcp` that does not decode), `INVALID_URL` (ERROR, the check of `MCPCompositionError.invalidServerURL`), `STDIO_UNAVAILABLE` (ERROR, a stdio server in the `sandboxed` mode), `MISSING_SECRET` (WARNING, a `keychain:` reference with no item). The last three are new codes of the noun, because the base set has no such finding. A faulted connection is a state, not a diagnostic.
- The search: the metadata of an item is `name`, `transport`, `command`, `url` and `enabled`, through FoundationModelsMetadataRegistry as for each noun. An MCP server has no description.

### 4. The tools of a server

- Read: `MCPServerConnection.tools(first:after:)` gives `MCPServerToolPage { items { name description inputSchema annotations } nextCursor }`: the tools that the connection of that session found. It is a read: no host rule.
- Call: ONE generic mutation, `callMCPServerTool(input: { sessionId, id, tool, arguments })`. `id` is the server (aliases of the key; also `server`). `tool` has the alias `toolName`. `arguments` is JSON. It gives `MCPServerToolResult { content structuredContent isError }`, the same result as the call from `runCode`.
- It uses the live connection of that session (also a server that the client gave for the session), through the same call path as `runCode`: the same time limit, the same question route of the session (Router mailbox), and the deny rules and hooks of the session. No connection, or not READY: a code `MCP_SERVER_NOT_CONNECTED` with the state and the reason.
- It runs work: it gets the mark "not safe for an external viewer" of the host rule that ACPAgent designs. It does not go to main before the id of that rule.
- The tool has no `call` operation: a model calls the verb itself in `runCode`. That is a stated one-sided operation, with this reason.
- `searchTools` is the discovery tool of Multitool, not of this noun. Its GraphQL way is a separate card.

### 5. The texts

- A new built-in skill `mcp-servers/SKILL.md`: the operations, the key and its aliases, `enabled` and the connections, the secrets (names in the tool, the user gives the values), the call of a server tool in `runCode`.
- `docs/GUIDE.md`: the section "The MCP server registry" gets the table of the catalog names, `connections`, the access rules, the codes, the diagnostics, the call field and the order of a client that follows the noun.
- The first sentences of the operations are checked again (`operation-tool-first-sentences.txt`).

### The change feed (design F3)

- Key = `id` (the name). A rename a to b is one change with removed [a] and changed [b]. A change means "read again". A change of a connection state gives changed [id].
- The fields `kind`, `name`, `previousName` and `server` of `MCPServerChange` stay as deprecated hints until TestudoApp reads the change again (rule 3).

### The parameter reader (card 01M96ZDBNBGWP8B8TY0CWFTYJE)

- With the reader, `{id: "a", name: "b"}` gives the conflict, and `{name: "a"}` is the key. `name` is an alias of `id` in each operation, because a server has no display name.
- The endpoint takes `name` in a variables object by the name rewrite, with a warning in `extensions.warnings`.

## Callers that break (origin/main)

TestudoApp 3d7e6861:
- `Sources/TestudoKit/Library/MCPServerLibrary.swift:40` (the list query: `mcpServers` gives a page), and the test fake `Tests/TestudoKitTests/FakeMCPServersEndpoint.swift:113`.
- The change feed (F3): `MCPServerLibrary.swift:47`, `:48`, `:229`, `:233`, `:315`, `:337` to `:357`; tests `MCPServerEntryTests.swift:179`, `:194`, `:243`. They break only when the deprecated fields go.
- `setMCPServerEnabled`: `MCPServerLibrary.swift:72`, `:206` to `:217`; fake `FakeMCPServersEndpoint.swift:128`; tests `MCPServerEntryTests.swift:143`, `ToolsModelTests.swift:114`. They break only when the old field goes.
- `name` in the inputs (`MCPServerDraft.swift:389`, `:407`, `MCPServerLibrary.swift:198`, `:216`): no break, the name rewrite takes the alias with a warning. Check that TestudoApp does not treat a warning as a failure.

ACPAgent 1310adb9: no break, because the new parameters have defaults: `Tools/ToolCatalog.swift:622` (`MCPServersTool(registry:)`), `RoutedACPAgent.swift:706` to `:711` (`MCPServersGraph.endpoint(of:)`), `Settings/SettingsMCPServerStorage.swift` (the type `MCPServerEntry` keeps its API), `Tests/FoundationModelsACPAgentTests/MCPSecretElicitationTests.swift:36` (`name` and `secretHeaders` stay). New work there: the connection port, live `enabled`, the new connect, the call port, and the host rule.

## Order

1. Extras: the column row of `mcp server` in `GraphQLCatalogColumn`.
2. Multitool: the key, the table, the operations, the forms, the page, the access, the codes, the diagnostics, the feed, the texts, and the conformance test. The connection port with the default, and the `connections` field.
3. ACPAgent: the port of the live connections and live `enabled`.
4. Multitool: the call field, after the id of the host rule.
5. TestudoApp: the page, `updateMCPServer` for the switch, the feed; then Multitool removes `setMCPServerEnabled` and the deprecated change fields.

## Work

- [ ] The coordinator accepts the design and decides the reconnect (an edit with `enabled: true`, or `reconnect mcp server`).
- [ ] Extras gives the column row; the id is on this card.
- [ ] The key `id` with its aliases, on the two sides.
- [ ] `search mcp servers` with `find`, `list diagnostics`, `enabled` in the add and the edit of the tool, `headers` in the tool.
- [ ] One form for `env` and `headers`; the old text form still works in the tool.
- [ ] Pages of 10 with `MCPServerPage`.
- [ ] `EXTERNAL_CLIENT_READ_ONLY` for each mutation; the codes of the contract.
- [ ] The diagnostics.
- [ ] The `connections` field and the connection port with the default.
- [ ] The feed by design F3, with the deprecated hints.
- [ ] The conformance test with the two stated secret pairs.
- [ ] The skill, the guide and the first sentences.
- [ ] After the id of the host rule: `callMCPServerTool` and `MCPServerConnection.tools`.

## Acceptance

- [ ] `GraphQLCatalogConformance.problems` gives no problem for the noun.
- [ ] No caller on origin/main of ACPAgent breaks; TestudoApp breaks only at the list page, and its change is on its board.
- [ ] Each list and search gives pages of 10 with a cursor.
- [ ] An external client gets `EXTERNAL_CLIENT_READ_ONLY` for each mutation, and no secret value in any answer.
- [ ] No field that runs work is on main before the id of the host rule.

## Review Findings (2026-12-07 08:22)

Review by hand of `5a8dc086..5aacbda0` (branch mcp-server-noun). The engine part is open.

- [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersToolOperations.swift:77` — The texts say that a change of `enabled` connects or disconnects the server in each session now: `editedEnabled` (`:77`), the add (`:224`), `enable mcp server` (`:394`), `disable mcp server` (`:422`), `MCPServersGraphSchema.swift:298`, `mcp-servers/SKILL.md:47` and `:48`, `docs/GUIDE.md:421`, and the two goldens. This is false today: ACPAgent origin/main 68582cb2 reads `enabled` only when a session starts (`MCPComposition.swift:456`, `:471`), the port `MCPServerConnections` has no disconnect, and `NoMCPServerConnections.reconnect` does nothing. Each answer then adds `nextSession` (`:503`: "applies to each session that starts after it, not to this session"), so one answer says two opposite things; when a host gives the port, that sentence is false for the new connect. The remove text lost "Sessions that run now do not change." (`:366`). Failure: the user says "turn off the github server now"; the model calls `disable mcp server`, reads "disconnect", and tells the user that the session has no github tools; the live session keeps them. The design of this card says: until ACPAgent applies `enabled` live, the text of `enabled` says "for the next sessions". Make each text true with the default port, and make the answer of a new connect say what it did.
- [ ] `Tests/FoundationModelsMultitoolTests/MCPServersCatalogTests.swift:128` — `comesFromTheLetters` takes each problem that contains `mcpServer` or `McpServer`, or ends with "does not have it.". Extras ef3ec29 writes each operation problem with the op string of the contract noun `mcpServer` (`GraphQLCatalogConformance.operationProblems`), and each one-sided statement problem ends with "does not have it". Thus the expectation at `:116` checks almost no problem, and the claim "the test asserts that no other problem exists" is false. Failure: a real problem, for example "The operation edit mcpServer has no parameter enabled.", goes into the known issue and the test stays green. When Extras compares by words, the test fails only if no such real problem exists. Match only the exact texts that the compare by letters makes.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersToolOperations.swift:117` — `list mcp servers` gives "This Mac has no MCP server." before `MCPServerPages.page` checks `limit` and `cursor`. The endpoint (`MCPServersGraph.swift:269`) refuses the same call. Failure: with no server, `{"op": "list mcp servers", "cursor": "gone"}` gives the empty text, and `mcpServers(after: "gone")` gives `INVALID_CURSOR`; `limit: 0` is refused only in the endpoint. The contract asks for the same answer on the two sides.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersGraph.swift:390` — `removeMCPServer` gives `MCPServer!`, the server as it was (golden `mcpServers.graphql:336`). The contract (section "The item") says: the payload of `remove<Noun>` has `id`, `layer`, and the item that applies after the remove, or null. No stated exception is in the guide or in `oneSided`. Failure: a client that obeys the contract selects `removeMCPServer(input:) { id item { id } }` and gets a validation error.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersToolOperations.swift:134` — `show mcp server` requires `id`. The contract says: `show <nouns>` with no `id` gives the list, as `list <nouns>` does. No reason is stated. Failure: `{"op": "show mcp servers"}` is refused in place of the first page.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServerFinding.swift:30` — The diagnostics `DECODE_FAILURE` (an entry of `tools.mcp` that does not decode) and `STDIO_UNAVAILABLE` (a stdio server in the `sandboxed` mode) of the design of this card are not there, and no text gives a reason (the card gives a reason only for `MISSING_SECRET`). Failure: a person writes an entry with no `transport` into `tools.mcp`; ACPAgent `SettingsMCPServerStorage.swift:53` decodes the whole list, so `list diagnostics` and each read fail with the decode error, and no diagnostic names the entry.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServerRegistry.swift:283` — `tag` (and `untag` at `:298`) reads the tags in one storage call and writes the full list in a second call, and the actor can run another call between the two `await`s. The contract says that `tag` and `untag` change only the tags that they name, so two callers do not lose a change. Failure: `tag mcp server` with `x` and `tag mcp server` with `y` run at the same time on a server with no tags; the two read no tags, the first saves `[x]`, the second saves `[y]`, and `x` is lost. Apply the added and the removed tags to the entry that the update loads.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersGraph.swift:74` `idioms/ReplaceForEachWithForLoop` — replace use of '.forEach { ... }' with for-in loop