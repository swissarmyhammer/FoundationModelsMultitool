---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffd780
title: 'The git GraphQL group: commits, branches, changes, blame, diff and status as a graph (no tool)'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Coordinator: START NOW (2026-12-08); needs nothing from step 1. Git is GraphQL only (Extras bce3c6a).
- [ ] A git endpoint (`GraphQLEndpoint`, scope sessionFolder: the repository of the session folder) in the shape of the other Multitool endpoints (files, snapshots), with Graphiti and the Extras conventions (pages `first`/`after`, coded errors, descriptions for each type and field).
- [ ] A GRAPH: a commit is a node with its parents, its changes, its diff and its blame; a branch points to its commit; status is the working tree with its changed files and their diffs; blame lines point to commits. Reuse today's engines in Capabilities/Git (Status, Diff, Log, Show, Blame, Branches, Changes, Commit), not copies.
- [ ] `commit` is a mutation with a field mark (it writes).
- [ ] A change feed `changes(after:)`, if the repository has a watch source; otherwise none, with a reason in the doc.
- [ ] An SDL golden, the `GraphQLTestKit` description check, and tests over a temporary repository.
- [ ] No tool operation is added. The git tool verbs stay until step 5.
- [ ] Later (step 3): it gives its `GraphQLCatalogGroup`. #unified-namespace #git