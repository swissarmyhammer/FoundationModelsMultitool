---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bdzcd5k4912tcm90wxpgpv
  text: 'Extras (2026-12-08): `GraphQLCatalogGroup.owner: String` (the Swift package name) comes in Extras'' next main-tree batch. It defaults to "" during the move, with a group-check diagnostic for an empty owner, so no package breaks. Our groups (sessions, mcpServers, files, snapshots, git, environment) state `owner: "FoundationModelsMultitool"` when it lands.'
  timestamp: 2026-12-08T18:17:10.309485+00:00
position_column: done
position_ordinal: ffffffffff8880
title: The sah doctor function and the wire group list (name, scope, owner, version)
---
Split from M4 (01M9ASAKJT6C9PPQZWJZ64F24G, 2026-12-08): items 4 and 6 need a group's `owner`, which `GraphQLCatalogGroup` does not give.
DEPENDS ON: Extras `GraphQLCatalogGroup.owner: String` (the Swift package name; asked of foundationmodelsextras-4c).
- [ ] The doctor function (ACPAgent need B): it takes the groups plus a list of LEFT-OUT groups (name and reason; only the host knows that a package failed to load). It composes through `ComposedGraphQLEndpoint(groups:)`, the same path with no copy, and returns Extras `HealthCheck` rows:
  - an `.error` with the `GraphQLCompositionError` text when composition fails;
  - an `.ok` for each group (name, scope, owner, version);
  - a `.warning` for each left-out group.
- [ ] The wire group list: `{name, scope, owner, version}` sorted by name, from the endpoint, for the host's `sah` entry.
- [ ] Tests. #unified-namespace