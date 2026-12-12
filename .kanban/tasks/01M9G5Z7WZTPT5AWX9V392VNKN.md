---
comments:
- actor: wballard
  id: 01m9g9xf6v2s0v1vvjena3vfpm
  text: Done on main 022118f6 (full run 5317; review PASS). schemaOnlyGroup() for six groups from one source; STORE_NOT_BOUND on a call; a no-descriptor process test; the composer builds from them with no session; SESSION_REQUIRED with no session. Pins Extras 6614ca1, Router f67477db, CodeContext 19fecfa.
  timestamp: 2026-12-10T15:42:25.499139+00:00
position_column: done
position_ordinal: ffffffffffc080
title: 'Schema-only groups: schemaOnlyGroup() for files, sessions, snapshots, mcpServers, git, environment; the composer builds from them'
---
From the coordinator (/tmp/sah-shared/schema-only-group.md), additive, to main when green, after ^xpeyn87. Waits for Extras' SchemaOnlyGraphQLEndpoint and compare helper (Extras sends the id).
- [ ] public static func schemaOnlyGroup() throws -> GraphQLCatalogGroup for files, sessions, snapshots and mcpServers (no store opened, no connection, no file read), and the same maker for git and environment, so each group has one form.
- [ ] A test for each: it equals catalogGroup (Extras' compare helper).
- [ ] ComposedGraphQLEndpoint(groups:gate:) reads group.endpoint(nil).version when it builds: check that it composes from schema-only groups with no session, and that a session-scope field in a call with no session gives SESSION_REQUIRED from the group's scope mark; a composer test for both.
- [ ] Tell foundationmodelsacpagent-76 and the coordinator the main id. #graphql #step5