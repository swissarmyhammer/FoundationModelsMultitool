---
depends_on:
- 01MA5RZK8JWVFK2ZMZPKGNZ7BN
position_column: todo
position_ordinal: '8480'
title: Remove Multitool's own output-size rule; Router attaching is the one rule (D3)
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

Default: keep `maximumShownHits=3` and `summaryDescriptionCharacterLimit=2000`. Ask the Extras owner about `Page.fitted`/`ModelText.fitted` rather than changing Extras.

## Items (from ^4zxajyy, verbatim)

- [ ] **D3. Multitool has its own output-size rule (`ModelTextRoom`) beside the Router's `ToolOutputAttaching`.**
  - The Router rule (FoundationModelsRouter/Sources/FoundationModelsRouter/Session/ToolOutputAttaching.swift:62-260):
    - A String tool result, `runCode` included, that is over `TokenBudget.toolOutputLimit` is written whole to `attachments/`.
    - The model gets a stub: the path, the size, a head and tail preview, and how to read the rest.
    - The Router gives its tools no `ToolContext.modelTextBudget`, so the Multitool cuts never fire under the Router. They fire under any other host that sets a budget, and in tests.
  - The Multitool machinery: Rendering/ModelTextRoom.swift:93-417, Rendering/ModelTextRoom+Pages.swift:55-137, Rendering/FullTextStore.swift, plus the Extras `Page.fitted` and `ModelText.fitted`. Its callers:
    - Shell `run`: Shell/Execute.swift:443-451, 686-693 (`fittedReportFields` → `fittingTailCount`, `tailNote` 762-765) and 793-799 (`rendered` → `fit`).
    - Shell search: Shell/GrepHistory.swift:168-197 (`fitPage`, `lineCut`).
    - The `runCode` answer: MultiTool.swift:604, 613, 664-666, 807 (`answer.text(in: modelTextBudget, keepingFullTextsIn:)`), Rendering/SnippetAnswer.swift:105-223, the `fullText(id)` global (MultiTool+SandboxGlobals.swift:160, 373-386), and MultiTool+Forking.swift:42.
    - MCP: `MCPTool.call` at MCP/MCPTool.swift:135-147 (the rest of the text is lost), and `MCPServersToolText.fittedPage` at MCPServersToolOperations.swift:912-925.
    - Web: Web/Fetch.swift:200-245 (`fitting`), and Web/WebToolSearchOperation.swift:118-126.
    - Files: Files/FilesToolText.swift:270-305 (`FilesPage.cut`/`fit`), used by FilesToolOperations.swift:81 and :140.
    - Git: Git/Diff.swift:335-420, Git/Commit.swift:214-217 and 280-290, Git/Log.swift:232-235 and 306-315. These are dead in production, because `GitGraphResolver.unbudgeted` (GitGraphSchema.swift:141-145) clears `ToolContext`.
    - Sessions: Sessions/SessionsToolPageText.swift:58-178. This is a third copy of the doubling-then-halving search, beside `ModelTextRoom+Pages.largestFittingCount` and Extras `Page.fitted`. Also SessionsToolExternalOperations.swift:442-445 and 482-487 (`fullCheck`/`isFull`).
    - Discovery: Discovery/SearchToolsTool.swift:330-337.
  - Differences from the Router rule:
    - The Multitool cuts per result to the free room of the context; the Router uses the smaller of a token limit and that room.
    - The Multitool loses the rest of the text, or keeps it in memory only (`FullTextStore`, gone after a restart or a fork); the Router keeps a durable file.
    - The Multitool cuts inside fields and moves cursors; the Router replaces the whole result with a stub.
  - Fix:
    - Delete every call above, so each verb returns its whole result.
    - Delete ModelTextRoom.swift, ModelTextRoom+Pages.swift, FullTextStore.swift, the `fullText` global with its declaration and description, the `fullTexts` fork copy, the `SessionsToolPageText` search, `fullCheck`/`isFull`, and `GitGraphResolver.unbudgeted`.
    - Reduce `SnippetAnswer.text(in:)` to the whole text.
    - Remove the fields and texts that only a cut sets: `GitDiffResult.isContentCapped` and Diff.swift:690; the "Showing the last N" `outputNote` case and Execute.swift:914-922; Fetch.swift:366; `SessionsToolPageText.restOfItem`. Keep the unread-output note.
    - Ask the Extras owner whether `Page.fitted` and `ModelText.fitted` go too.
    - Not size rules, so keep them: model paging (`files.read` offset/limit, `read shell` start/end, `search shell` limit/cursor, blame/log/commit `limit`, `web.read` `maxCharacters`), `ListPaging.defaultSize`, the `WebFetchPolicy.maxBytes` download cap, and the `outputLimitNames` shim (it ignores `maxChars` with a note).
    - Two fixed caps for the user to decide on: `maximumShownHits = 3` (Sessions/SessionsToolText+Search.swift:57, 198), which limits the hits shown in each session row; and `summaryDescriptionCharacterLimit = 2_000` (Surface/APISurface.swift:170, 220-238), which applies to the selection-prompt text, not to a tool result.