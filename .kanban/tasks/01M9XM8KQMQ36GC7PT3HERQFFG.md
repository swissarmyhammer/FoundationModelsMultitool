---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffb880
title: 'git: show(id:) gives a commit, and commit takes id as well as ref'
---
Models reach for `git { show(...) }` (git show) and `commit(id: ...)` (bench default24b, django-14667).

Fix: GitQuery gets `show(id: String!)`, the standard show(id:) of a group (the group check requires a required id), with the ref as the id. `commit` takes `ref` or `id` (both optional now; neither gives INVALID_GIT_REQUEST with a correction). oid and messageShort left to the correction, which lists the fields. Golden git.graphql updated.

Tests: GitGraphTests. #feature