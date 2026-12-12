---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n38x3qx0426nvytg53430w
  text: 'WIP, paused by the coordinator (user fears needless security mechanisms). Findings: this package''s own limits (tokens, selection/value depth, variables) were already checked before the secret check at every door. The real gap was the Extras ceilings (DOCUMENT_TOO_LARGE: bytes, expanded fields, wrong names, introspection lists), which the gate checks after the secret check. Red: 58 failures in GraphQLLimitBeforeSecretTests at endpoint, composed, graphql tool, tools.graphql, host GraphQLTool in snippet. Fix on lane-smallsec: ModelSecretValueCheck+Ceilings.swift (on the refusal path only, asks GraphQLRootFields.select for a ceiling and gives it instead of SECRET_VALUE_REFUSED); doors PackageDoorGate, ComposedGraphQLSchema+Run/+Feeds, MultiTool snippet beforeCall. Filtered suite green; NO full run. See the WIP commit on lane-smallsec.'
  timestamp: 2026-12-12T12:22:32.311620+00:00
- actor: claude-code
  id: 01m9n3gpdqkkjc7k74trq2wnax
  text: 'Closed (2026-12-12), OBSOLETE: it exists only because of the secret check and the per-field gate; both go (user''s decisions of 2026-12-12). WIP 7d809b28 archived as a tag, not merged.'
  timestamp: 2026-12-12T12:26:47.607815+00:00
position_column: done
position_ordinal: ffffffffffff8480
title: 'graphql: a document over a limit is refused with the message about a secret field'
---
Reported by ACPAgent (2026-12-11, seen from Multitool 33af7a70; check on current main): a model's graphql document that is over a document limit gets the SECRET_VALUE_REFUSED text, so the model gets the wrong correction. The refusal of the limit must come first.

- [ ] Red test for each model door with a document over each limit.
- [ ] The answer names the limit; the secret check still fails closed for a document that is in the limits.

#graphql