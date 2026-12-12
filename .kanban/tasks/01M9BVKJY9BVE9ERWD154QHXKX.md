---
assignees:
- claude-code
position_column: done
position_ordinal: fffffffffc80
title: Every field of every Multitool group has a mark (derived, declared GraphQL-only, nested, feeds)
---
PRIORITY (coordinator, 2026-12-08): ACPAgent's lane K (the `graphql` mount) cannot merge without it. Since Rules 520c262, the gate sends each unmarked mutation field to the rule check with every action fact, so a person's plain edit in an unmarked group runs the judge model (3–7 s, or a refusal when the model is not loaded).
- [ ] Each group gives `GraphQLCatalogGroup.derivedFieldMarks(tool:operations:)` from `fieldMarks`. This covers sessions, mcpServers, files, snapshots, git and environment, with a rename map where needed.
- [ ] A declared GraphQL-only operation, with its true facts, for each field that has no tool operation. Examples: files addFolder, the snapshot rollbacks, the session shares, update, fork and export, the external sessions, the mcpServers edits and Trash, and each `changes` feed (Extras 4f4165f).
- [ ] The nested content marks: `Session.messages` and the transcript fields give `read session`; the inbox content gives `read inbox`.
- [ ] Tests:
  - the group check reports no unmarked field;
  - a plain edit has `change` only (no `network` or `send`);
  - each feed has a mark;
  - each content field has its read operation, through the gate, also under a fragment.
- [ ] Send the main id to ACPAgent and the coordinator, with one line for each group.
#gate #graphql