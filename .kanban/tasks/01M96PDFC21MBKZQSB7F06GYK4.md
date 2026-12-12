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
- actor: claude-code
  id: 01m96rswetj49xkx4mx64d2c5d
  text: |-
    ### The numbers of the sessions capability (2026-12-06)
    - Done: `maximumSearchLimit` (50) is gone with 7215c36e. A search accepts each limit of 1 or more. The searcher of ACPAgent takes any limit.
    - These numbers have no source that we found. Nothing is changed yet; the coordinator has the list.
      - `maximumListLimit` 100 (came with 7f2020bd)
      - `defaultListLimit` 50 of the endpoint (its comment names session.md section 11.2, which we did not find)
      - `SessionQuery.defaultLimit` 20 (in Extras)
      - `defaultExternalSessionLimit` 20 and `maximumExternalSessionLimit` 50 (4f771840)
      - `defaultExternalTurnCount` 10 and `maximumExternalTurnCount` 50 (4f771840)
      - `maximumExternalReadLength` 16000
      - `ExternalSessionSearchResult.maximumCount` 20 (4af672b3 names D212 5.2)
    - The search was a text search of the code, the git log and the feature documents of TestudoApp. Not each decision was read in full.
  timestamp: 2026-12-06T22:50:12.314856+00:00
- actor: claude-code
  id: 01m96shtv8704mzhdd7akzjt5g
  text: |-
    step: implement, part B (the budget of the model), branch model-text-budget

    outcome: done, ready for review. Points 1 to 5 are complete. No limit of a number stays in runCode, in the record of the tool errors, in the result of an MCP tool, in git diff, in web fetch, or in the report of a shell command. The host gives the limit (ToolContext.modelTextBudget). With no budget there is no cut. fullText(id) gives the full text of a cut runCode result.

    evidence: one full swift test with Router 786143eb and Extras f96ea931: 3635 tests in 305 suites, all passed, exit code 0. One test uses the budget that a real Router session gives. After that run only comment lines in MCPCapability.swift changed.

    decisions for the review:
    - A returned string that does not fit goes to the model as itself, and not as JSON, so that a model that reads part after part gets no more levels of escapes.
    - The rest of a kept text keeps the same id and offset, and gets no second copy.
    - When the token counter fails, the result is whole and the log gets a record.
    - git diff cuts only the contents. The rows are never cut.
    - SnippetFormTool went away, because an inner call has no budget.

    task: 01M96PDFC21MBKZQSB7F06GYK4
  timestamp: 2026-12-06T23:03:17.096210+00:00
- actor: claude-code
  id: 01m96srscbr5dppyx6ppnt76vb
  text: |-
    ### review — findings (the snippet part, branch snippet-full-text, range 76c4ab64..aa6a59d5)
    - evidence: 4 findings from the check by hand, on a fixed copy of aa6a59d5. The five Swift tool rules (disallowed-constructs, function-length, idioms, magic-numbers, missing-docs) on the 18 changed Swift files: exit 0, no output.
    - THE ENGINE PART IS NOT DONE YET. `review sha 76c4ab64..aa6a59d5` gave no response for 1800 s and the client stopped it. It waited in the queue of the server. The coordinator tells when to run it one time again. Thus this review is not complete.

    Findings:
    - [ ] `Sources/FoundationModelsMultitool/MultiTool.swift:1420` `completeness/invariant-propagation` — the error text of a nested `tools.runCode` still has the limits of a result that a model reads: `NestedRunCodeFailed(rendered: answer.text(limitedTo: nested.limits))`. A nested snippet that writes one console line and returns a value of more than 4000 characters gives the outer snippet an exception with a cut value and a cut console, and the snippet that catches it cannot get the rest. The reader is a snippet, thus the aim of this part applies to this text also. Give the snippet the full text, and apply the limits only where the outermost run gives the uncaught error to the model. Add a test that catches the error of a nested run with a long value and a long console.
    - [ ] `docs/SECURITY.md:245` `completeness/invariant-propagation` — the text says "These two limits apply only to the result of the outermost `runCode` call, which the model reads." This is not true: the two limits also cut the error text that a nested `tools.runCode` gives to a snippet (`MultiTool.swift:1420`). Make the code agree with the text.
    - [ ] `Sources/FoundationModelsMultitool/MultiTool.swift:1418` `completeness/public-output-contract` — the span of a nested `runCode` call no longer has the attribute `FoundationModelsMultitool.tool.output_characters`. At 76c4ab64 a nested run went through `call(arguments:)`, which set the attribute for each depth. Now only `call(arguments:)` sets it, and the nested reader `{ answer, _ in answer }` ignores the span. No document and no commit message tells of this loss. Set the attribute for a nested run also, from the full size of its answer.
    - [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/MCPTool.swift:147` `duplication/duplication` — the body of `snippetForm` (copy `self`, set `isSnippetForm` to `true`, return the copy) is the same in three types of this change: `MCPTool.swift:147`, `Capabilities/Git/Diff.swift:634` and `Capabilities/Web/Fetch.swift:334`. Put `isSnippetForm` in the protocol `SnippetFormTool` and write the body one time in an extension of the protocol. This is about the three types, and not about the seam that is also on the branch limits-source. `Execute` on limits-source has the same body, thus do this one time at the merge.

    Points that were checked:
    1. The full text for a snippet: correct for the value of a nested run with no console output, for an MCP result (also with `isError`), for the git diff and for the web fetch. Each `tools.*` call of a snippet, at each depth and in a background `runCode`, goes through `performInvocation`, which takes the snippet form before `RunToCompletionInnerTool` wraps the tool. The one text that is not complete is the error text of a nested run (first finding).
    2. The result of the outermost `runCode` keeps its limits, and a test proves it.
    3. The limits of a direct mount stay. This is a decision.
    4. `maxCharacters` has a minimum of 1 and no maximum, in the schema and in the check. `maxBytes` stays the bound of the download, and `notes` tells when it applied.
    5. `isContentCapped` stays, and its value is true to the facts on the two paths.
    6. Callers: the only loss against 76c4ab64 is the span attribute (third finding). The order and the text of the notes of the outermost result did not change.

    Text on lines that this range did not change, thus not findings: the comment at `MultiTool.swift:766` says that a nested result "is decoded by a snippet", and `Tests/FoundationModelsMultitoolTests/Support/MCPTestSupport.swift:186` and `:243` say that "every rendered result" obeys the render budget. The two statements are not true after this change. Also, `ToolErrorRecord` (300 characters, 5 errors) cuts the tool errors in the error text of a nested run; this number is already in the list of the budget design.

    - next: run the engine one time when the coordinator tells it, then /implement for the findings. The card was not moved and its description was not changed, because several agents work on it.
  timestamp: 2026-12-06T23:07:04.971378+00:00
- actor: claude-code
  id: 01m96t20280vsazd1qf9nkqchf
  text: |-
    ### review — findings (branch limits-source, 76c4ab64..aa6fae85)
    - evidence: `review sha 76c4ab64..aa6fae85` one time: 27 files, 1 finding confirmed, 2 refuted. The five Swift tool rules by hand on the 27 files of the fixed copy: 3 findings on changed lines (magic-numbers), the other four rules are clean. Read of the five decisions by hand: 4 findings. Total: 8 findings.
    - next: /implement for the findings below. The card was not moved and its description was not changed.

    Findings of the engine (word for word):

    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Shell/Execute.swift:411` `completeness/invariant-propagation` — The new E2BIG branch in report(of:in:note:) returns a correction at line 411 before the terminal-event code runs (postTerminal at lines 426-427, reportFailure at line 425). Every other exit of report() posts exactly one terminal event, and the doc comment at lines 555-563 says exactly one terminal event reaches a session however the run ended. The E2BIG path skips that post. ShellRunner.run has already recorded the run through startCommand and finalized it with completeIfRunning(.completed, absentExitCode). So for a call under a bound context that is not mounted, the session gets no terminal event for a run that the store records as completed. The change fixed the crash, but it left this sibling exit without the terminal-event handling the other exits have. Decide whether the refused spawn needs a terminal event. If it does, post the correction (or a terminal detail built from it) through postTerminal on this path before returning, the same as the other exits. If the team decides a run that never started needs no terminal event, say so in the doc comment at Execute.swift:555-563 so the contract names this exception, and add a test that a bound-context E2BIG call posts the state the team chose.

    Findings of the tool rules (by hand):

    - [ ] `Tests/FoundationModelsMultitoolTests/Support/KeyedProviderCase.swift:138` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants
    - [ ] `Tests/FoundationModelsMultitoolTests/Support/KeyedProviderCase.swift:164` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants
    - [ ] `Tests/FoundationModelsMultitoolTests/Support/KeyedProviderCase.swift:231` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants

    Findings of the read by hand:

    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Shell/Execute.swift:410` — The store is not clean after a refused spawn. The correction says "Nothing was run", but the store keeps a record with the status `completed` and the full command text (about 1 MiB or more). Before this change a command that was too long made no record, and the old test proved that `listCommands()` is empty; the new test examines only the stored lines. The effect is visible: `GetLines.swift:138` takes the last command of a snippet token, thus `tools.shell.getLines` with the token of the runCode gives the empty lines of the refused command and not the lines of the last command that ran, and `GetLines.swift:169` puts the full text of the refused command into the note and counts it as a command that the snippet ran. Remove the record of a command that the system refused for its length, or give it a state that the readers do not count as a run. Add a test for the record and for the read with the snippet token.
    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Shell/Execute.swift:785` — The correction for E2BIG gives only the length of the command, but the system counts the command and the environment together. When the `environment` argument is the cause, the text is for example "The command is 7 UTF-8 bytes, and the system refused to start it", and the advice is to write the long part to a file and run that file. This does not correct the call, and the model cannot calculate how much to remove. The doc comment says that the message must tell how much to cut. Give also the measured bytes of the environment of the call, and say that a smaller environment is the second correction. Add a test with a short command and a large environment.
    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Files/PathGuard.swift:165` — The reason in the comment ("thus no verb can use a longer path") is not correct for all users of the guard. `GitBlobReader.repositoryPath(of:in:)` sends the path of `tools.git.show`, `tools.git.diff` and `tools.git.blame` at a ref through the same guard, and libgit2 then reads the blob from the object store by its path in the repository. That path does not go to `lstat` or `open`, and it can be absent from the disk. Thus a correct read of a blob is refused when the root plus the path has more than 1023 bytes. The old code also refused such a path, through `realpath`, thus this is not a new refusal, but the comment gives a false source for it. Correct the comment, and either let the git readers check only the part of the path that is on the disk, or say in the code why the limit also applies to them.
    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Web/WebSearchChain.swift:394` — `countNotes` gives no note for a provider that reads one results page (`braveHTML`, `duckDuckGoHTML`, `searxng`), because their `maximumCount` is `nil`. The verb now accepts each count, thus `count: 100` goes to such a provider, the result has only the hits of one page, and nothing tells it. The description of the verb (`Search.swift:237`) promises that notes tell "when count is more than the provider gives", and this is false for these three providers. Add a note from the real number of hits when the provider gives only one page and the page has fewer hits than the count. Do not write a page size as a number. Add a test.

    What was checked and is correct:
    - Snippet lines: the number is gone, the store marks its own cut with a last line, and a store that does not read is told in `outputNote`. Each inner call goes through `performInvocation`, thus `execute` in a snippet always has the form with no cut. The terminal event and a direct call keep the cut with its mark.
    - Command length: in swift-subprocess only a failed `posix_spawn` can give `SubprocessError` with E2BIG. A missing folder or a missing program gives ENOENT. No child starts, the library closes the pipes, no process group is registered, the lease ends, and the heartbeat and the stream end.
    - Path length, measured with `lstat`, `realpath` and `open` at 900 to 1025 bytes, with a link, a dangling link and a file: up to 1023 bytes `lstat` sees each link that `realpath` can resolve. At 1024 bytes `realpath` resolves the link and `lstat` does not see it, thus 1023 is the correct limit for security. With a root below a link (`/tmp`) the system refuses some shorter texts, but `lstat` and `realpath` refuse at the same length, thus the guard refuses the path with a message. A relative path is counted a second time after the join with the root. A path with `../` is refused by the blocked pattern. Extra slashes count, the same as in the system.
    - Web count: the documentation pages of Brave (20), Tavily (0 to 20) and Exa (100) were read again and agree. Kagi and Serper were not read again.
    - Not a finding, because the lines did not change: magic-numbers also reports `Execute.swift:519` and `ShellRunner.swift:536`.
  timestamp: 2026-12-06T23:12:06.728684+00:00
- actor: claude-code
  id: 01m96tewvr61zbdkhj8gz8pg0m
  text: |-
    ### review — findings (range aa6fae85..d85e6576: environment value, query length, default count)
    - evidence: 2 findings — Sources/FoundationModelsMultitool/Capabilities/Web/Providers/BraveAPIProvider.swift:40, Sources/FoundationModelsMultitool/Capabilities/Web/WebSearchChain.swift:164
    - engine: NOT DONE. `review sha aa6fae85..d85e6576` ran one time. It gave no response for 1800 s, and the client stopped it. There is no engine report and there are no engine counts. It was not run again, by order.
    - done by hand on the fixed copy of d85e6576: the five Swift tool rules on the 8 changed files, and a read of the diff against the prompt rules of the validators. The dead-code-swift rule (periphery) was not run, because it needs a build. No build and no test was run.

    ## Review Findings (2026-12-06, range aa6fae85..d85e6576)

    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Web/Providers/BraveAPIProvider.swift:40` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants. The tool reports this line two times: for 600 and for 75, the two arguments of `SearchQueryTooLong.Size(characters: 600, words: 75)`. Give each number its own named constant, with the quotation of the documentation as its source.
    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Web/WebSearchChain.swift:164` `completeness/invariant-propagation` — The next step knows only the length refusal that the code makes before the request (`SearchQueryTooLong`, only Brave API). A service that refuses the length itself is not in `refusedQueryLength`. The verb has no maximum now, thus a very long query goes in the URL of a GET request to SearXNG, and a server can answer HTTP 414 (URI Too Long). `SearchProviderSupport.decodedBody` changes that answer to `.parse("the service answered HTTP 414")`, and the correction then ends with "Wait, then search again." That step is wrong: the same query fails each time, and the documentation of `correctionWaitStep` says that the query is not the cause. Read HTTP 414 as a refusal of the length, for each adapter, and give `correctionNextStep`. Note that `BraveHTMLProvider` and `DuckDuckGoHTMLProvider` do not read the status, thus they report such an answer as "no results". Add a test with an HTTP 414 answer. No new number of a maximum is necessary.

    ## Decisions examined
    1. Environment value: correct. The E2BIG correction has only the byte count of the command, the byte count of the names and values of the extra environment, and the system limit. It has no name and no value of a variable. The corrections for a null byte and a line break have the name only. No text and no schema says 1024.
    2. Query length: correct for Brave. The API page says "Maximum of 600 characters and 75 words in the query." (read again in this review). The code refuses more than 600 or more than 75, and accepts 600 and 75; the `site:` term counts. Characters are Unicode scalars, and words are parts between white space. The next provider gets the query with no cut. A chain with only Brave gives "No search provider gave results. braveAPI: the query has N characters and M words, and the service accepts at most 600 characters and 75 words. Search again with fewer words, with no quote marks and no names of persons." This comes from a read of the code; the test uses Brave and a second provider that fails. The second finding is about the other providers.
    3. Default count: correct. With no `count`, `sentCount` and the limit of the parse are nil, thus each hit that has a title, a web URL and no duplicate goes out. The schema, the description and the documents do not say 10 for the search.

    - The report of the magic-numbers rule for `Sources/FoundationModelsMultitool/Capabilities/Shell/Execute.swift:519` (`heartbeatInterval`) is on a line that this range did not change, thus it is not a finding of this review.
    - next: /implement for the two findings. The card was not moved and its description was not changed, by order.
  timestamp: 2026-12-06T23:19:09.432971+00:00
- actor: claude-code
  id: 01m96tykznmmcrnf5mbqz8k6dz
  text: |-
    ### implement — done, with one open test (the merged state, branch model-text-budget, head a4bd5fcc)
    - evidence: merges 4fc2a19c (limits-source 1a0dece7) and 69fa54d4 (main d077d012); b79b548b and eecf823a (guide text: when the free tokens are not known); 1bfd0520 (review findings of the snippet part); a4bd5fcc (cherry-pick of 89e1803f). One full `swift test` on a4bd5fcc with Router f5c836e1, Extras 53531247 and the registry 6514a953: 3686 tests in 306 suites, 3685 passed, exit code 1. The one failure is "a file written on the disk reaches the subscription through the FSEvents watch" (FilesGraphChangesTests.swift:133): the time limit of 60 s, because the event of the system did not come. The load of the machine was about 80.
    - findings of the snippet review:
      1. Error text of a nested runCode: the budget branch already gave the full text. Two new tests in RunCodeBudgetTests prove the caught error and the uncaught error.
      2. docs/SECURITY.md: the text agrees with the code. No change was necessary.
      3. Span attribute output_characters: corrected. Each depth sets it from the full size of the answer, and a test in CallSpanTests proves it. For the outermost run it is now the full size, and not the size of the part that the model reads.
      4. SnippetFormTool and snippetForm: gone in all places.
      The old comment in MultiTool.swift is corrected. The two old texts in MCPTestSupport.swift were gone already.
    - next: the coordinator decides about the FSEvents test. The branch does not change after this.
  timestamp: 2026-12-06T23:27:44.629182+00:00
- actor: claude-code
  id: 01m96v5sh8dde5hfbsq0nzk856
  text: |-
    ### implement — changed
    - evidence: branch `limits-corrections` from b79b548b. Commits bb48ec56 (shell, path guard) and 5e19dfc3 (web), then the merge b3c464b5af8cde5b3d368530c3b1293f87be3414 with a4bd5fcc. Pins: Router f5c836e1, Extras f223d8b4, registry 6514a953. The tests came first and failed for the correct reason (11 issues, then 8 issues for HTTP 414).
    - One full `swift test` on b3c464b5: 3696 tests in 306 suites, 3695 passed, 1 failed (2 issues). The failed test is "a file written on the disk reaches the subscription through the FSEvents watch" (time limit of 60 seconds). It is the known problem of the card 01M96V1F54HWRQCQCDJ2RH1E53. It was not run again.
    - Terminal event of E2BIG: corrected. The verb posts nothing, because an unmounted call told no start. For a mounted call the engine ends the run one time with the correction. The doc comment names the exception. A host stream gets its one marker.
    - Record of a refused command: corrected. The store has no record, `getLines` with a snippet token reads the last command that ran, and a cancel after the refusal ends at once.
    - Length of the environment: 0ec64165 already gave the two lengths. Now the text also tells to give a smaller environment, with a test of a short command and a large environment.
    - PathGuard: the comment is correct and gives the reason for the git readers. The guard did not change.
    - Count note for a provider with one page: corrected, with the real number of hits and the new adapter property `sendsCount`.
    - KeyedProviderCase and BraveAPIProvider: the numbers have names.
    - HTTP 414: a refusal of the length for each of the 8 providers, with the step to search with fewer words.
    - Whole output: when the second read of the store succeeds, the note of the first read goes away, and the count and the tail are correct.
    - Not changed, as ordered: `heartbeatInterval` in Execute.swift (not in changed code). Another failed spawn has the same fault: a `workingDirectory` that does not exist keeps a record `completed` of a command that did not run. The test "a working directory that is absent finalizes the record instead of leaving it running" requires that record.
    - next: review of b79b548b..5e19dfc3.
  timestamp: 2026-12-06T23:31:39.688033+00:00
- actor: claude-code
  id: 01m96wjyprte0fndqrawjy5q4k
  text: |-
    ### review — findings (branch model-text-budget, range f40ce150..a6ef13dc: the text budget of the model)
    - evidence: `review sha f40ce150..a6ef13dc`, run one time: 4 findings, 4 confirmed, 1 refuted, 47 files reviewed. The client stopped after 1800 seconds with no answer. The server completed the run, and the report comes from the log of the server. The five Swift tool rules, by hand on the 44 changed Swift files of the fixed copy: 1 finding on a changed line. The check by hand of the points 1 to 7: 5 findings. Total: 10 findings. No build and no test was run by hand.
    - next: correct the findings. The card did not move, and its description did not change.

    ## Review Findings (2026-12-06, f40ce150..a6ef13dc)

    From the engine, word for word (only the hash sign before `expect` is left out, because the board makes a tag of it):

    - [ ] `Sources/FoundationModelsMultitool/Invocation/ToolErrorRecord.swift:45` `swift/naming-clarity` — The computed property is named `list`, but it returns a `String?` that joins all errors with "; " and ends with a period. The name promises a collection of errors, so a caller who expects `[String]` gets text, and the name does not state the role of the value. Rename the property to name its role as text, for example `joinedText` or `sentenceText`, so the name matches the `String?` type and the doc comment. Update the call sites in SnippetAnswer, which the doc comment names.
    - [ ] `Tests/FoundationModelsMultitoolTests/GitDiffTests.swift:371` `completeness/invariant-propagation` — The test is named aDirectCallWithNoBudgetIsWhole, but the check only proves that afterContent is a prefix of right and is longer than budgetTokens. A cut or partial text also passes this check. The sibling test aSnippetGetsTheFullContent (line 332) proves full content with an equality check on trimmed text. The no-budget direct call does not get the same full-content proof, so a regression that truncates a direct call with no budget would pass. Assert equality, not a prefix. For example: `expect(modified.afterContent?.trimmed == right.trimmed)` or `expect(modified.afterContent == right)`, using the same normalization as the sibling test at line 332. Keep the length check if it still proves that the text is longer than the budget.
    - [ ] `Tests/FoundationModelsMultitoolTests/RunCodeBudgetTests.swift:237` `test-integrity/no-test-cheating` — The assertion `mail.value == nil || mail.value == .string(mail.detail)` passes whenever `mail.value` is nil. The test 'the mail of a background run fits in the budget, also when the run fails' therefore cannot fail on the value part of the mail. This is a weakened assertion that proves less than its name says. Assert the expected value state for each snippet. For the returning snippet, expect `mail.value == .string(mail.detail)`. For the throwing snippet, expect `mail.value == nil`. Keep one assertion per case instead of an `||` that accepts either outcome.
    - [ ] `Tests/FoundationModelsMultitoolTests/SiblingToolPathTests.swift:97` `test-integrity/no-test-cheating` — The test 'the outer result that holds the value of a nested runCode fits in the budget of the model' asserts only that the shown part is empty. It never checks that the output fits the budget, so the test name makes a claim the assertion does not prove. Add `expect(output.utf16.count <= 20)` for the `smallBudget` units, or rename the test to say it asserts an empty shown part. Also assert that the output carries the mark, so the test proves the cut happened and did not pass by accident.

    From the tool rules:

    - [ ] `Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:139` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants.

    From the check by hand:

    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Git/Diff.swift:375` `card/the-sum-is-in-the-budget` — The contents of a git diff can go over the budget, because the count does not include the keys of the contents. Line 372 sets each content to `nil`, and `GeneratedContent.jsonString` writes no key for a `nil` property (the comment in ArgumentMarshaler.swift says this). Thus the fixed text has no `"beforeContent": ""` and no `"afterContent": ""`, and `countingJSON` counts all the contents as one string. The result has these two keys in each row, about 40 characters for each row with two contents. The escaped quotes of the fixed text compensate only a part of this. The error grows with the number of rows. The test has one row, so it does not find the error. `Sources/FoundationModelsMultitool/Capabilities/Web/Fetch.swift:213` has the same cause: `nextOffset` is `nil` for a full page, the count has no key for it, and line 215 adds it after the count. Count the fixed text with each key that the result has (for example an empty string for each content, and an offset), and add a test with many rows that checks the size of the JSON text of the full result.
    - [ ] `Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:149` `card/no-loss` — When also the smallest forms do not fit, the first text becomes a mark that is longer than the text. The search then ends with `wholeCount` 0, and line 149 calls `ModelText.fitted` for the first part. It gives the mark alone, also when `smallest[0]` is the full text. Example: the context is full (0 free tokens) and the snippet is `return 5;`. The model gets `[cut: characters 0 to 0 of 1 are shown. Read the rest in a runCode snippet: return fullText("<id>").slice(0);]` and not `5`. The text uses more tokens than the value, the value is lost for the model, and the snippet of the mark gives the same answer again while the context is full. The comment of the function says that the smallest form is the full text when that is smaller. Use `smallest[0]` when it is the full text, and add a test with 0 tokens and a short first text. The same applies to `fit(_:in:readingRest:)` in this file, which calls `ModelText.fitted` directly for a short MCP result or shell report.
    - [ ] `Sources/FoundationModelsMultitool/Rendering/SnippetAnswer.swift:108` `card/the-model-sees-a-string` — The model cannot see that a returned string that does not fit is a string. The string goes out with no quotes, and the mark does not name its type. A cut string with the text `{"a":...` and a cut object have the same form. There is also a case with no mark: when the JSON text does not fit, but the string itself fits, the model gets the full string with no quotes and no mark. The string `{"a":"b"}` then looks the same as the object, and the string `5` looks the same as the number. The comment in the test `theMarksLeadToTheEnd` describes this case. The only text about the two forms is in a code comment and in docs/GUIDE.md, and the model does not read them. Tell the model in the result that the text is a string (in the cut case and in the case with no mark), count this text in the budget, and add a test for each case.
    - [ ] `Sources/FoundationModelsMultitool/Rendering/FullTextStore.swift:9` `card/one-session-cannot-read-another` — The store does not always belong to one session, and the reason in the error is not always true. (a) `MultiTool.forked()` gives the same tool (MultiTool+Forking.swift), and `makeFork` of Router uses the tools of the source when the host gives no `surface`. The fork and its source then share the `RegistryHolder` and the store. Each one can read the full texts that the other one made after the fork, and the memory stays until the two sessions end. This comment and docs/SECURITY.md ("the same session") say that this is not possible. The comment in MultiTool+Forking.swift lists the state that a fork shares, and it does not name the store. (b) When the host gives a `surface`, as FoundationModelsACPAgent does, the fork has a new store, but its transcript has the marks of the source. `fullText(id)` then says "A full text is gone when the process starts again" (MultiTool+SandboxGlobals.swift:807, and the text for the model at line 408), and the process did not start again. Give each fork a store of its own with the rule for the texts from before the fork, correct the comments, name the true causes in the error, and add a test with `forked()`.
    - [ ] `Tests/FoundationModelsMultitoolTests/Fixtures/ModelTextBudgetFixtures.swift:9` `card/true-comments` — The comment says "FoundationModelsRouter gives no budget yet". This is not true: Router gives the budget (`SessionModelTextBudget`), and the test `theBudgetOfRouter` in RunCodeBudgetTests.swift uses it. The comment is also in a4bd5fcc. Say why the fixtures give a budget: a test can then write the exact limit.

    Facts for the person who corrects the engine findings:
    - RunCodeBudgetTests.swift:237: the code calls `reportFailure(value:)` only for a failed snippet. Thus the two expected values in the finding are in the opposite order. The failed run has the value, and the run that returns has no value from this call.
    - SiblingToolPathTests.swift:97: a mark is longer than 20 units, thus `output.utf16.count <= 20` cannot be true with this budget. Use a larger budget, or use the other name that the finding permits.

    Points with no finding:
    - 1: the cut is only in `ModelText.fitted`, and the share is only in `tokensForOneResult()`. Each path in the list of the order reads the budget.
    - 2: runCode, git diff, web fetch, MCP and shell read the context at the start. The free tokens are read at the end.
    - 3: the priority is correct, and the notes count. The order of the texts in the count is not the order in the result, so a real tokenizer can give a small difference at the joints. This was not measured.
    - 4: a cut is at a character boundary, the offset is in UTF-16 units, and the rest is complete.
    - 6: with no budget there is no cut.
    - 7: no use of the removed API stays in this repository. The siblings were not searched again, because this is a decision.
    - `Execute.swift:513` has a magic number in the tool rule, but the range did not change that line.
  timestamp: 2026-12-06T23:56:19.544334+00:00
- actor: claude-code
  id: 01m96wmn7a0dmvzh3776khtpk5
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — the parts snippet, limits and text budget; merged in limits-corrections
    - test: red — swift test on b3c464b5, 3695 of 3696 passed; the one failure is the watch test of ^2rh1e53
    - commit: b3c464b5 (limits-corrections), not pushed
    - review: findings — the parts snippet and limits are corrected in 1bfd0520, bb48ec56 and 5e19dfc3. The part text budget (f40ce150..a6ef13dc) has ten open findings, in the review comment before this one. The correction goes on the branch budget-corrections.
    - next: correct the ten findings, then one engine run on the complete state
  timestamp: 2026-12-06T23:57:15.370862+00:00
- actor: claude-code
  id: 01m96y81zwzh4s9739q81se0w8
  text: |-
    ### implement — changed (the ten findings of the text budget, branch budget-corrections, head 658fdba0)
    - evidence: e0bc9c21 (the corrections), 658fdba0 (merge of origin/main fbfebf7b). The branch starts from limits-corrections b3c464b5. One full `swift test` on 658fdba0 with Extras d66db41d, Router f5c836e1 and the registry 6514a953: 3718 tests in 308 suites, all passed, exit code 0. The new tests of the items 6 to 9 failed before the correction.
    - corrected items, in the order of the review comment:
      1. ToolErrorRecord: `list` is now `sentenceText`.
      2. GitDiffTests: the direct call with no budget compares the two full contents.
      3. RunCodeBudgetTests: the mail of a failed run has the value, and the mail of a run that returns has none. Each case has its own expected value.
      4. SiblingToolPathTests: the budget is now larger than a mark, and the test checks the size and the shown part.
      5. ModelTextRoom: the number in the binary search has a name.
      6. Diff and Fetch: the count has each key of the result. The tests use many rows, and the size of the complete JSON text.
      7. ModelTextRoom: a text that is smaller than its mark is never cut, also with 0 free tokens. The same rule is in `fit(_:in:readingRest:)`.
      8. SnippetAnswer: a string with no quotes comes after the line "[The return value is a string. It follows with no quotes.]". The line counts in the budget. There is a test for the cut form and for the form with no mark.
      9. FullTextStore: `MultiTool.forked()` gives the fork its own store, with a copy of the texts of that moment. The error and the docs name the true causes.
      10. ModelTextBudgetFixtures: the comment is true now.
    - known limit: for a fork of a fork with no `surface`, Router makes the tools from the tools of the first session. The second fork can then also read texts that the first session made after the first fork, and it cannot read the texts of the first fork. docs/SECURITY.md and the comment of the store say this. The correction is in Router.
    - next: one engine run of the review on the complete state.
  timestamp: 2026-12-07T00:25:19.612539+00:00
- actor: claude-code
  id: 01m96yhqc4pkntyn77dmx982bx
  text: |-
    ### review — findings (second review, the part by hand, state 658fdba0)
    - evidence: 3 findings — Sources/FoundationModelsMultitool/Rendering/SnippetAnswer.swift:113, Sources/FoundationModelsMultitool/MultiTool+SandboxGlobals.swift:808, Tests/FoundationModelsMultitoolTests/HostAndEmitterTests.swift:26. The read covers 1bfd0520, bb48ec56, 5e19dfc3 and e0bc9c21. No build and no test ran in a checkout.
    - The engine part is open. The result goes in a second comment.

    ## Review Findings (2026-12-06, by hand, 1bfd0520, bb48ec56, 5e19dfc3, e0bc9c21)

    - [ ] `Sources/FoundationModelsMultitool/Rendering/SnippetAnswer.swift:113` `card/no-loss` — A returned string that is smaller than its cut form is still cut, and the cut form can be larger than the budget that the mark alone fits in. This has the same cause as the earlier finding at ModelTextRoom.swift:149: the comparison does not have all the text of the cut form. `ModelTextRoom.fitting` compares the text with the mark only. The new line `stringLead` (59 units) comes before the mark, and it is not in the comparison. Evidence: the real files ModelTextRoom, SnippetAnswer, FullTextStore and ModelText (Extras d66db41d) in a small program outside the repository, with one token for each UTF-16 unit. (a) A string of 150 characters with 0 free tokens: the full JSON text has 152 units, and the model gets 193 units with no character of the value. The result is the same for 170 characters with 0 or 171 free tokens. (b) A string of 1000 characters with 150 free tokens: the model gets 194 units, and the mark alone has about 134 units and fits. docs/GUIDE.md says that a text that is smaller than its mark is never cut. Give the full JSON text when it is not larger than the smallest string form with its line. When the line and the mark do not fit together, but the mark of the JSON form fits, give a form that fits. Add a test for a string with a size between the mark and the line plus the mark, with 0 tokens, and a test for a room between these two sizes.
    - [ ] `Sources/FoundationModelsMultitool/MultiTool+SandboxGlobals.swift:808` `card/true-comments` — The error of `fullText(id)` does not name one true cause, and it then gives two false causes. This has the same cause as the earlier finding at FullTextStore.swift:9, part (b). The text says "The process started again, or another session made the result". A third case is real: the host closes the session and opens the same session again in the same process. Evidence in FoundationModelsACPAgent origin/main: `resumeSession` in Agent/SessionResume.swift calls `restoreColdRoot` for a session that is not live, and that function releases the old surface and composes a new one. The new `runCode` tool has an empty store, and the restored transcript has the old marks. The process did not start again, and the same session made the result. The same statement is in the text for the model at line 408. The list of cases in Rendering/FullTextStore.swift (lines 15 to 30) and the text about the life of the texts in docs/GUIDE.md do not have this case. Say that the session got new tools, for example because it was opened again, and correct the four places together.
    - [ ] `Tests/FoundationModelsMultitoolTests/HostAndEmitterTests.swift:26` `card/true-comments` — The comment of the suite says that `MultiTool` "forks by identity". This is false since e0bc9c21: `forked()` gives a copy with its own store. The same commit corrected the lines 36 to 41 of the same comment and not this line. Correct the sentence.

    ## The earlier findings
    - Snippet part (4): corrected. The new tests compare the full error text and the size in the span of each depth.
    - Limits part (10): corrected. The record, the one end event, the host marker, the late cancel, the environment text, the count note, HTTP 414 for the 8 providers and the names of the numbers are correct, and each behaviour has a test that fails without the correction. The path guard needed only the true reason in its comment.
    - Text budget part (10): 8 are corrected. The finding about a short text is corrected for JSON texts and for MCP and shell results, and not for a string with the new line (first finding above). The finding about the store is corrected for a fork, and the error text does not have all true causes (second finding above).

    ## Checked, with no finding
    - Budget: 0 tokens, an unknown budget, an empty text, and a text with the same size as its mark (it stays whole).
    - JSON size: the escapes of `GeneratedContent.jsonString` and of the count were measured for quotes, backslashes, line ends, control characters, accents and emoji. The count is never smaller. A slash counts one unit more, thus the cut can come a little early. Each key is in the count for many rows and for `nextOffset`.
    - `forked()`: the copy is made in one lock, each text is shared memory, two forks get separate stores, and a run that is active during the fork keeps its text in the source. docs/SECURITY.md agrees with `makeFork` of Router f5c836e1, also for the fork of a fork. An agent run of ACPAgent gets its own `runCode`, thus its own store.
    - The line about a string: it is in the count of the fixed text. A snippet cannot make it at the start of a result that is not a string, because such a result starts with JSON or with the failure summary. A snippet can write the same line in its console output or inside a string, and it then comes after the real start.
    - Merges: `git show --remerge-diff` is empty for fea63070, b3c464b5 and 658fdba0. No merge has a change by hand or a lost part.
    - Removed API: no Swift file on origin/main of a sibling repository uses `ResultRendererLimits`, `RenderBudget`, `renderBudget`, the two character limits or `resultLimits`. Each origin was fetched first.
    - The five tool rules, on the 78 Swift files of fbfebf7b..658fdba0: three reports, each on a line that the range did not change (ShellState.swift:584, Execute.swift:517, ShellRunner.swift:546). Thus no finding.

    ## State for the push
    - origin/main is now 605de58b, and 658fdba0 does not contain it. The merge has no text conflict (`git merge-tree`). The merged state has no test run.
    - next: correct the three findings, merge 605de58b, then one full test run. The card stays in review.
  timestamp: 2026-12-07T00:30:36.420037+00:00
- actor: wballard
  id: 01m96yt60amxk5827nfdhsb91k
  text: |-
    ### implement — changed
    - evidence: 4c9629bf on the branch session-catalog. `pageLimit` and the search use one step for the default and the minimum of 1. There is no upper bound for the search. swift test: 3717 tests in 310 suites passed.
    - next: review
  timestamp: 2026-12-07T00:35:13.546248+00:00
- actor: claude-code
  id: 01m970d11xfss48bqhvm78808w
  text: |-
    ### review — findings (second review, the engine part, state 658fdba0)
    - evidence: `review sha fbfebf7b..658fdba0`, run one time: 3 findings, 3 confirmed, 15 refuted, 70 tasks attempted, 0 failed, 0 skipped, 81 files reviewed. No validator matches docs/GUIDE.md and docs/SECURITY.md; the part by hand read the changed text about the budget and the fork in them. The tool rules of the engine read the main checkout and found no file for 6 new files. The five scripts by hand read all 78 Swift files of the state 658fdba0.
    - next: correct these 3 findings and the 3 findings of the part by hand (the comment before this one). The card stays in review.

    ## Review Findings (2026-12-06 18:30)

    From the engine, word for word:

    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Shell/Execute.swift:215` `swift/preconditions` — `snippetValue` returns the raw string with no assertion and no log when the output does not decode as a JSON object. The verb always writes its own output as JSON, so this branch is an unexpected condition that the code handles silently. If the decode failure is truly unexpected, add `assertionFailure(...)` and a production log that names the failure before `return .string(output)`. If a raw string is a valid input, state that in the doc comment and drop the guard into a plain branch with no surprise.
    - [ ] `Tests/FoundationModelsMultitoolTests/HardeningTests.swift:18` `test-integrity/no-test-cheating` — The test title says it checks the default settle period, but the body only asserts that executionTimeLimit is nil. The settle-period assertion is gone, so the test can pass while the default settle period is wrong. This is a weakened assertion: the replaced test checked more defaults than this one does. Add an assertion for the default settle period, using the constant the engine defines, so the body matches the title. Or shorten the title to state only what the body asserts. If the renderer defaults were dropped on purpose, say so in the title.
    - [ ] `Tests/FoundationModelsMultitoolTests/SnippetWholeOutputTests.swift:133` `reuse/reuse` — The new test aSecondReadThatSucceedsRemovesTheNote repeats the same state and verb setup again. This is the third copy in this file of a pattern that ShellExecuteTests already keeps in private helpers. Use the same shared construction helper as for line 89.
  timestamp: 2026-12-07T01:02:59.645536+00:00
- actor: claude-code
  id: 01m970dw8yh8vbvnx52v22h7wr
  text: |-
    ### implement — changed (the three findings of the second review)
    - evidence: branch budget-corrections, the fix is bcab64ff, with origin/main 73c22ce3 merged. Extras e19286f, Router e678ef3d, registry 6514a953. swift test on the merged state: 3747 tests in 313 suites passed.
    - SnippetAnswer: the answer compares the complete texts, with the line about a string and the mark. The first form that fits wins. When no form fits, the smallest complete form wins. SnippetAnswerBorderTests has a table: the sizes around 0, the line, the mark, the line with the mark and 1000, for a character with and without a JSON escape, with and without console output, and for each of them the rooms around each form. The table found one more case: a string with many quotes fits with the line, and its JSON text does not fit. This is corrected too.
    - fullText: the error and the text for the model name no cause. They say that the session does not have the text now, and that the model must run the snippet again. FullTextStore, docs/GUIDE.md and docs/SECURITY.md name the close and the open of a session.
    - The exception for a fork of a fork is out of FullTextStore and docs/SECURITY.md, because Router e678ef3d corrects it.
    - HostAndEmitterTests: the comment is true.
    - merge: ShellState had two sets for a command that never starts. One set stays, unstartedCommandIDs. The cancel test of main uses the argument limit of the system, because maximumCommandLengthBytes is gone.
    - next: review, then push
  timestamp: 2026-12-07T01:03:27.518374+00:00
- actor: claude-code
  id: 01m970dyerwr93n628jp2sasj0
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — the corrections up to 658fdba0
    - test: green — swift test on 658fdba0, 3718 tests passed
    - commit: 658fdba0 (budget-corrections), not pushed
    - review: findings — by hand: SnippetAnswer.swift:113, MultiTool+SandboxGlobals.swift:808, HostAndEmitterTests.swift:26; engine (fbfebf7b..658fdba0, 3 confirmed, 15 refuted, 0 failed, 0 skipped): Execute.swift:215, HardeningTests.swift:18, SnippetWholeOutputTests.swift:133; 22 of the 24 earlier findings are corrected
    - open question: which items of "Done when" about the sessions capability are still open
  timestamp: 2026-12-07T01:03:29.752379+00:00
- actor: claude-code
  id: 01m970m7sdcphaepd3q8n0n1at
  text: |-
    ### implement — changed (the three findings of the engine)
    - evidence: branch budget-corrections, the newest commit after 68526bc8. swift test: 3747 tests in 313 suites passed, with origin/main 73c22ce3, Extras e19286f, Router e678ef3d, registry 6514a953.
    - Execute.snippetValue: a report that is not a JSON object is an assertion failure and a log entry (shellReportDecodeFailed, level error). A release build gives the text to the snippet.
    - HardeningTests: the test checks the default settle period against ToolMount.defaultInlineSettleGrace.
    - SnippetWholeOutputTests: makeRoot, makeVerb and run have the setup for each test of the file.
    - Open items of "Done when": only the numbers of the sessions capability (16000, 300, and the page sizes). They are not in this branch. The shell, the paths, the web, MCP and the renderer have no number of the list.
    - next: review, then push
  timestamp: 2026-12-07T01:06:55.917213+00:00
- actor: claude-code
  id: 01m971mpzk5x2m27ahv6tmcyzw
  text: |-
    ### review — clean (the engine part of 4c9629bf)
    - the engine part of 4c9629bf is complete, 0 findings
    - evidence: `review sha 605de58b..73c22ce3`, run one time: 35 tasks attempted, 0 failed, 0 skipped. 3 findings confirmed and 7 refuted in the full range. None of the 10 is on a line of 4c9629bf. 48 files reviewed.
    - not checked: this result is only for 4c9629bf. It does not change the open findings of the other commits of this card. This pass did not read 4c9629bf by hand.
    - next: the open findings of this card stay open.
  timestamp: 2026-12-07T01:24:40.051980+00:00
- actor: claude-code
  id: 01m971x8ay9j0a1vkqst00pszq
  text: |-
    ### review — findings (third review, the part by hand, 658fdba0..8d1faa94)
    - evidence: 2 findings — Sources/FoundationModelsMultitool/Rendering/SnippetAnswer.swift:177, Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:144. They are in the description. The answer to the coordinator was "push": no text is lost, and main 73c22ce3 gives each string as JSON, cuts it at 4000 characters, and has no way to read the rest.
    - The six findings of the second review:
      1. SnippetAnswer: corrected for a counter with one token for each unit. The table of SnippetAnswerBorderTests on the code of 658fdba0: 135 of 192 cases fail. On 8d1faa94: 0 fail. The two new findings have the same cause, with a counter that is not a sum of its parts.
      2. fullText: corrected in all places. The text names no cause, and it is true for a session that is opened again, a fork, a fork of a fork and a new process. For an id that never existed, "no full text has the id" is true, but there is no snippet to run again. The test compares the two sentences of the error.
      3. HostAndEmitterTests: corrected (a comment).
      4. Execute.snippetValue: corrected. Each return of `call` is a JSON object: the report, or a correction. A cancelled command gives a report or throws. An inner call has no budget and never gets the pending envelope. Output with control characters, a null character, emoji and U+FFFF decodes. Thus no normal, background, cancelled or refused command reaches the assertion. No test covers the assertion or the log entry.
      5. HardeningTests: corrected.
      6. SnippetWholeOutputTests: corrected.
    - Fork of a fork: the removal of the text is true. Router e678ef3d gives `originalTools: forkedTools` to the fork, thus the next fork copies the store of that fork. ForkOfForkToolStateTests in Router covers it. The commit is on origin/main of Router.
    - Merges: `git show --remerge-diff` has changes by hand only in f8ce7ee4 (ShellState, FullTextStore, ShellExecuteTests, SECURITY.md). `unstartedCommandIDs` has the two uses, and `callEnded` and the cancel test of d458c96b stay. Each other file that main changed is equal to main, the session codes and the shared parameter texts too.
    - Removed API: no Swift file on origin/main of a sibling repository uses a removed name. The fetch of mlx-swift failed; its local origin/main does not import Multitool.
    - The five scripts on the 13 Swift files: two reports, each on an old line (Execute.swift:548 from 52372c8b, ShellState.swift:584 from d2f6446c). Thus no finding.
    - Not checked: the engine part of the new commits is open. No build and no test ran in a checkout. The new heads of Extras (cbc4509) and of the registry were not tested with this state. The long-string measurement with a real tokenizer used gemma-3-270m; the Qwen3 run with the real notice did not end in its time.
    - next: correct the two findings, then the engine part. The card stays in review. The items of "Done when" about the sessions capability are in the cards ^qbw78vh and 01M96RTSA310CA972S1P0JA6SB.
  timestamp: 2026-12-07T01:29:19.966980+00:00
- actor: claude-code
  id: 01m971xymmbrdt721wcrq8mcwc
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — the six findings of iteration 2
    - test: green — swift test on 8d1faa94, 3747 tests in 313 suites passed
    - commit: bcab64ff, 8d1faa94 (budget-corrections), in the branch integration (14ae7dbe)
    - review: findings — by hand, SnippetAnswer.swift:177 and ModelTextRoom.swift:144; the answer is push, because main is better with this state; the engine part of the new commits is open
    - the cause "the count does not use the complete text" is there for the third time. The next correction uses one rule: each size comes from the complete answer in its real order, and one function makes this text. If the cause comes back in the next review, the card is stuck.
    - open items of "Done when": the page sizes of the sessions, on the card 01M96RTSA310CA972S1P0JA6SB
  timestamp: 2026-12-07T01:29:42.804463+00:00
- actor: claude-code
  id: 01m972xth0b8d4qqvjz6ftp68b
  text: |-
    ### implement — changed (a token count is not additive)
    - evidence: branch budget-complete-count 24db5894, with origin/main 44ba00d4 merged. swift test: 3822 tests in 317 suites passed.
    - ModelTextRoom.fitting gets the function that makes the complete result from its texts. Each decision counts that text: the number of the full parts, the cut, and the smallest result. SnippetAnswer, the git diff and the web fetch make their result with the same function. The second room that counted the JSON form of a part is gone.
    - One count of a part alone is left. It is only the start of the search, for speed. When the result of this start does not fit, the search changes each part between its full text and its mark, and counts the complete result.
    - tests: SnippetAnswerCountTests tries each room from 0 to 520 tokens with six counters (one additive, three with groups of 3, 4 and 7 characters, two with groups of one kind of character), with and without console output and the notice. On the old code it gave 577 issues, and the error of 136 characters in 40 tokens is one of them.
    - next: review
  timestamp: 2026-12-07T01:47:07.168853+00:00
- actor: claude-code
  id: 01m973mnx3v2j6aqn8tnsxbqr8
  text: |-
    ### review — stuck (fourth review, the part by hand, 44ba00d4..24db5894)
    - evidence: 4 findings — Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:157, :209 and :199, Tests/FoundationModelsMultitoolTests/Fixtures/GroupingCounter.swift:18. They are in the description. The answer to the coordinator was "push", because no sibling repository mounts `git.diff` directly in its sources, and each `runCode` answer is better than on main.
    - why stuck: the cause "the count does not use the complete text" is there for the fourth time, in one place (line 157). An exact choice for each part needs one count of the complete result for each part, and this is the cost of the finding at line 199. Thus a person must decide between an exact result and a small cost. Proposal: for `runCode` (at most 2 texts), try the 4 combinations in the order of priority. For the diff, use a fixed small number of complete counts, and say in the code that the result is not exact.
    - Corrected: the first finding of the third review. With the tokenizer of gemma-3-270m, a long log and a long prose string with a console line, with the notice, and with the two together give the string form in 40 of 40 rooms, and no answer is too large. At most 1 token is not used. Near the full size, the model gets the full string. Near 0, an answer is larger than the room only when no form fits.
    - Not fully corrected: the second finding of the third review. The answer is not too large now, but the count of a part alone still has an effect.
    - Larger than the room when another form fits: 0 in 186291 checks with five grouping counters, 0 in 7421 checks with the gemma tokenizer, 0 in 884 diff checks with it, and 0 in the fetch checks. The same table on 44ba00d4 has thousands.
    - The search for a cut: it ends, because each step makes the range smaller, or makes the pair of tokens and units smaller. It keeps only a text that was counted and fits. The fetch leaves at most 7 tokens unused. Counts: at most 45 for a `runCode` string of 9000 to 12000 characters, at most 20 for a fetch. For a diff, see the finding.
    - Other callers: the shell report and the MCP result have one text, and the counted text is the complete text that the call returns. No other place uses `ModelTextRoom`.
    - Cut characters: a cut does not divide an emoji, a joined emoji, a combined character or CR LF, and `nextOffset` of the fetch agrees with the shown part. A cut of the JSON form can divide an escape sequence. This is not a loss: the kept text is the JSON text, and the offset is in that text.
    - The five scripts on the 8 changed Swift files: only GroupingCounter.swift has reports.
    - The merge 24db5894 has no change by hand, and it contains origin/main 44ba00d4.
    - not checked: the engine part of the new commits is open. No build and no test ran in a checkout. The measurements used only one real tokenizer (gemma-3-270m). The diff with 1000 changes ran only with a cheap counter.
    - next: the decision about the diff, then the corrections. The card stays in review. The page sizes of the sessions are open on 01M96RTSA310CA972S1P0JA6SB.
  timestamp: 2026-12-07T01:59:36.099464+00:00
- actor: claude-code
  id: 01m973mrzvnw5jefd970s7g43y
  text: |-
    ### finish iteration 4 — findings, with a decision of the coordinator (2026-12-06)
    - implement: changed — the count uses the complete result
    - test: green — 3822 tests passed on 24db5894; the full run on the new main (2666fc65) is in progress
    - commit: 24db5894 (budget-complete-count); the review says push
    - review: findings — the rest of the cause in ModelTextRoom.swift:157, the order of the search, the cost of a diff with many changes, the numbers in GroupingCounter.swift
    - The cause was there for the third time, so the card was stuck. This decision releases it:
    - `runCode` tries its four combinations with a count of the complete result, and is exact.
    - The diff never gives an answer that is too large when another form fits, with a test. Its choice for each text is not always the best one. The code and the documents say this, with the measured case (5 of 884 checks with the gemma tokenizer).
    - The number of complete counts of the diff is fixed for any input. A test with 1000 changes counts the calls of the counter. The reason for the number is in the code.
    - The card closes after this change and a clean review.
  timestamp: 2026-12-07T01:59:39.259238+00:00
- actor: claude-code
  id: 01m9757earm1en2c9wy3qcmsat
  text: |-
    Step record. Step: implement, the findings of the fourth review. Branch budget-fixed-counts, c903f3fb, with origin/main 7a22f438 merged.
    Outcome: complete, ready for review.
    Choice: a result with one or two texts (runCode, web.fetch, a diff with one change) counts the complete result with each combination of whole texts and marks, in the order of priority. When the first text is cut, the combination that shows the most of it wins.
    Diff with more changes: each change is counted alone in its at most four combinations. Then there are five counts of the complete result for the smallest results (the fewest tokens, and the four lengths of a Swift string), a binary search for the change that is cut, four combinations of that change, and at most two searches for the cut. The choice is not always the best one, and the code and docs/SECURITY.md say it with the measured 5 of 884.
    Measured by the test: 1000 changes in a room of 0 tokens need 6 complete counts (6013 before) and 4000 counts of one change.
    Cancel: each count looks at the cancel first.
    Limit of the rule: a fixed number of counts cannot find each form that fits for any possible counter. The tests compare with each form for eight counters. The gemma tokenizer was not run again.
    Evidence: the priority tests and the count test failed with the old code. One full swift test, exit code 0, 3838 tests in 318 suites passed, with swift-sdk 0286fc26.
  timestamp: 2026-12-07T02:27:19.512902+00:00
- actor: claude-code
  id: 01m976cp211dnejgwbwynegt9h
  text: |-
    ### review — findings (engine part, 2026-12-06)
    - range: `73c22ce3..aefae278`, all validators, one call of `review sha`
    - tasks: 105 attempted, 0 failed, 0 skipped
    - engine findings in the full range: 3 confirmed, 18 refuted
    - commits of this card in the range: those with this card in the message, from 16cd1e25 to 8d1faa94
    - findings of this card: none. The 3 confirmed findings are on lines of 106f919f and ebfa53dd, and they are on the card ^qbw78vh.
    - not read by the engine, because no validator matches: `docs/GUIDE.md` and `docs/SECURITY.md`.
    - five Swift tool rules gave a note that they found no file at `RenderBudget.swift`, `RenderBudgetTests.swift` and `RendererTrimTests.swift`. This is correct: c7269ffe and a0297aef removed these files.
    - The engine did not move this card and did not change its description. The engine read the state `aefae278`, not the later commits of the branches.

    step: review
    outcome: findings
    evidence: 0 findings of the engine on this card; 5 open items of the reviews by hand stay in the description — ModelTextRoom.swift:144, ModelTextRoom.swift:157, ModelTextRoom.swift:209, ModelTextRoom.swift:199, GroupingCounter.swift:18
    task: ^f06gyk4
  timestamp: 2026-12-07T02:47:39.841373+00:00
- actor: claude-code
  id: 01m976nzrth781kks1efm7vdqy
  text: |-
    ### review — findings (fifth review, the part by hand, 7a22f438..c903f3fb)
    - evidence: 1 finding — Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:225 (with docs/SECURITY.md:261). It is in the description. The answer to the coordinator was "push": the fault is in the text, and no tokenizer or host that exists today showed a worse result.
    - Earlier findings: the open finding of the third review and the four of the fourth review are corrected, and their boxes are checked.
    - `runCode`: exact. 0 bad cases in 7421 checks with the gemma tokenizer and in 186291 checks with five grouping counters. In random inputs, 25556 checks with the tokenizers of gemma-3-270m and Qwen3.5 and 165213 with eight other counters: 0 too large, and 0 show less of the value than 7a22f438.
    - Diff, the 884 gemma checks of the fourth review: 0 too large, and 0 with the first text cut without need (5 before).
    - Diff, random, 0 to 4 changes, gemma and Qwen3.5, 9651 checks: 0 too large, and 0 with fewer whole texts from the first text on than the best combination (687 on 7a22f438). 31 show less than 7a22f438 in a text after the first cut. In the 17 gemma cases that were listed, the loss is 1 to 6 characters, and in one case a text is a mark and not whole. The decision accepts this.
    - Fetch: 0 too large, and no bad offset.
    - Cost: 1000 changes need 6 complete counts with no room, and at most 29 with room. 4000 changes need at most 31. There are 4 counts of each change alone, and their text is approximately 3.1 times the JSON text. The largest amount of counted text was 42 times the JSON text, for 2 changes with one text of 600 KB (22 times on 7a22f438).
    - Binary search: it keeps only a result that was counted and fits. With a counter that is not monotone, fewer texts can be whole.
    - The claim that a fixed number of counts cannot find each form that fits for each counter is correct. The finding is that the text does not say it.
    - Cut: marks, offsets, joined emoji, combined characters, CR LF, empty texts, equal texts, 0 changes and 1 change are correct. The budget is read one time.
    - Cancel: a cancel in one of the first 31 of 32 counts gives CancellationError with no more counts. A cancel in the last count gives the complete result, which fits.
    - Public API: no change. With no budget, the full result goes back before the changed code.
    - Tests: each order is fixed, and none uses a clock. The five scripts on the six changed Swift files: no report.
    - not checked: the engine part of the new commits is open. No build and no test ran in a checkout. A cancel of a real `shell.execute` call with a budget was not run. The full run was on 7a22f438, and origin/main is now 6cfe1ca5 (a merge has no conflict, but it was not tested).
    - next: correct the text, then the engine part. The card stays in review.

    step: review
    outcome: findings
    evidence: 1 finding — Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:225
    task: ^f06gyk4
  timestamp: 2026-12-07T02:52:44.698759+00:00
- actor: claude-code
  id: 01m976pj76qnx89yx46r86vrjy
  text: |-
    ### finish iteration 5 — findings
    - implement: changed — the choice of `runCode` is exact, and a diff has a fixed number of complete counts
    - test: green — swift test on c903f3fb, 3838 tests passed. The run of the merge with main 6cfe1ca5 (d51933ba) is in progress.
    - commit: c903f3fb (budget-fixed-counts), in the next push; the review says push
    - review: findings — by hand, 1 finding about a text: ModelTextRoom.swift:225 with docs/SECURITY.md:261. The five earlier findings are corrected. The engine part is open.
    - decision: the behavior is accepted. No method with a fixed number of counts can be exact for each possible counter. The two real tokenizers gave 0 such cases in 9651 checks. Only the text must say it.
    - next: the text, and the deprecated `withValue` in ModelTextBudgetFixtures.swift:56
  timestamp: 2026-12-07T02:53:03.590424+00:00
- actor: claude-code
  id: 01m978502b8b7ypy1zkc2m3v5z
  text: |-
    The two open points are in commit 7c2c6843, which is on the branch `feed-texts` (head 0f02d2be, not pushed): the text about the limit of the diff choice in ModelTextRoom.swift and docs/SECURITY.md, and the deprecated `withValue` in ModelTextBudgetFixtures.swift.

    Step record
    step: implement
    outcome: done
    evidence: one full `swift test` of 0f02d2be, 3862 tests in 322 suites, all passed
    task: 01M96PDFC21MBKZQSB7F06GYK4
  timestamp: 2026-12-07T03:18:25.099935+00:00
- actor: claude-code
  id: 01m978jytfdxgv8fk7phbesa1p
  text: |-
    ### review — findings (engine part of d9f606a9)
    - range: `review sha aefae278..6cfe1ca5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 4 findings, 13 confirmed, 7 refuted.
    - findings of this card: 2, `Tests/FoundationModelsMultitoolTests/Fixtures/GroupingCounter.swift:18` and `:37`. They are in the new section of the description.
    - the check in the code: d9f606a9 adds the file, and the numbers are on the two lines at 6cfe1ca5. The statements are true for that state. 53d4538e, which is after the range and is on origin/main, gives a name to each size and writes the ranges with `UInt8(ascii:)`.
    - refuted by the engine, on a line of this card: `Diff.swift:363` `swift/immutability`, `ModelTextRoom.swift:213` and `:241` `duplication/duplication`
    - not checked: the engine part of the commits after 6cfe1ca5, also 53d4538e
    - next: check the two boxes against 53d4538e, and run the engine on the newer commits. The card stays in review.

    step: review
    outcome: findings
    evidence: 2 findings — Tests/FoundationModelsMultitoolTests/Fixtures/GroupingCounter.swift:18, :37
    task: ^f06gyk4
  timestamp: 2026-12-07T03:26:02.575658+00:00
- actor: claude-code
  id: 01m989mjpzrvkpkr6b55wcq7gn
  text: |-
    ### review — findings (engine part of 53d4538e and 7c2c6843)
    - range: `review sha 6cfe1ca5..498be0c5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 3 findings confirmed, 4 refuted.
    - findings of this card: 1, on a line of 53d4538e: `Tests/FoundationModelsMultitoolTests/GitDiffBudgetTests.swift:45` `completeness/invariant-propagation`. It is in the code at 498be0c5: the oracle `forms(of:)` sets `isContentCapped = mark.isCut` for each side, and `Diff.swift:415` sets the flag from all cut texts. The complete text is in the description, in the section of 2026-12-07 06:34. origin/main (80cbc5be) has no later commit that changes this file.
    - 7c2c6843: the engine part is complete, 0 findings.
    - not read by the engine, because no validator matches: `docs/SECURITY.md`, which 53d4538e and 7c2c6843 change.
    - The card stays in review: it has open boxes (the sections of 2026-12-06 20:55 and 20:49, and the new one).
    - next: correct the finding, then review again.

    step: review
    outcome: findings
    evidence: 1 finding — Tests/FoundationModelsMultitoolTests/GitDiffBudgetTests.swift:45; 42 tasks attempted, 0 failed, 0 skipped
    task: ^f06gyk4
  timestamp: 2026-12-07T13:03:38.719525+00:00
- actor: claude-code
  id: 01m98q8w565skv0tgcpvt2xf95
  text: |-
    ### review — 2026-12-07 (move of the session)
    - The fix of GitDiffBudgetTests.swift:45 (4192728e, branch sourced-numbers) is on main as 476b289b (main 6c541dcc, full run 4077 green). The other three boxes are corrected by 7c2c6843 and 53d4538e (survey of the comments; on main). No box is open.
    - Engine: `review sha b0b3384d..6c541dcc`: 0 findings (7 attempted). The tool rule code-hygiene/dead-code-swift failed: its fresh build of main fails at SessionsToolText.swift (Extras main has SessionDirectoryError.unknownMessage). The pin step (branch extras-mark-read: Extras dec6769, Router 70db1e65) corrects that build; then the engine runs again on the range.
    - next: the engine again after the pin step, then done.
  timestamp: 2026-12-07T17:01:55.238276+00:00
- actor: claude-code
  id: 01m98sxm5dwgc3sjr6r1txbb98
  text: |-
    ### review — clean, done
    - Engine: `review sha b0b3384d..6c541dcc` on the main checkout at main 8fce391e (pins of cb801b60, clean tree, built first): 0 findings, 7 attempted, 0 failed, each tool rule ran. With the review by hand of the earlier comments, no finding is open. The code is on main.
  timestamp: 2026-12-07T17:48:12.333450+00:00
position_column: done
position_ordinal: ffffffffc480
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

## Review Findings (2026-12-06 19:30, third review, by hand, 658fdba0..8d1faa94)

- [x] `Sources/FoundationModelsMultitool/Rendering/SnippetAnswer.swift:177` `card/complete-text` — The cut counts a text that is not the complete answer. `form(of:in:using:)` joins each fixed text (the line about a string, the console heading, the notice) and `ModelTextRoom.fitting` counts that join before the cut text (ModelTextRoom.swift:153 and 165). The answer has another order: line, value, console heading, console, notice. A real tokenizer does not give the same count for the two orders. `choice` (SnippetAnswer.swift:151) then counts the correct order, and refuses a string form that is 1 token too large. The model gets the cut JSON form, or no form fits. Evidence: the real files of 8d1faa94 and ModelText of Extras e19286f in a small program outside the repository, with the tokenizer of gemma-3-270m, and 40 rooms from 300 to 885 tokens. (a) A long string with one console line: the JSON form with its escapes in 37 of 40 rooms for a log, and in 40 of 40 for prose. The same program with the files of 658fdba0 gives 0 of 40. (b) A long string with `uncarriedReturnNotice`: the answer is 1 token larger than the room in 36 and 38 of 40. (c) With the console line and the notice: 1 token too large in 40 of 40. A string alone is correct in each room. No text is lost. Same cause as the SnippetAnswer.swift:113 finding of iteration 2 and the ModelTextRoom.swift:149 finding of iteration 1: the count does not have the complete text. Count the complete answer, in its real order, for each candidate. Add a test with a counter that is not a sum of its parts, for a long string with console output and with a notice: the answer fits, and it has the string form.
- [x] `Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:144` `card/complete-text` — The choice between the full text and the mark counts each part alone, and not the complete answer. Thus "the smallest complete text wins" is not true for a counter that puts characters into groups. Evidence: the same program, with one token for each 4 bytes, rounded up. An error message of 136 characters with the closing text "Fix." and 40 free tokens: the model gets 41 tokens. The form with the mark has 40 tokens and fits. The message alone and its mark alone have the same count, thus the code keeps the message. The comment of `choice` (SnippetAnswer.swift:136) and docs/GUIDE.md say that the complete texts decide. With one token for each UTF-16 unit, and with one token for each UTF-8 byte, the rule is true in all 74035 checks. Same cause as the two earlier findings of iterations 1 and 2. Compare the complete answers with the full part and with its mark. Add this case to SnippetAnswerBorderTests, which has only a counter of UTF-16 units.

## Review Findings (2026-12-06 20:00, fourth review, by hand, 44ba00d4..24db5894)

- [x] `Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:157` `card/complete-text` — The first choice "full text or mark" still counts each part alone, and the search corrects it only when the result of the start does not fit. When the start fits, the wrong choice stays, and a part with more priority is cut with no need. Same cause as iterations 1, 2 and 3, and the rest of the open finding at ModelTextRoom.swift:144. Evidence: the real files in a small program outside the repository, with the tokenizer of gemma-3-270m. A diff with one change and a room of 207 tokens. The new text alone has 35 tokens, and its mark alone has 35, thus the start keeps the new text. The complete result with the old text whole and the new text as a mark has 207 tokens and fits. With the two texts whole it has 208. The model gets 31 of the 118 characters of the old text, which has the priority. This occurs in 5 of 884 diff checks. It does not occur in 7421 checks of `runCode` answers with this tokenizer. With a counter of 3 units for each token, it occurs for `runCode` too: a string of 136 characters, a console text of 135 characters, the notice "[2 calls still run.]" and a room of 104 tokens. The answer is never larger than the room for this reason. The comment of `fitting` (line 130) says that a part is cut only when each part after it has its smallest form. Choose the form of each part with the complete result, and add a test that compares the shown part of the first text with each combination that fits.
- [x] `Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:209` `card/priority` — `smallestResult` starts with the first part, which has the most priority. Thus it replaces the return value with its mark, when the mark of the console output also makes the result fit. Evidence: one token for each 4 UTF-16 units, an object with 136 characters of JSON, a console text of 136 characters, and a room of 72 tokens. The model gets the mark of the value with 0 characters, and the full console text. The result with the full value and the mark of the console has 72 tokens too. docs/SECURITY.md and the comment of `SnippetAnswer.text` say that the return value has priority over the console output. Start with the last part, and add this case to SnippetAnswerCountTests.
- [x] `Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:199` `card/cost` — `smallestResult` makes and counts the complete result one time for each part, and it repeats this while a step makes the result smaller. The cost grows with the square of the number of parts. It runs when the marks of a diff do not fit, and no early exit can help then. Evidence, a diff with a content of 6 and 8 lines for each change, and a room that is too small for the marks: 100 changes, 610 counts and 10 MB of counted text (44ba00d4: 416 counts and 1 MB); 300 changes, 1812 counts and 92 MB (44ba00d4: 1218 counts and 3 MB); 1000 changes, 6013 counts and 1015 MB (44ba00d4: 4019 counts and 11 MB). With a very cheap counter, 1000 changes need 64 seconds (44ba00d4: 0.3 seconds). With the tokenizer of gemma-3-270m, 300 changes needed 67 seconds on a busy machine. The loop does not look at a cancel of the task, thus a cancel does not stop it. The path is only for `git.diff` that a host mounts directly with a budget. No sibling repository does this in its sources now. Give the search a number of complete counts that does not grow with each part, and stop it at a cancel.
- [x] `Tests/FoundationModelsMultitoolTests/Fixtures/GroupingCounter.swift:18` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants. The script reports 5 numbers on line 18 and 6 numbers on line 37 (the ranges of the digits and the letters). The file is new. Write the ranges with `UInt8(ascii:)`, and give a name to each size of a group.

## Review Findings (2026-12-06 20:55, fifth review, by hand, 7a22f438..c903f3fb)

- [x] `Sources/FoundationModelsMultitool/Rendering/ModelTextRoom.swift:225` `card/true-comments` — The text about a diff with more changes does not say its full limit. It says that the result is not always the best one, and that the answer is "the texts of the smallest result" when the smallest forms do not fit. In fact it is the smallest of five results (`smallestRows`, line 330), and another combination can be smaller and fit. Thus a diff can be too large although another form fits. docs/SECURITY.md:261 has the same gap: "a choice that always fits when the smallest form of each change fits, but it is not always the best one". Evidence: the real files in a small program outside the repository, with an estimate of 1/4 token for each ASCII character and 2/3 token for each other character, rounded up at the end. A diff with 3 changes and a room of 337 tokens: the answer has 338 tokens. Another combination has 337 and fits, and the code of 7a22f438 finds it. A counter that adds 0 to 8 tokens from a hash of the text: 43 of 1385 answers are too large although another form fits. With the tokenizers of gemma-3-270m and Qwen3.5 there are 0 such cases in 9651 random checks, and 0 in the 884 checks of the fourth review. Failure: a host author with such a counter reads the text and expects an answer that fits. Write in the code and in docs/SECURITY.md that a fixed number of counts cannot find each form that fits for each possible counter, that the answer can then be larger than the room, and for which counters the tests compare with all combinations. (corrected by 7c2c6843, review 2026-12-07)

## Review Findings (2026-12-06 20:49)

> Scope: the engine part, `review sha aefae278..6cfe1ca5`, run one time: 42 tasks attempted, 0 failed, 0 skipped. The engine reviewed only the lines that the range added or modified. The commit of this card in the range is d9f606a9. The lines are those of 6cfe1ca5. The fourth review already has these two findings in one checked box, and 53d4538e, which is after the range, corrects them. The two boxes are open because the reviewed state has the numbers.

- [x] `Tests/FoundationModelsMultitoolTests/Fixtures/GroupingCounter.swift:18` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants. (corrected by 53d4538e, review 2026-12-07)
- [x] `Tests/FoundationModelsMultitoolTests/Fixtures/GroupingCounter.swift:37` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants. (corrected by 53d4538e, review 2026-12-07)

## Review Findings (2026-12-07 06:34)

> Scope: the engine part, `review sha 6cfe1ca5..498be0c5`, run one time: 42 tasks attempted, 0 failed, 0 skipped. The engine reviewed only the lines that the range added or modified. The commits of this card in the range are 53d4538e and 7c2c6843. The lines are those of 498be0c5. The line of the finding is from 53d4538e. The engine gave no finding on 7c2c6843. Check in the code: the oracle `forms(of:)` sets `isContentCapped = mark.isCut` for each side, and `Diff.swift:415` sets the flag from all cut texts with `contains(where:)`.

- [x] `Tests/FoundationModelsMultitoolTests/GitDiffBudgetTests.swift:45` `completeness/invariant-propagation` — The `forms` helper sets `isContentCapped = mark.isCut` for each side in turn. When the left text is cut and the right text is whole, the right-side pass overwrites the flag with `false`, so the form reports no cut even though the left text was cut. The same flag must cover both sides of a change, so the oracle should combine them (for example, `||` with the existing value). The wrong flag changes the JSON text (`true` vs `false` differ in length), so the `smallest` value and the oracle's minimum can be wrong, and the budget tests can pass or fail for the wrong reason. Set the flag as the union of all cut sides, for example `form.changes[index].isContentCapped = form.changes[index].isContentCapped || mark.isCut`, or compute it once per change from the two marks before building the form. Add a check that a form with a cut left text and a whole right text has `isContentCapped == true`. (corrected by 476b289b, review 2026-12-07)