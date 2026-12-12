---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b9xmbe1cvqkztmsah4adeq
  text: 'CORRECTION from the Router (2026-12-08), proven by a test on the live path: the SDK builds the tool definitions of EACH request from the live tool objects, so a changed DESCRIPTION of an existing tool ALREADY reaches the model at the next request, with no `replaceTools`. So there is NO defect: `runCode`''s doc ("this text goes into the prompt of each submission") is right. This card shrinks to: (1) a test that a staged registry changes `runCode`''s description at the next submission; (2) compute the description only at a registry swap, never at each turn (each change costs one full prefill of the history). `replaceTools` (Router ^a3vfntc) is still needed only to ADD, REMOVE or REORDER tools, for example when the set of direct noun tools changes in a session.'
  timestamp: 2026-12-08T17:06:18.606432+00:00
- actor: claude-code
  id: 01m9bk228xn3s235qnz5htj530
  text: |-
    Router main 32a832ea (card ^a3vfntc) has `replaceTools`.
    - API: `RouterSessionDirectory.replaceTools(_ tools: [any Tool], of id: ULID) async throws`, or `RoutedSession.replaceTools(_:) async throws`.
    - It STAGES the list, and the last call wins. The list applies at the first submission of the next answer, never inside a tool loop.
    - An EQUAL list (the same names, descriptions and schemas, in order, with new instances) swaps the instances with no prefill and no event. So call it at each registry swap, with the new instances.
    - A REAL change costs one full prefill and sends `toolsChanged` one time.
    - It throws `ToolReplacementError.backendKeepsItsTools` when `appliesReplacedTools == false`.
    - The session of a removed tool leaves its `CatalogNoticeBoard` (Extras 2354bd3). A notice already on its way can still arrive one time.
    BREAK at the Router pin: the new case `SessionEvent.toolsChanged(names: [String])` needs an arm in the exhaustive switch at IntegrationTests/Tests/FoundationModelsMultitoolIntegrationTests/Support/ScenarioRunner.swift:441, for example `case .toolsChanged: break`.
  timestamp: 2026-12-08T19:46:01.117825+00:00
- actor: claude-code
  id: 01m9carf2me6n4kxkw389x5ffg
  text: |-
    HELP CARD for foundationmodelsrouter-80. Branch `help/y2z0j2t`, from origin/main, with our pins file.
    Files: MultiTool.swift (the registry swap at the submission boundary: RegistryHolder / staging), the session mount, docs/GUIDE.md (correct the claim about descriptions), and a new test file.
    Acceptance:
    - at each registry swap, the mount calls `RoutedSession.replaceTools(_:)` (or the directory form) with the new instances;
    - an EQUAL list gives no prefill and no event;
    - a changed list gives exactly one `toolsChanged`;
    - `ToolReplacementError.backendKeepsItsTools` is handled with a stated fallback;
    - a deterministic test with a fake backend (no clock).
    Do NOT touch Invocation/ToolInvoker.swift (a running lane).
  timestamp: 2026-12-09T02:40:12.372011+00:00
- actor: claude-code
  id: 01m9cjn55c14sgszq8njh7fa49
  text: 'The decided half is done on main (the Router batch, with ^t939ret and ^dnyj5gx): `runCode`''s description is made one time per swap in the bundle, the docs are corrected (a changed description reaches the next request; the host calls `replaceTools` to add, remove or reorder tools), and RunCodeDescriptionSwapTests. The `replaceTools` call moves to the M6 card ^06szfqz, so this card is closed.'
  timestamp: 2026-12-09T04:58:12.524857+00:00
position_column: done
position_ordinal: fffffffffa80
title: 'A registry swap in a session does not reach the model''s tool descriptions: correct the doc, then call Router replaceTools'
---
Found 2026-12-08 with the Router (foundationmodelsrouter-80). `LanguageModelSession(model:tools:...)` puts the tool definitions into the transcript's `instructions` entry when it is made, and the chat template reads them only from there. A changed `description` of an existing tool does not reach the model.

Today `runCode`'s direct description is built from the registry (MultiTool+Description.swift:70-75), and its doc says "this text goes into the prompt of each submission" (:65-66). A registry swap at `submissionWillBegin()` (MultiTool.swift:216) changes `tools.*`, `help()`, `docs()` and the searchTools index, but the model keeps the description of the session start. A model in direct mode therefore can see a stale list of functions.

- [ ] Now: correct the doc comments (MultiTool+Description.swift, MultiTool.swift near :216) so they say that the description is recorded at session start. Add a test that shows the staged registry changes `tools.*` and not the mounted description.
- [ ] When Router card ^a3vfntc lands (`RoutedSession.replaceTools(_:)`): at a registry swap, compute the direct list and the descriptions ONE time, and call `replaceTools` ONE time with the whole list. Never compute it at each turn: each real change costs one prefill of the history, and the Router skips a list that is equal.
- [ ] The unified-namespace design uses the same path for the generated `graphql` map (/tmp/sah-shared/multitool-unified-graphql-half.md, "Router answer"). #router