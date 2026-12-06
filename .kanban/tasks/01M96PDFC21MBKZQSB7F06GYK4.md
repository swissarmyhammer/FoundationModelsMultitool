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
- actor: claude-code
  id: 01m96qn26a9y1gps6bhhy9ga08
  text: |-
    ### implement — changed (branch limits-source)
    - evidence: 16cd1e25 (the seam SnippetFormTool), da5cc013 (path length), 3621c2cb (web count), e526d49c (command length), aa6fae85 (snippet lines, full report). Full `swift test` on the last tree: 3639 tests in 305 suites passed. The commits before the last one were not built alone.
    - path: PATH_MAX - 1. Measured: lstat, stat and open refuse 1024 bytes and more; realpath accepts 1024 bytes (one byte more), but the symlink check cannot see a link at that length. No file verb uses openat.
    - command: no number. The spawn fails with E2BIG, and the verb gives a correction. Measured: with 0 bytes of environment the longest command is 1048524 bytes, with 100003 bytes of environment it is 948513 bytes.
    - snippet lines: the 20000 had no reason in 997240df. Measured in JavaScriptCore (parse and number the lines): 10 MiB in lines of 79 characters 25 ms, 5.2 million lines of one character 0.84 s.
    - full report: only a snippet gets it. A direct mount of `execute` and the terminal event keep the cut of ResultRenderer.
    - web count: Brave 20, Tavily 20, Exa 100, Kagi 1024, each from the documentation of the service (read on 2026-12-06). No maximum of Serper was found, so the count goes out as it is.
    - numbers with no real source that are not in the list and that did not change: `Execute.maximumEnvironmentValueLengthBytes = 1024` (refuses a correct value), `ShellRunner.defaultMaxOutputSize` (10 MiB, the store marks the cut), `Search.maximumQueryLength = 500` (Brave documents 600 characters and 75 words), `Search.defaultCount = 10`.
    - next: /review. Open on this card: `maximumSearchLimit` (facts in the comment above) and the text budgets.
  timestamp: 2026-12-06T22:30:05.770048+00:00
- actor: claude-code
  id: 01m96qv4mzhkr8m20ykzaxc3cc
  text: |-
    ### implement — changed (the snippet part of ^f06gyk4, branch snippet-full-text)
    - evidence: commits e9e9f6a4 (nested runCode), 4194de34 (MCP), e6f36244 (git diff), aa6a59d5 (web fetch and the documents). One full `swift test`: 3639 tests in 305 suites, all passed, no test with a time limit failed.
    - A snippet now gets the full value of a nested `tools.runCode`, of an MCP server tool, of `tools.git.diff`, and of `tools.web.fetch` with no `maxCharacters`. `maxCharacters` is 1 or more, with no maximum.
    - A host CAN mount these tools directly: `MCPCapability.tools`, `GitCapability.tools`, `WebCapability.tools` and `MultiTool.Registry.tools` are public, and docs/SECURITY.md tells a host to do it ("Escape hatch"). Thus the present limits stay on that path: the render budget of the MCP server (8192), 1000 characters for each text of `git.diff`, 20000 characters for a fetch with no `maxCharacters`. `RenderBudget` and `MCPServer.renderBudget` stay for this reason. Only the internal `MCPTool.rendering(withBudget:)` is gone. No public API went away in this part.
    - The seam `SnippetFormTool` has the same names and the same text as on the branch limits-source.
    - `isContentCapped` stays in the result of `git.diff`. It is always false in a snippet.
    - Not changed: a nested `tools.runCode` whose snippet writes console output still throws `NestedRunCodeFailed`, also when its value is correct. This was so before, and the code documents it.
    - next: merge limits-source first and then snippet-full-text. The budget part goes on the branch model-text-budget, which must not go to main before FoundationModelsRouter gives the budget.
  timestamp: 2026-12-06T22:33:24.895797+00:00
- actor: claude-code
  id: 01m96rh4kcb79130d5hszdvb13
  text: |-
    ### implement — changed
    - evidence: second round on the branch limits-source. 0ec64165 (an environment value has no limit of the verb), e42d8703 (the maximum of a query is the maximum of its provider), d85e6576 (with no count, the verb gives each hit of the provider), 1a0dece7 (merge of main ec7c8a80, no conflicts). One full `swift test` on 1a0dece7: 3678 tests in 306 suites passed.
    - facts: only Brave API documents a maximum of the query (600 characters and 75 words). A longer query skips Brave with a note. The 1500 characters of Tavily are a recommendation, not a limit. No public page with the limits of Serper was found. With no count, the number of results is different for each provider.
    - not changed, by order: ShellRunner.defaultMaxOutputSize and maximumSearchLimit.
    - next: review of the second round.
  timestamp: 2026-12-06T22:45:25.740419+00:00
- actor: claude-code
  id: 01m96rncgj4crvqt7nsz8zaqrn
  text: |-
    ### The page size of a session search (2026-12-06)
    The contract (TestudoApp 558c0647) gives the rule: the page size of a search has no default number. The default 20 and the maximum 50 of the session search go away.
    - Endpoint: `first` is required for `searchSessions`.
    - Tool: `limit` is optional. With no `limit`, the tool gives the hits that fit the text budget of the call, and `nextCursor` for the rest. With a `limit`, the tool gives that count, and the one cut function applies if the text does not fit.
    - The removal of the maximum 50 is on the branch session-catalog now. The rest needs the text budget, so it comes after the branch `model-text-budget` is merged. Before `first` is required, check each caller in ACPAgent and TestudoApp.
  timestamp: 2026-12-06T22:47:44.914860+00:00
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