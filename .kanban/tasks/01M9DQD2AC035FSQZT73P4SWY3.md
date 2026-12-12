---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9e6pdfthtxttpcawfxns9fr
  text: 'Done on main b7a0ba4a (Extras 3ab2b23, CodeContext 9ab0a4c; full run 5027 tests; three reviews). No document rewrite; each error gets extensions.correction; GraphQL aliases gone; tool op forms stay. Follow-up: name hints from the verb synonyms.'
  timestamp: 2026-12-09T20:07:39.770625+00:00
position_column: done
position_ordinal: ffffffffff9380
title: The composed endpoint refuses a near-miss name, never rewrites the document
---
A decision of the USER (2026-12-09, through the coordinator): a near-miss name in a GraphQL document is REFUSED with a correction, never rewritten. `ComposedGraphQLSchema.nameRules` gets no package rules, and each rewrite of a DOCUMENT that the composer still does goes. A tool's `op` forms stay. Extras owns the card and lists the parts; wait for its id.
What the composer does today:
- `ComposedGraphQLSchema.nameRules` builds `GraphQLNameRules` with the general verbs, the group names and each group's `fieldAliases` (the verb synonyms, such as delete → trash);
- `DocumentRewriter(for:rules:)` applies them before the run, in `ComposedGraphQLSchema+Run.swift` and `+Feeds.swift`, and gives `extensions.rewrites` and warnings;
- it also passes on each package's own `extensions.rewrites`, with the group path.
- [ ] Remove the composer's document rewrite; a near-miss name gets the validation refusal with a "did you mean" correction.
- [ ] Tests: `sah { sessions { delete … } }` is refused with a correction that names `trash`; an exact name runs; the response has no `extensions.rewrites` from the composer.
#graphql