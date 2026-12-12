---
comments:
- actor: wballard
  id: 01m9ehr34tx5wtwfwt74fatrj1
  text: 'Done on main 5ec2651a (Extras d694dea; full run 5099 tests). Hints are built from the noun tables (old long names, verb synonyms, tool names, catalog read names); a real field never gets a hint; nothing is rewritten. Every GraphQLGate.check states nameHints:. Note: the hints passed to the composed pre-pass are never used (the package document there is always valid); the package endpoints'' own hints are what a model sees.'
  timestamp: 2026-12-09T23:20:49.050714+00:00
position_column: done
position_ordinal: ffffffffff9a80
title: 'Did you mean: our groups give name hints from the verb synonyms, and the composer passes them to the gate'
---
After strict GraphQL (b7a0ba4a) a wrong name is refused with a correction, but our groups have no name hints, so sessions { delete } lists the fields with no 'Did you mean trash'. Extras main 8368128: GraphQLGate.check takes nameHints (the default has none) and the gate now fails closed with GATE_CANNOT_CHECK.
- [ ] Each group (files, sessions, mcpServers, snapshots, git, environment) gives nameHints from its noun table's verb synonyms (delete → trash, rm → trash, putBack → restore, ...) and other true near names. These are hints for the correction only; they do not rewrite.
- [ ] GroupPrePass passes nameHints: GraphQLCatalogGroup.composedNameHints(of: groups) to GraphQLGate.check.
- [ ] Tests: sah { sessions { delete } } gives Did you mean trash; a GATE_CANNOT_CHECK case (a document that does not parse) through the composer.
- [ ] Pin Extras 8368128 or newer. #graphql