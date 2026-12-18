---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01ma5pq6s23z8s2vfrjszwhwy4
  text: 'Research: the page folder is removed by `WebSessionFolder.deinit` (synchronous, on the last release). The test drops the builder and registry, so the last holder is whatever still holds the web tool after `runCode` returns. `JSCInterpreter.makeTrackedPromise` starts a backing `Task { let r = try await asyncHostFunction.call(values); deliver(id, r) }`. The Task closure captures `asyncHostFunction` (-> tool -> WebContext -> WebFetcher -> WebSessionFolder). `deliver` enqueues the settle job, which can end the run and resume the caller BEFORE the backing Task returns and drops its closure captures. Under load the Task thread is preempted between `deliver` and its return, so the folder deinit runs after the test''s check. This is a real production race: `complete(with:)` documents that "when the caller resumes ... every host function it held are already released", and the bridge Task breaks that promise. The existing JSCInterpreterTests canary test has the same latent race. Plan: the backing Task takes the host function out of a one-shot slot and drops it before it calls `deliver`, so the release happens-before the settle job and thus before the caller resumes.'
  timestamp: 2026-12-18T23:10:14.818832+00:00
- actor: claude-code
  id: 01ma5qjq8js7d4cz463rkj58v5
  text: |-
    RED: new JSCInterpreterTests test "each run lets its async host function go before it returns, also under load" (400 concurrent runs, each host function captures a canary, check weak == nil right after run returns) failed with 335/400 released.

    What did NOT work alone: wrapping only the backing Task's capture (take-before-deliver) still failed (342/400). An experiment showed the canary leaks past return even when the snippet never CALLS the async host function ("return \"done\";": 370/400). So the main holder is the JS block that `context.setObject(body, ...)` installs: JavaScriptCore finalizes it lazily when it collects the context, which under load is after `run` returned. This is the real cause of the WebPageFile flake: the sync help-docs host functions and the async tools.* functions hold the registry -> web tool -> WebSessionFolder.

    Fix (production): `JSCInterpreter.HostFunctionHold<Function>` — each installed block holds a hold, not the function; `Sandbox.tearDown()` releases every hold in the job that ends the run, before the caller resumes. The backing Task of a bridge call also holds a per-call hold and `outcome(of:with:)` takes the function out before `deliver` (measured not to be the observable cause here, but it is the same ordering gap: Task captures outlive `deliver`). A read after release asserts + logs new `LogMessage.hostFunctionUsedAfterRelease` + throws. GREEN: the new test passes; WebPageFile + both canary tests passed 50 repetitions with 0 failures.
  timestamp: 2026-12-18T23:25:16.434952+00:00
- actor: claude-code
  id: 01ma5qqr80qtbfbqrh8vhwrh20
  text: |-
    ### implement — changed
    - evidence: 3 files — Sources/FoundationModelsMultitool/Interpreter/JSCInterpreter.swift (HostFunctionHold; Sandbox.tearDown releases every host function; bridge Task takes its function before deliver), Sources/FoundationModelsMultitool/Diagnostics/MultitoolTelemetry.swift (LogMessage.hostFunctionUsedAfterRelease), Tests/FoundationModelsMultitoolTests/JSCInterpreterTests.swift (new load test + RunCanary). WebPageFileTests unchanged: the test was right, production released late. `swift test --filter "WebPageFile|asyncHostFunctionIsReleasedBeforeTheRunReturns|asyncHostFunctionDoesNotLeakTheSandbox" --maximum-repetitions 50 --repeat-until fail`: 50 repetitions, 0 failures. Full `swift test` twice: 5318 tests in 412 suites passed both times, 0 failures. The only build warning is the SwiftPM "missing creator for mutated node ... mlx-swift_Cmlx.bundle" line, which was already there and does not come from this code.
    - next: /review
  timestamp: 2026-12-18T23:28:01.280039+00:00
- actor: claude-code
  id: 01ma5qtvdczmpnfkaxx3cam0ra
  text: |-
    ### test — green
    - evidence: swift test (full suite, one run) — 5318 tests in 412 suites passed, 0 failed, 0 skipped; no compiler warnings from package code. Only build message: pre-existing SwiftPM "missing creator for mutated node ... mlx-swift_Cmlx.bundle/Contents/MacOS" from the mlx-swift dependency build (not ours).
    - next: review
  timestamp: 2026-12-18T23:29:42.828111+00:00
- actor: claude-code
  id: 01ma5qy1nvg6z1ze1d5w4ez89k
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD (4baf06a0) — 0 findings, 0 confirmed, 1 refuted, 7 attempted, 0 failed; 3 files reviewed, 2 .kanban files excluded by .reviewignore
    - next: none — task moved to done
  timestamp: 2026-12-18T23:31:27.547599+00:00
- actor: claude-code
  id: 01ma5qy9vzkrkkmpess5hyv4h0
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — 3 files (JSCInterpreter.swift, MultitoolTelemetry.swift, JSCInterpreterTests.swift)
    - test: green — swift test, 5318 passed
    - commit: 4baf06a0
    - review: clean — 0 findings
  timestamp: 2026-12-18T23:31:35.935350+00:00
position_column: done
position_ordinal: ffffffffffffc580
title: 'Flaky: WebPageFileTests "the page file and its folder are removed when the session ends" under the full parallel run'
---
Fails at WebPageFileTests.swift:142-143 (file and folder still exist) in the full `swift test` run, 2 of 3 runs on 2026-12-18; passes 3/3 alone. Looks like a timing dependence on session-end cleanup under load. Make the test wait on the cleanup event instead of a timing assumption.