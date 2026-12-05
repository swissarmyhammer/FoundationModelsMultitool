---
position_column: done
position_ordinal: ffffffffad80
title: The scenario runner switch handles SessionEvent.ruleDenied
---
FoundationModelsRouter 7bc06f96 added `SessionEvent.ruleDenied(OperationEvent)`. The `switch output.event` in `streamAnswer(of:prompt:)` in `IntegrationTests/Tests/FoundationModelsMultitoolIntegrationTests/Support/ScenarioRunner.swift` has no default arm, thus it does not compile on the new Router main.

- [x] Add `.ruleDenied` to the arm that ignores events, with a comment line. The tool gives the denial as the result of its call, and `.toolStatus` records that result. A rule denial never means "needs input" (D64).
- [x] In `IntegrationTests`: `swift package update FoundationModelsRouter FoundationModelsExtras`, then `swift build --build-tests --package-path IntegrationTests` with no error.