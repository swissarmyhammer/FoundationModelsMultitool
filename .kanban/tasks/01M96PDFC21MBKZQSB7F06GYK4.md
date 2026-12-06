---
comments:
- actor: claude-code
  id: 01m96przvywk9wyrctt7xc948s
  text: |-
    ### design of the one text budget — sent to the coordinator (2026-12-06)
    - The session gives the budget with each call, in tokens. FoundationModelsExtras: `ModelTextBudget` with `tokensLeft: @Sendable () async -> Int` and `countTokens: @Sendable (String) async throws -> Int`; `ToolContext.modelTextBudget` is nil for an inner call of a snippet, and `childSite` does not inherit it.
    - FoundationModelsRouter gives it: the line (`hardCeiling` if the user set it, else the window), minus the tokens in use, minus the compaction prompt; the smaller value if the user set `toolOutputLimit`; never less than 0. The model can change during a session, so a tool must not store it.
    - Multitool: one internal function `ModelText.fitted(_:fixed:budget:rest:)` makes each cut at a Character boundary, with one mark: `[cut: characters 0 to X of Y are shown. <how to read the rest>]`. Offsets are UTF-16 units. With no budget there is no cut.
    - The return value of `runCode` has priority over the console. The rest comes from a new sandbox function `fullText(id)`. `read external session` gets `offset` inside the turn `fromTurn`, so a long turn can be read to its end.
    - Cuts that are wrong because a snippet is the reader: ToolContentRenderer 8192 (with RenderBudget), Git/Diff.swift:262 (4000 / 4, with `isContentCapped`), Shell/Execute.swift:725 (4000, with the repair in `snippetValue`), nested `tools.runCode` (a cut value is not JSON and the call fails), `read external session` in a snippet, Web/Fetch with no `maxCharacters`. This part does not depend on Extras and Router.
    - Also in the list: Invocation/ToolErrorRecord.swift:24,27 (300 characters and 5 errors).
    - No sibling repository uses the public API that goes away (`RenderBudget`, `ResultRendererLimits`, the two limits of `MultiToolConfiguration`).
    - next: wait for the answers to four questions (the share of one result, `fullText`, the start of the snippet part, the tasks for Extras and Router)
  timestamp: 2026-12-06T22:14:45.886185+00:00
- actor: claude-code
  id: 01m96ptqpb2jw1kndbn01h5wbp
  text: |-
    ### design of the one text budget — the answer of the coordinator (2026-12-06)
    - The design is accepted. The tasks for Extras (01M96PSAJRH720QM2FHCTBXRTG) and Router are on their boards. Our budget part starts after Router gives the budget; the coordinator sends the commit ids.
    - Done now, because it is independent: the cuts where a snippet is the reader (MCP results, the git diff, the shell report, a nested runCode, the web fetch).
    - `fullText(id)` is accepted, with one condition: its memory belongs to the session and is freed with the session, with no count limit as a literal. Say in the code what frees it.
    - The share of one result is a question for the user. Build it as one policy in one place. Until the answer: all the room that is left.
    - `read external session` (the lost rest of a long turn) is in the sessions capability, which the branch session-catalog changes. The design of ^qbw78vh uses `offset` for messages in the same operation, so the two must be designed together. Do this point with ^qbw78vh.
  timestamp: 2026-12-06T22:15:43.051518+00:00
- actor: claude-code
  id: 01m96q3w7pn748g7gg06q7pnt7
  text: |-
    ### Extras has the budget type (2026-12-06)
    - Extras origin/main 1e9588f (code 2afa570) has `ModelTextBudget`, `ToolContext.modelTextBudget` and the one cut function `ModelText.fitted(_:from:beside:in:readingRest:)`. Write no cut function here. The share of one result is `ModelTextBudget.tokensForOneResult()` in Extras.
    - The budget part is on the branch `model-text-budget`. Do not merge it into main before FoundationModelsRouter gives the budget; the coordinator sends the commit id. The branches `limits-source` and `snippet-full-text` do not have this condition.
  timestamp: 2026-12-06T22:20:42.614791+00:00
- actor: claude-code
  id: 01m96q4srq0bgca8jxnyfm540z
  text: |-
    Facts about `maximumSearchLimit = 50` (Capabilities/Sessions/SessionSearchRequestReader.swift). No code change by this step, because the branch session-catalog changes that capability.

    - Source of the 50: the brief `.briefs/search/mt-brief.md`, item 3 ("`limit` (20 by default, 50 at most)"). The card ^45e2jww copied it, and commit da39530b (2026-11-19) put it in the code. The brief gives no reason. D207 (g) has only the 20 ("`limit` (20 sessions by default)"), thus the comment "(D207 (g))" is correct for `defaultSearchLimit` and wrong for `maximumSearchLimit`.
    - D207 (c) says that the search asks the searcher for one match for each item, with the size of the catalog as the limit. Thus the 50 does not protect the searcher: it cuts only the list of the answer.
    - Users: `searchLimit(_:)` calls `pageLimit(_:defaultLimit:maximumLimit:)`, which brings the value into 1...50 with NO message. `searchRequest(for:)` uses it for the operation `search sessions` and for the field `searchSessions` of the endpoint. `SessionsGraphSearch.swift` also writes the number in the description of the argument `first`. Commit 28aeb04e added the endpoint field.
    - `pageLimit` has two more users with other numbers: `SessionsToolExternalOperations.swift`.
    - Tests: `SessionsToolSearchTests` (the largest limit and a limit over it) and `SessionsGraphSearchTests` (only the default).
    - Recommendation: remove the maximum, keep the minimum of 1 and the default of 20 (D207 (g)). A large answer is a question of the text budget of the model, which the other design owns. If a maximum stays, the answer must say that it applied.
  timestamp: 2026-12-06T22:21:12.855761+00:00
position_column: doing
position_ordinal: '9380'
title: Limits with no source that cut what a model reads or refuse a correct call
---
## Why

Rule of the user (2026-12-06): no limit, size, count or timeout without a named source: a real constraint, a measurement, or a decision of the user. A read-only audit of 2026-12-06 found the numbers below. Each one loses or cuts data with no signal, or refuses a correct call. Confirm each fact in the code first. For each number choose one: remove it; read it from the thing that owns the limit (the context of the model, the input limit of the embedder, the operating system); or, if a limit must stay, say the source in the code and tell the caller when it applies (a mark, a count, a flag). Do not replace a number with another number. If the correct source needs a decision, ask the coordinator with the facts.

## What
- `Capabilities/Shell/Execute.swift:245` `maximumSnippetLines = 20_000`: `r.output` keeps only the last lines with NO mark.
- `Capabilities/Shell/Execute.swift:745` `maximumCommandLengthBytes = 262_144`: macOS `ARG_MAX` is 1 MiB, so a command is refused at a quarter of the real limit. Read `sysconf(_SC_ARG_MAX)`.
- `Capabilities/Files/PathGuard.swift:145` `maximumPathLength = 4096`: macOS `PATH_MAX` is 1024; read the system value.
- Text budgets for a model, each a different literal in characters: `Rendering/ResultRenderer.swift:37,46` (4,000 and 2,000), `Capabilities/MCP/ToolContentRenderer.swift:62` (8,192), `Capabilities/Web/Fetch.swift:72,118` (20,000), `Capabilities/Sessions/SessionsToolExternalOperations.swift:426,430` (16,000 and 300). The context of the model owns this. Send the coordinator a design for ONE budget that the host gives from the real context, before code.
- `Capabilities/Sessions/SessionSearchRequestReader.swift:83` `maximumSearchLimit = 50` cites D207 (g), and D207 (g) has no 50.
- `Capabilities/Web/Search.swift:52` `countRange = 1...20`: lower than what the providers accept.

## Done when

- No number of the list is in the code without a named source, and no cut or loss is silent; a test proves each case. #no-made-up-limits