---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9axq677jjjg4t3zpm417tf8
  text: |-
    Extras piece (1) is on main at 2815daa (2026-12-08): `GraphQLCatalogGroup` and `GraphQLCatalogGroupProviding`.
    - Fields: `name`, `scope`, the static `sdl`, `standardFields`/`extraFields` (`Fields { query, mutation: [groupName: packageField] }`), `feeds`, `fieldMarks`, `descriptions` (`queryType`, `mutationType`, `field`), and `endpoint: @Sendable (String?) -> any GraphQLEndpoint`.
    - `queryTypeName` "SkillsQuery"; a two-word group gives "McpServersQuery".
    - Helpers: `standardFields(of:columns:endpointFields:)` and `feeds(ofGroup:extraFeeds:)`.
    - `Standard.queries` = list, show, search, diagnostics. `Standard.mutations` = add, update, remove, trash, restore, emptyTrash.
    - The protocol does not require `Tool`.
    Piece (5) is at 91276b7: `NamePosition.groupField`; set `GraphQLNameRules.groups` in the composer.
    DEPENDS ON the session Trash pin move (01M9AX9QPDDGBX1NYZ83BWQT02), because 2815daa is after Extras 5bf1fa5 and needs Router 89fdc87d. Start on its pins after it merges.
  timestamp: 2026-12-08T13:33:04.615896+00:00
depends_on:
- 01M9AX9QPDDGBX1NYZ83BWQT02
position_column: done
position_ordinal: ffffffffd880
title: 'M2: collect the GraphQL catalog groups (Capability.graphQLGroups, Registry.graphQLGroups, .duplicateGroup)'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Design: Extras SHARED-SURFACES "The unified namespace" part 5; our half, sections 1 and 3.
DEPENDS ON: Extras step 1 piece (1), `GraphQLCatalogGroup` and `GraphQLCatalogGroupProviding`.
- [ ] `Capability.graphQLGroups` reads each tool that is `GraphQLCatalogGroupProviding`, in the pattern of `Capability.graphQLEndpoints` (Surface/Capability.swift:56-71).
- [ ] `buildRegistry()` reads them where it reads the endpoints (RegistrySource.swift:178-181) into `Registry.graphQLGroups`.
- [ ] Two groups of one name: refused at build time with `MultiToolBuilderError(kind: .duplicateGroup, name:)`, naming both owners. The SAME endpoint instance given two times is one group.
- [ ] The group name passes the legal-name check (RegistrySource.swift:206-214).
- [ ] Tests for each case. Build BESIDE: `graphQLEndpoints` stays. #unified-namespace