---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffbe80
title: 'git: commits(message:) searches the history by message, and GitCommit.summary'
---
Bench default24b django-14915 asked `commits(query: ...)` for git log --grep; django-14997 asked GitCommit.summary (2nd instance after messageShort).

Fix: LibGit2 log walks with a message filter (case-insensitive fixed text) beside the path filter, so skip and the cursor count matching commits and total is null. `Log` gets `message`; GitQuery.commits/log get `message: String`. GitCommit.summary is the same as subject. Golden git.graphql updated.

Tests: GitGraphTests. #feature