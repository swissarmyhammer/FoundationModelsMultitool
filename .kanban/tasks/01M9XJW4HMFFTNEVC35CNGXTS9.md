---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffb680
title: 'git: log is the same field as commits'
---
Models reach for `git { log { … } }` (bench default24b, django-14580). The correction listed the fields but gave no "Did you mean", because log and commits are not near names.

Fix: GitQuery gets `log`, the same field as `commits` (same resolver and arguments, description "The same as commits, the word of git log."). Golden git.graphql updated. GitStatus clean → isClean left alone: the "Did you mean" catches it, and corrections are not auto-applied.

Tests: GitGraphTests "log gives the same history as commits". #feature