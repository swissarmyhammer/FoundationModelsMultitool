---
depends_on:
- 01MA5RZZGH0BXB5WH63DA255MT
position_column: todo
position_ordinal: '8e80'
title: 'No nil with meaning: MCP, web and ask (N47-N55)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

The scope is runtime structures only. Configuration types and raw `@Generable` input that is resolved at the boundary are left out. Each item: where it is, what `nil` means, the enum that replaces it, and where the value is resolved. There are 58 items, covering about 290 fields; sections N56-N58 are the bulk patterns. Line numbers are as of commit 4baf06a0.

### Conflicts for the user to decide before the fix
- GraphQL nullable OUTPUT fields (N26, N38, N48, N57) are a published schema contract. The enum must still encode to `null`, or the user changes the schema.
- JSON Schema bounds (N50) follow JSON Schema, where a missing bound means unbounded.
- `@Generable` result types (N56): it is not yet checked whether they can hold an enum with associated values.

## Items (from ^4zxajyy, verbatim)

- [ ] **N47.** `MCPServer` runtime state:
  - `callTimeout` (MCPServer.swift:180; use MCPServer+Call.swift:504) → `TimeLimit`.
  - `identity` (:217) → `ConnectionHistory { case neverConnected; case connected(ServerIdentity) }`.
  - `currentClient` (:131) and `transportFactory` (:269).
  - The attempt `transport`/`client`/`failure` (MCPServer+ClientLifecycle.swift:95, 99; MCPServer+Connection.swift:694, 698) → `AttemptPhase`.
  - `DropObservingTransport` `requestID`/`refusal` (:184, :188).
  - `StdioServerProcess` `pid` (:908) → `ProcessSlot`, and `ledger` (:965) → `HostService`.
  - `MCPSessionConnections.transports` (:109) → `HostService`.
- [ ] **N48.** MCP output records:
  - The state `reason` (MCPServersGraphTypes.swift:50) → `ServerState … case fault(reason:)`.
  - `command`/`url` (:77, :86) → `Transport { case stdio(command:); case http(url:) }`.
  - `trashID`/`trashedAt` (:101, :104) and `MCPServersPages.trash` (:121; use MCPServersPages.swift:148) → `Liveness { case live; case trashed(id:, at:) }`.
  - The schema conflict applies.
- [ ] **N49.** Trash selections carried into the work:
  - MCP restore `trashID` (`nil` = newest) and empty-trash `ids` (`nil` = all) (MCPServersGraphTypes.swift:411, 417; use MCPServerRegistry.swift:716).
  - Sessions empty-trash `ids` (SessionsGraphTrash.swift:35, use :109; SessionsToolTrashOperations.swift:90).
  - Enums: `TrashSelection { case all; case ids([ToolkitID]) }` and `RestorePick { case newest; case record(ToolkitID) }`.
- [ ] **N50.** JSON Schema mirrors: `SchemaConverter` `case numericRange(minimum: Decimal?, maximum: Decimal?)` and `case count(minimum: Int?, maximum: Int?)` (:122, :137), and `BoundParameter.maximum` (Files/BoundParameter.swift:31).
  - `nil` means unbounded.
  - Enum: `Bound<T> { case unbounded; case at(T) }`.
  - Conflict: JSON Schema.
- [ ] **N51.** `WebSearchQuery` (Web/Providers/SearchProviderAdapter.swift:88-94): `count`, `freshness`, `site`, and the provider's `maximumCount` (:245).
  - Use: BraveAPIProvider.swift:123; SearchProviderSupport.swift:313.
  - Enums: `ResultCount { case providerDefault; case exactly(Int) }`, `Freshness { case any; case within(SearchFreshness) }`, `SiteFilter { case allHosts; case host(String) }`.
  - Resolve in `Search.call` and the search op.
- [ ] **N52.** Fetch `PageRequest.maxCharacters` (Fetch.swift:344).
  - `nil` means the whole text.
  - Enum: `CharacterLimit { case whole; case most(Int) }`.
  - Resolve in `Fetch.call`.
- [ ] **N53.** `stoppedAtByteLimit` (WebFetcher.swift:56, 296, 341; WebPageReader.swift:87; use Fetch.swift:326).
  - Enum: `BodyCompleteness { case whole; case stoppedAt(bytes:) }`.
  - The result `notes` (Search.swift:84; Fetch.swift:126; WebToolSearchOperation.swift:35) become arrays that are never optional.
- [ ] **N54.** `WebSearchChainError` `case keyNotSet(variable: String?)` (WebSearchChain.swift:474).
  - Enum: `KeySource { case unnamed; case variable(String) }`.
- [ ] **N55.** Ask `requestedSchema` (AskToolFormOperation.swift:67; use :90).
  - Enum: `AnswerForm { case free; case form(schemaJSON: String) }`.