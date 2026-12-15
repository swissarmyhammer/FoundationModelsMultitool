---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffb180
title: 'environment: add workingDirectory (and cwd) to EnvironmentQuery'
---
`environment { cwd }` gave 'EnvironmentQuery has no field "cwd"' (bench default24b, django-13925). An agent reasonably wants the session's working directory.

Fix: `EnvironmentContext.workingDirectory` (default: ToolContext.current?.workingDirectory, else the process's current directory, read at each call); Query fields `workingDirectory` and `cwd` give it. Golden environment.graphql updated.

Tests: EnvironmentGraphTests "workingDirectory". #feature