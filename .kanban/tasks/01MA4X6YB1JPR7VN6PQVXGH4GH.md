---
assignees:
- claude-code
position_column: todo
position_ordinal: '8380'
title: 'Flaky: WebPageFileTests "the page file and its folder are removed when the session ends" under the full parallel run'
---
Fails at WebPageFileTests.swift:142-143 (file and folder still exist) in the full `swift test` run, 2 of 3 runs on 2026-12-18; passes 3/3 alone. Looks like a timing dependence on session-end cleanup under load. Make the test wait on the cleanup event instead of a timing assumption.