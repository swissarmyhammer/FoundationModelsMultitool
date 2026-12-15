---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffad80
title: 'graphql: repeated unaliased fields with different arguments lose data silently — auto-alias them'
---
A composed document with two or more fields of one name and different arguments, with no aliases (e.g. `{ code { grep(pattern: "a") {…} grep(pattern: "b") {…} } }`), gets ONE response key; the other fields are dropped with no error. GraphQLSwift leaves OverlappingFieldsCanBeMergedRule commented out of specifiedRules, so validation misses it.

Evidence: bench default2 django-13447 (Qwen4-35B-A3B, 2026-12-15) — 5 of 32 graphql calls had this shape; the model re-asked for the lost parts.

Fix (forgiving): before the run, give each further distinct-argument group of a repeated unaliased field the alias `<name>_2`, `<name>_3`…, free in its selection set, and add an `extensions.warnings` entry naming the aliases and saying to write `a: grep(...)`. Fields with the same arguments keep merging.

Failing test first: ComposedGraphQLDelegationTests — `{ notes { show(id: "n1") { id } show(id: "n2") { id } } }` gives `show` and `show_2`. #bug