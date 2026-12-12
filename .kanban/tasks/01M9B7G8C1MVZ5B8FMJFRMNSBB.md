---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b7hbm7je6e2zx2b40c0k3c
  text: 'Coordinator decisions (2026-12-08): GAP 1: a model must not answer a question or a PERMISSION request through `graphql`. Extras gives a field mark for "only a person"; `answer` carries it, and our gate pre-pass (M3b) enforces it with a coded error, refusing a call with no viewer (a model). GAP 2: the item gives `sessionId: ID!`, not `session: Session`. A reference across groups is a later composer card.'
  timestamp: 2026-12-08T16:24:39.303906+00:00
- actor: claude-code
  id: 01m9n30g53njf9n2azdfdsazwx
  text: 'The user''s decision (2026-12-12), changes the design: "this is not a real requirement -- i full plan on having other coordinator agents be able to answer elicitation as well as the user". So NO person-only mark and NO Extras ''viewer required'' field mark: `answer` is on `sah` and a model (a coordinator agent) may call it under the ordinary rule gate like any other mutation. The session link is a plain sessionId: ID! (card y5nt93a). Remaining here: the builder seam for a host group with no tool (withGraphQLGroup), the name/version/duplicate checks and tests, elicitations server-wide (no SESSION_REQUIRED; UNKNOWN_GROUP lists it for every session), the merge of the standard types. Depends on the host''s group (ACPAgent) and Extras SHARED-SURFACES.'
  timestamp: 2026-12-12T12:17:56.899995+00:00
depends_on:
- 01M9ASADAWR2BJ09HED5Q9VA7N
position_column: todo
position_ordinal: d480
title: 'Needs Input: the host''s elicitations group, its feed and answer through the composer and sah'
---
Design: Extras SHARED-SURFACES "Needs Input" (main 9a1064b): `elicitation` is a standard noun with a `.catalog` group (search, trash, restore, emptyTrash for closed items); the feed events are opened, stateChanged and closed(id, state). HELD until the design is released. DEPENDS ON: the composer (M3), and M3b, M4 and M5.
Already works: `ComposedGraphQLSchema(groups:)` takes any group; the endpoint is the host's closure, and `subscribe` passes the feed events through.
- [ ] A builder seam for a host group with no tool, for example `withGraphQLGroup(_:)` (`capabilityGroups()` in RegistrySource+GraphQLGroups.swift:36–43 reads only capabilities), with the name, version and duplicate checks and a test.
- [ ] DESIGN GAP for the coordinator: `Elicitation.session: Session` makes the host copy Multitool's `Session` type exactly, or the composer refuses it with `typeClash` (GroupTypeMerge.swift:77, :86). Options: `sessionId: ID!`; Multitool exports the Session SDL and resolver; or the copy must stay equal. Also `EmptyTrashElicitationsInput`, and confirm that `ElicitationPage` merges.
- [ ] DESIGN GAP for the coordinator and Extras: `answer` is GraphQL only, but a model reaches it through the `graphql` door with no viewer. "A model asks; it does not answer" needs a new Extras field mark (for example "viewer required") that the gate pre-pass (M3b) enforces, plus `parentOnly`.
- [ ] `elicitations` is server-wide: `SESSION_REQUIRED` must not apply, and `UNKNOWN_GROUP` must list it for every session (M3b).
Break: ACPAgent registers the group through the new seam; TestudoApp addresses it only through `sah`. #needs-input #unified-namespace