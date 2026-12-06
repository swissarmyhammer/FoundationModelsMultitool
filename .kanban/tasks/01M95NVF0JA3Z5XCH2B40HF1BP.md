---
assignees:
- claude-code
position_column: todo
position_ordinal: '80'
title: Full swift test run ended with exit 1 and no summary
---
During /finish of ^3m46tyv (2026-12-06), one full `swift test` run ended with exit 1. It gave no Swift Testing summary. Its log showed no failed test, no issue and no warning in package code. A second full run with the same code passed (3414 tests in 291 suites).

The tests in flight at the end of the failed run:
- `StdioServerProcessTests` `killingTheChildExternallySurfacesAsAThrownErrorAndNotASignal`
- the loopback `tools/list` test
- the loopback echo test

Each of these suites passes when it runs alone.

## What to do
- [ ] Find the cause of the exit with no summary. Start with the stdio child-kill test. A signal or a child-process kill can stop the test process.
- [ ] Fix the cause in the test or in the code. The fix must not depend on machine speed. Do not add a load rule. Do not repeat the run many times to find the failure.
- [ ] Do one full `swift test` run, and make sure that it ends with a summary.