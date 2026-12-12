---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9asp0f4wf6h8hthf2mpa0nx
  text: 'ACPAgent need B (host design note TS1, 2026-12-08): the DOCTOR runs in its own process with no agent, no session and no model. Add a public function that composes the one schema from the groups'' STATIC SDL only, and returns the result or the errors: `duplicateGroup`, `typeClash`, and a group SDL that does not build. Its output gives rows: an error when the composition fails, info for each group (name, scope, owner), and a warning for each group that is left out. M4 and the composer (M3) share this one path, with no second copy of the merge.'
  timestamp: 2026-12-08T12:22:31.652930+00:00
- actor: claude-code
  id: 01m9ay5yz7w92w62bnherz9fhe
  text: |-
    The wire shape from FoundationModelsACP (branch `one-endpoint-sah` f5ea41d, 2026-12-08; it merges at step 5):
    - `SAH.GraphQL.Group {name, scope, owner, version}`.
    - The endpoints list gives ONE entry `sah`, with `groups` sorted by name and no `scope`.
    - `Endpoint.version` = `Endpoint.composedVersion(of:)` = each `name:version`, sorted and joined by `,`.
    - A group name or version must not contain `,` or `:` (`Group.isValidVersionPart(_:)`). The composer refuses such a group at build time.
    - `ExecuteRequest.endpoint` and `SubscribeRequest.endpoint` are optional (nil = `sah`).
    So the composer gives the list of groups (name, scope, owner, version), and the version of `sah` in exactly this form. Use one definition of the form; if FoundationModelsACP is not a dependency of Multitool, ask for the helper to live in Extras rather than copying it.
  timestamp: 2026-12-08T13:41:08.711741+00:00
- actor: claude-code
  id: 01m9ay74vw26tg94yxkgzkx23g
  text: 'Agreed with FoundationModelsACP (2026-12-08): Extras owns `composedVersion(of:)` and `isValidVersionPart(_:)`, and Multitool and the host use them. FoundationModelsACP keeps only the wire types and describes the format, because it depends on no package. Use the Extras helpers when they land (FoundationModelsACP asks Extras); make no local copy.'
  timestamp: 2026-12-08T13:41:47.516098+00:00
- actor: claude-code
  id: 01m9ayw5m2ca549ttzpdtmnh74
  text: 'Extras e711ae8 (2026-12-08): `GraphQLCatalogGroup.composedVersion(of:)` and `isValidVersionPart(_:)` (agreed with AgentViewKit). The `sah` endpoint uses them for its version and for the build-time refusal, so the host and Multitool give the same text.'
  timestamp: 2026-12-08T13:53:16.418758+00:00
- actor: claude-code
  id: 01m9baebcd0c4tm4aa53tvm09d
  text: 'For the composer side (2026-12-08): add the build-time refusal `GraphQLCompositionError.duplicateGroupField(group:name:fields:)`, for two package fields that map to one group field name (the final naming rule, step-3 card 01M9ASBPMC6CKEK9GSXRVD4668). Test it.'
  timestamp: 2026-12-08T17:15:26.477879+00:00
depends_on:
- 01M9ASADAWR2BJ09HED5Q9VA7N
- 01M9ASAH1RJ9F5BAEDC9JX1VY9
position_column: done
position_ordinal: ffffffffe080
title: 'M4: ComposedGraphQLEndpoint `sah` and its version'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Design: Extras SHARED-SURFACES part 10 (Q1, Q10); our half section 2.
DEPENDS ON: M3, M3b.
- [ ] A `GraphQLEndpoint` named `sah` (Q1), with the composed SDL as `schema`, `execute` and `subscribe` through the composer, and the scope `server` (each group checks its own scope).
- [ ] Its `version` is the sorted list of `<group>:<version>` (Q10).
- [ ] The host can build it with host groups plus the static schemas of the session groups, so the schema is the same with or without a session.
- [ ] Tests. Build BESIDE: the package endpoints stay as the delegates. #unified-namespace