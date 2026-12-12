---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9kfyqktmdjhctk3ksmyf7mn
  text: |-
    ### implement — changed
    - committed on security/app-gate-defaults; full run: 5443 tests, only the 10 known INVALID_QUERY issues + 3 known issues remain.
  timestamp: 2026-12-11T21:25:41.626329+00:00
position_column: done
position_ordinal: fffffffffff080
title: Port the app line (security/app-files-paths) to Extras gate-defaults-app 7786a2f8
---
Worktree .claude/worktrees/appgate, branch security/app-gate-defaults from security/app-files-paths 5fd249a2. Adapt to the new Extras gate as done on main: fieldArgumentsJSON/rootArgumentsJSON, async select(rules:), declared nameRules, executableSchema = api.schema.schema, GraphQLDocumentRefusal, cannotCheckCode, GraphQLNestedField.coordinate, ceilings/duplicates refused, hooks see caller text. Pin Extras 7786a2f81b14a37e7d368b73f8c264683ad1eed2. Keep every app security test passing; never weaken a refusal.