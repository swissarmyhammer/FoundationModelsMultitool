---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffaa80
title: 'ShellRunnerTests ''holds no pipe that the host held open'' fails in about half of the full runs: find the cause'
---
ShellRunnerTests.swift:765 endsWithinOneSecond fails under load, passes alone. Find the cause (not a raised limit): (a) a sibling spawn inherits the pipe before close-on-exec, (b) the read side is drained before the child is reaped so a grandchild keeps the write end, (c) the test sees fds of other tests' children. Reproduce on purpose with a descriptor census at the assertion; if the test is wrong give it a per-command check, if the product has it fix with a red test first. Tell ACPAgent (same shape as its git helper hang). #bug #tests