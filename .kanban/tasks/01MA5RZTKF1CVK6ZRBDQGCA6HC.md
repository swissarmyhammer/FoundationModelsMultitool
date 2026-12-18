---
depends_on:
- 01MA5RZSCWPEJ9SH4RJMBMNAQX
position_column: todo
position_ordinal: '8980'
title: 'No nil with meaning: core invocation and composition (N1-N14)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

The scope is runtime structures only. Configuration types and raw `@Generable` input that is resolved at the boundary are left out. Each item: where it is, what `nil` means, the enum that replaces it, and where the value is resolved. There are 58 items, covering about 290 fields; sections N56-N58 are the bulk patterns. Line numbers are as of commit 4baf06a0.

## Items (from ^4zxajyy, verbatim)

- [ ] **N1.** `MultiTool.Registry.innerCallCheck` (MultiTool.swift:46), `RegistrySource.innerCallCheck` (Surface/RegistrySource.swift:119) and `SandboxNoticeOutbox.gate` (Invocation/SandboxNoticeOutbox.swift:117).
  - `nil` means no check before an inner call. Use: MultiTool.swift:745 `innerCallCheck.map {…}`.
  - Enum: `InnerCallGate { case unchecked; case checked(InnerCallCheck) }`.
  - Resolve in `Registry.init` (MultiTool.swift:115).
- [ ] **N2.** `MultiTool.LiveTool.journalOp` (MultiTool.swift:1024), `APISurface.Entry.group` (Surface/APISurface.swift:21) and `UnknownToolHint` `group` (:265).
  - `nil` means a standalone tool. Use: MultiTool.swift:1038 `journalOp ?? tool.name`.
  - Enum: `EntryPlacement { case standalone; case grouped(group: String, journalOp: String) }`.
  - Resolve in `APISurface.addGroup`/`addTool`.
- [ ] **N3.** `InnerCallName.identifierField` (Invocation/PendingInnerCalls.swift:22) and the pending call's `identifier` (:60).
  - `nil` means no run-id field, or no id given. Use: MultiTool.swift:1039.
  - Enums: `RunIDField { case none; case field(String) }` and `RunIdentifier { case unidentified; case identified(String) }`.
  - Resolve where `LiveTool` is built (MultiTool.swift:1035-1040).
- [ ] **N4.** A bare run is `ToolContext? == nil`: `InFlightInnerCalls.context` (:65) and `.lease` (:53, where `nil` has two meanings), `OutputProgressCollector.context` (Shell/OutputProgressCollector.swift:63), and `MCPServer+Call` `context`/`lease` (:80, :90).
  - Use: InFlightInnerCalls.swift:154 `guard let context`.
  - Enums: `CallHost { case bare; case session(ToolContext) }` and `CallLease { case snippetRunning; case bare; case held(BackgroundWork) }`.
  - Resolve where `ToolContext.current` is read once, at the start of runCode and of an MCP call.
- [ ] **N5.** `JSCInterpreter` `hookSession` (Interpreter/JSCInterpreter.swift:688).
  - `nil` means no session is bound. Use: :747.
  - Enum: the `CallHost`-style enum of N4.
  - Resolve in the init (:721).
- [ ] **N6.** The GraphQL caller is `GraphQLViewer?`: `GroupRunContext.viewer` (GraphQLComposition/GroupRunContext.swift:52), `ComposedGraphQLSchema+Search.swift:33`, `MCPServersGraphContext.viewer` (MCPServersGraph.swift:223) and `SessionsVisibility.viewer` (SessionsVisibility.swift:23).
  - `nil` means the agent. Use: SessionsVisibility.swift:122 `guard viewer == nil`; SessionsToolContext.swift:102.
  - Enum: `GraphQLCaller { case agent; case client(GraphQLViewer) }`.
  - Resolve at the run entry of the composed endpoint (ComposedGraphQLSchema+Run.swift:198).
- [ ] **N7.** The call session is `String?`: `GroupRunContext.session` (:55), `ComposedGraphQLEndpoint.session` (:51), `ComposedGraphQLSchema+Search.swift:36`, `GroupScopeCheck.session` (:18), `SnapshotsGraph.callSession` (SnapshotsGraph.swift:123) and `SnapshotsGraphContext.callSession` (SnapshotsGraphSchema.swift:175).
  - `nil` means no session. Use: ComposedUnifiedSearch.swift:280; SnapshotsGraphCatalog.swift:177.
  - Enum: `CallSession { case none; case session(String) }`.
  - Resolve in `ComposedGraphQLEndpoint.init` and `SnapshotsGraph.serving(session:)`.
- [ ] **N8.** `ComposedGraphQLGate.sessionGroups` (ComposedGraphQLGate.swift:21).
  - `nil` means every group. Use: GroupScopeCheck.swift:48; ComposedUnifiedSearch.swift:280.
  - Enum: `GroupScope { case allGroups; case only(Set<String>) }`.
  - Resolve in UnifiedGraphQLSurface.swift:89.
- [ ] **N9.** `UnifiedSearchRequest` (ComposedUnifiedSearch.swift:363-369).
  - `nouns` `nil` = all nouns, `after` `nil` = the first rows, `folder` `nil` = no folder. Use: :418, :438.
  - Enums: `NounSelection { case all; case only([String]) }`, `PageStart { case first; case after(String) }`, `ClientFolder { case none; case folder(String) }`.
  - Resolve in `UnifiedSearchRequest.init(arguments:)` (:384).
- [ ] **N10.** Package and schema plumbing:
  - `PackageDocument.typenameAlias` (:82) → `TypenameRequest { case none; case alias(String) }`.
  - `GroupSelectionPlan.document` (GroupRunContext.swift:202) → `PackageSelection { case nothing; case document(PackageDocument) }`.
  - `ComposedGraphQLSDL` `queryRootField`/`mutationRootField` (:64, :67) → `RootField { case absent; case field(String) }`.
  - The search group result's `unknownKeys` (ComposedGraphQLSchema+Search.swift:69, `nil` = failed), `rowHits` (:108) and `UnifiedSearchSection.error` (UnifiedSearchHits.swift:101) → `GroupSearchOutcome { case failed(SectionError); case ran(unknownKeys:, page:, rowHits: RowHits) }`, with `RowHits { case notSupported; case hits([…]) }`.
- [ ] **N11.** Discovery wiring:
  - `RegistryBundle.discoverySearcher` (:87).
  - `RegistryBundle` `case configured(selection: SelectionConfig?)` (:26).
  - `SearchToolsTool` `case shared(holder:, limit: Int?)` (:93).
  - `SearchToolsTool.sample` (:110, `nil` = signatures only).
  - Enums: `DiscoveryMode { case off; case searching(MetadataSearcher) }`, `SampleMode { case signaturesOnly; case runnable(SampleSnippetConfig) }`, and a resolved `limit: Int`.
  - Resolve where `RegistryBundle` is built.
- [ ] **N12.** Rendering, repair and failure values:
  - `SnippetAnswer` `case result(_, notice: String?)` / `case failure(_, toolErrors: String?, …)` (Rendering/SnippetAnswer.swift:12, 17) → `Notice { case none; case text(String) }`.
  - `SnippetRepair` `case fails(line: Int?)` (:63), `InterpreterError.line` (Interpreter.swift:221) → `SourceLine { case unknown; case line(Int) }`.
  - The `ToolInvoker` failure `field` (:61) → `FailureSubject { case wholeArguments; case field(String) }`.
- [ ] **N13.** `OutputLossRecord.readFailure` (Invocation/OutputLossRecord.swift:39).
  - `nil` means every read was good. Use: Execute.swift:269.
  - Enum: `ReadHealth { case good; case failed(String) }`.
- [ ] **N14.** `MultiToolBuilder.spawnObserver` (Surface/MultiToolBuilder.swift:229) and the captured `instrumentationContext` (Diagnostics/MultitoolTelemetry+Tracing.swift:133).
  - Enums: `SpawnObservation { case none; case observe(SpawnObserver) }` and `CapturedInstrumentation { case none; case context(InstrumentationContext) }`.

### Function parameters and returns whose `nil` has a meaning (not stored; fix with the type they feed)
- [ ] `MultiTool.invokeAsync(journalOp: = nil)`.
- [ ] `isInSession`/`scopedGroups(session:sessionGroups:)`.