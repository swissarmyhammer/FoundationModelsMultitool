---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9k0tvz2ttd62pkq8nrde06n
  text: 'Research: the 27 CI issues are stale declared paths (files.glob/grep/patch, notes.addNote/tagNote/listNote, files.find best path files.glob, shell.run used as the made-up verb), a stale decode (`results` vs `items` of WebSearchPage), and one product defect: step 5 (f2592bde) built the shell rows of VerbSynonyms from ShellNames.shell, which lost the names `runCommand` and `command`, thus `terminal.runCommand` / `terminal.command` go to the ranking instead of the alias table. web.md was deleted in 13a61107; the snippet lives in docs/GUIDE.md. Writing a failing unit test in HintRankingTests first.'
  timestamp: 2026-12-11T17:01:26.370036+00:00
- actor: claude-code
  id: 01m9k1vyzsy6dxrmjk57gfkkav
  text: |-
    ### implement — changed
    - evidence: root suite 5766 tests passed (1 known issue); IntegrationTests whole package 111 tests in 36 suites passed (368 s). Files: ShellNames.swift (product fix), HintRankingTests.swift, and 6 integration test files. Product defect: step 5 lost the names runCommand/command from the shell rows of VerbSynonyms; terminal.command was answered with shell.read. Keyed web providers skip (no API keys); live search was blocked (recognized block) on the remote Mac.
    - next: review
  timestamp: 2026-12-11T17:19:30.809423+00:00
position_column: done
position_ordinal: ffffffffffee80
title: Fix the integration package after the old capability verbs were removed (CI run 48817476694)
---
GitHub CI on main fails in "Integration (opt-in, real dependencies)": 27 issues of 110 tests in IntegrationTests/. Cause: step 5 removed the old capability verbs (files.glob, files.grep and others) and the integration package was only built, never run.

Requirements:
- [ ] Update tests, fixtures and docs in IntegrationTests/ to the current surface without weakening what they measure. Recorded queries name the verbs/tools that replaced the removed ones. If a measurement has no meaning any more, say so before removing it.
- [ ] "every setting ranks only real catalog paths..." passes
- [ ] "the recorded queries each answer only real catalog paths..." passes
- [ ] "the notes verbs stand in the catalog beside the distractors..." passes
- [ ] "every wrong tools.* path answers with a tool the surface really defines" passes
- [ ] "the goal snippet returns pages with a URL and a title..." passes (suite "Live: the search-then-fetch snippet of web.md runs through runCode"); check web.md
- [ ] A real product defect (wrong did-you-mean hint, wrong catalog path, web.md snippet that no longer works) is fixed in the product and reported
- [ ] Whole integration package run once at the end; root suite once if Sources changed. Name suites that need a model/network the remote Mac lacks.
- [ ] Commit (Co-Authored-By: Claude Sonnet 5.5), do not push