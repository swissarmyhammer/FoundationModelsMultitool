---
comments:
- actor: wballard
  id: 01m9gmx68kz9cgvp99j82re55r
  text: Done on main 9bb192f8 (full run 5405; review PASS). ShellFailureOutcomeTests and ShellOutputReadFailureTests make the verb with ShellExecuteVerb.makeVerb(over:); one Execute(runner:) stays where the test changes runner fields (Execute.runner is a let), as ShellLivenessHoldTests does.
  timestamp: 2026-12-10T18:54:30.675389+00:00
position_column: done
position_ordinal: ffffffffffc480
title: Two shell test files build the shell runner by hand; use ShellExecuteVerb.makeVerb
---
From the shell-hold review: ShellFailureOutcomeTests.swift:53 and ShellOutputReadFailureTests.swift:63 build the runner by hand. Use the shared fixture ShellExecuteVerb.makeVerb(over:pacedBy:). #tests #shell