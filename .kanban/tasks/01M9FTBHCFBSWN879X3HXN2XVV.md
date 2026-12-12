---
comments:
- actor: wballard
  id: 01m9fym7eftkx6jaa6ybc3nvst
  text: Done on main 9c4fc806 (full run 5308 tests; read by the lead). python3 (which loads the Swift runtime through CoreFoundation and has no get-task-allow, so the runtime calls it privileged) printed the backtrace warning into the snippet output. The python snippet's shell call now states SWIFT_BACKTRACE=enable=no; model shell commands keep the host env. Both tests pass with and without the variable.
  timestamp: 2026-12-10T12:25:08.303037+00:00
position_column: done
position_ordinal: ffffffffffb580
title: SWIFT_BACKTRACE in the run's env reaches child processes and breaks two shell/Python tests
---
Since note 49 a full run sets SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all. Two tests now fail every time (secret-codes lane, b14094f2 on main a7a795e6, sc-full.log / sc-flake.log):
- PythonSnippetTests.swift:50 'the snippet of the run returns its basename table, with the note': the output has 'swift runtime: backtrace-on-crash is not supported for privileged executables.' (twice) after the JSON, so it does not decode.
- ShellOutputLossTests.swift:272 'a Python snippet whose first write fails tells the loss, with no stored line': gate.release(whileAlive: pid) == .reached fails (likely the same child stderr, or a child that ends early).
A child that is a Swift executable (a privileged one: which? find it) reads SWIFT_BACKTRACE and writes that warning to stderr, which the run merges into the output.
- [ ] Find which child prints it and why it is privileged.
- [ ] Decide the true fix: the product must not let a child's Swift runtime warning corrupt a structured result (keep stderr apart where a result must be JSON), and/or the test fixtures give the child a stated env; no test may depend on the caller's SWIFT_BACKTRACE.
- [ ] Both tests pass with and without SWIFT_BACKTRACE set (run the two suites both ways). #tests #shell #bug