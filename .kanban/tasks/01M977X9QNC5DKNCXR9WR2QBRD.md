---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m978b54pczecazje3eay4cm7
  text: |-
    ### design — for the main session, no code yet (2026-12-06)
    A read of the code of 2f7a4801. No build, no test and no measurement ran. The paths are below Sources/FoundationModelsMultitool. "Rust" is the old tool in the repository swissarmyhammer (files: before ccec07894, shell: before a164bbdc2). A number that only copies Rust has no source, when Rust gives no reason.

    The numbers of this card
    - Capabilities/Git/Log.swift:120, default 20, and :62, range 1...200. Source: none. The card 01M48V90Q7SZFS78K85W0YEYA3 says "default and maximum to decide; for example 20 and 200". The `git log` command has no default count. A model can give 1 to 200. 201 is refused with a correction. `isCapped` tells of more commits.
    - Capabilities/Shell/ShellState.swift:784, default 10. Source: none (Rust DEFAULT_GREP_LIMIT gives no reason). A model can give each `limit`. `total` above `shown` tells of the cut. The description does not give the number.
    - Capabilities/Files/GlobEngine.swift:91, 10000 files. Source: none. Rust says only "performance optimization", but the walk, the dates and the sort are done for all files before the cut. Nobody can change it: `glob` has no `limit`, and the host has no setting. `capped` and `total` tell of the cut. The endpoint field `Query.glob` has the same cut.
    - Capabilities/Files/GrepEngine.swift:123, 2 context lines. Source: yes. Rust grep/mod.rs, DEFAULT_CONTEXT_LINES, commit 2c3a2f165: "a bare matching line is rarely enough for an agent to act on, so grep files leans toward ripgrep's common -C2 invocation". It cuts no match, and a caller can give each number. Keep it and write the source at the number.
    - Discovery/SampleSnippet.swift:20, 3 attempts. Source: none. Commit e0d7f78c says only "bounded at 3 attempts". A host that makes SampleSnippetConfig can change it. A host that gives only `sampleModel` cannot. At the limit, the result has the signatures and no snippet, and nothing tells it.

    Other numbers with no source that cut a result or refuse a correct call, and that no card has
    - Capabilities/Git/Show.swift:85, 1000 lines, for a file and for a full commit with its patch. `isCapped` tells it, but no argument reads the rest. This is the worst one.
    - Capabilities/Git/Commit.swift:125, 200 files. `isCapped` tells it, but no argument reads the rest.
    - Capabilities/Git/Blame.swift:162, 1000 lines. `isCapped` tells it, and `startLine` reads the rest.
    - Capabilities/Files/Read.swift:74, `offset` at most 1000000, and :81, `limit` at most 100000. Rust, no reason. A correction refuses the call. Also in Blame.swift:74 (`startLine`, `endLine`) and in `Query.file` of the endpoint.
    - Capabilities/Files/Write.swift:88, 10 MiB of content. Rust, no reason. A correction refuses the call.
    - Capabilities/Files/GlobEngine.swift:94, 1000 characters of a pattern. Rust: "might cause performance issues", no measurement. A correction refuses the call. The `glob` filter of `grep` has no such limit.
    - Capabilities/Files/Hashline.swift:39, 50 lines. A line anchor that moved more than 50 lines is not found. Rust, no reason.
    - Capabilities/Files/LineDiff.swift:54, 1000000 cells. A larger change becomes one replacement of the full region, and nothing tells it. The comment gives a reason and no measurement.
    - Capabilities/Files/GrepEngine.swift:133, the first 8 KiB decide if a file is binary. Rust, no reason. The result does not name a skipped file.
    - Capabilities/Web/WebConfiguration.swift:171, 5 MiB of a page, and :173, 10 redirects. Only a host can change them. The answer tells each. The old web.md has the numbers and no reason.
    - Capabilities/Web/ProviderCooldowns.swift:24, 60 s, and :27, at most 600 s. Nobody can change them. A note tells the skip. A Retry-After above 10 minutes becomes 10 minutes, so the search asks before the time that the service gave.
    - changeLogCapacity 1024 in Capabilities/Sessions/SessionsGraph.swift:130, Capabilities/Files/FilesGraph.swift:76 and Capabilities/Snapshots/SnapshotsGraph.swift:65, and 256 in Capabilities/MCP/Registry/MCPServersGraph.swift:22. A slow subscriber gets RESYNC_REQUIRED. ChangeLog of Extras has the default 1024, also with no reason.
    - MultiTool.swift:539, 3 levels of a nested runCode. An error tells it. The comment has a reason and no measurement.
    - Capabilities/MCP/Registry/MCPServerRegistry.swift:144, 64 characters of a server name. An error tells it.
    - Capabilities/Shell/Execute.swift:281, the last 32 lines. `outputNote` tells it, and a snippet also gets the full output. Rust, no reason for 32.
    - Invocation/SnippetRepair.swift:55, 5 edits. The source has a case with two edits. After 5, the model gets the first syntax error.
    - Invocation/ToolReturnLedger.swift:64, 512 values. After this, a notice does not come, and nothing tells it. No result is cut.
    - Suggestion lists and labels: MultiTool.swift:1900 (3), Discovery/UnknownToolHint.swift:185 (3), the group verbs in the same file (8, and it tells the rest), Capabilities/Files/EditMatch.swift:796 (3), MultiTool+Background.swift:30 (60 characters), Execute.swift:551 (80 characters).

    Numbers that a card has already
    - 01M96QQ7SVPME2E8FAPBANQVPB: ShellRunner.swift:77 (10 MiB), the 1 MiB in OutputChunkStream.swift:299, and the binary sample of OutputBuffer.swift.
    - 01M96RTSA310CA972S1P0JA6SB: SessionSearchRequestReader.swift:80 (20) and SessionTranscriptSearcher.swift:252 (20).
    - 01M96VF9WWWG26ZE5XCK02053S: the four numbers of BackoffPolicy.swift.
    - 01M7SY6A33T5FEKCS8245E2JWW: the three hits for each session in SessionsToolText+Search.swift:66 ("at most three lines"). Write this at the number.

    Numbers with a source: the maximum values of the web providers, APISurface.swift:170 (a measurement), YAMLLoader.swift and EntityMatcher.swift (the Rust code that they must agree with), OutputProgressCollector.swift (card 2ny3k6k). GitPatch.swift:268 (3 lines) is the default of `git diff`, but the comment does not say it.

    The cursor of the log is wrong
    - The text of `isCapped` says: give the sha of the last commit as `ref`. LibGit2Log.swift pushes this commit as the start of the walk, so the next page gives it a second time.
    - It can also LOSE commits. With a merge, the last commit of a page is on one branch. The next page gives only the ancestors of that commit, and the rest of the other branch is in no page.
    - `sha~1` removes the repeat, but not the loss.
    - A correct page needs the same start sha and a count to skip (`git log --skip`). The order of one start sha is fixed.

    The recommended rule for log, show, commit, blame, glob, grep and grepHistory
    1. In a snippet, a call with no `limit` gives everything. This is the rule of 01M96PDFC21MBKZQSB7F06GYK4: a value in a snippet uses no tokens of the model. `files.grep` and `files.read` do this today.
    2. With a `limit`, the call gives that count. The minimum is 1 and there is no maximum. The result tells if there is more.
    3. When a host mounts the verb directly, the call has a text budget. The result then has the rows that fit, and it tells the next call. Today log, show, commit, blame, glob, grep and grepHistory have no cut by the budget on this path. So rule 1 must not go to main without rule 3.
    4. `runCode` cuts only its own answer, with `fullText(id)` for the rest. This does not change.
    5. Each loop reads the cancel of its task.

    Why not pages in a snippet
    - log: libgit2 reads and sorts the complete history before it gives the first commit (revwalk.c, limit_list and sort_in_topological_order). So `limit: 20` pays the full walk today, and N pages pay N full walks.
    - glob: the order is the date of the files. Each page needs the full walk again, and a changed file moves between the pages.
    - grepHistory: the scan reads all lines today, because it counts `total`.
    - grep: a page could continue at a file and a line. It saves memory, but the files can change between the pages.

    The cost, from a read of the code and not measured
    - 100000 commits: one walk, one read of each commit, and about 20 MB of JSON (about 200 bytes for each commit). With `path`, there is also one tree diff for each commit, as today when the path has few commits.
    - 1000000 files: the same walk, dates and sort as today. New is only the transport of about 60 MB of JSON.
    - A file of 100 MB with `grep`: the code holds the bytes, the text, all lines and all matches at one time. This is so today. To read the file line by line removes most of it.
    - Each result goes through JSON two times (ArgumentMarshaler.renderOutput, then JSCInterpreter.jsValue). The memory is some times the size of the JSON.
    - Cancel today: the cancel reaches the task of the inner call and runCode ends, but no loop in Files, Git or Shell reads it. The walk continues to its end and holds a thread. For libgit2, a hide callback that hides each parent after a cancel ends the walk early. The status list of libgit2 has no such place.

    Exceptions
    - The context lines of `grep`: a form of the answer with a source, and not a cut.
    - The attempts of SampleSnippet: a loop with a model has no natural end. The host must give the number, with no default.

    Order of the work
    1. The cancel in each loop, and the wrong text of the log cursor.
    2. One function for "the rows that fit" on the direct path. Start from SessionsToolPageText.
    3. log, show, commit, blame and glob. Also the maximum of `offset`, `limit` and the lines.
    4. grepHistory, after the branch of 01M96QQ7SVPME2E8FAPBANQVPB is on main.
    5. The sources of the context lines and the other numbers with a source.
    A trap: LibGit2Log.swift adds 1 to the limit. With no maximum, the largest integer stops the process with an overflow.

    What changes
    - Texts: the descriptions and guides of Log, Show, Commit, Blame, Read, Glob and GrepHistory, and the golden files.graphql (the texts of `total` and `capped`). The git table of docs/GUIDE.md has no number. No skill has one.
    - Tests: GitLogTests (the default, and the limit out of range), GitShowTests, GitBlobReaderTests, GitCommitTests, GitBlameTests, FilesGlobTests, FilesGraphTests, ShellHistoryOpsTests. New: a merge history with no lost commit, and a cancel that stops a walk.
    - Public API: only SampleSnippetConfig (`defaultAttemptLimit` and the default of `attemptLimit`), and then the functions that take `sampleModel`.
    - Siblings on origin/main: no use of these numbers or of SampleSnippetConfig was found. FoundationModelsACPAgent uses the verb names in tests and gives no limit to grepHistory. `isCapped`, `capped` and `total` keep their names.

    Open for the user: the large answer of `return await tools.git.log({})`, the attempts of SampleSnippet, and the scope of the other numbers.
  timestamp: 2026-12-07T03:21:46.902051+00:00
- actor: claude-code
  id: 01m978dxm8nz34s9ajcah56b9g
  text: |-
    ### The card is split (coordinator, 2026-12-06)
    Now, with no decision of the user:
    - (a) `git.log` has a `skip`, as `git log --skip`. The text tells a model to read more with `skip`, and not with the sha of the last commit as `ref`. Tests: a history with a merge that loses commits today, and the commit that comes two times.
    - (b) `git.show` and `git.commit` say when they cut, and give a way to the rest. `git.blame` is in the same group.
    - (c) Each loop of the files, git and shell searches reads the cancel, with a gate test for each: the walk stops when `runCode` ends. The files loops wait for 01M96RS7X5DPXZJSSFCP0JMSGX, and the shell loop waits for 01M96QQ7SVPME2E8FAPBANQVPB.
    - (d) A `limit` has no maximum.

    Held for the answer of the user:
    - What a call with no `limit` gives. The 20 of `git.log` stays until then, with a comment at the number that says that it has no source and names this open decision. The question is the share of the free room that one tool result can use.
    - The measured cost, in tokens with the tokenizer of Qwen3.8-27B, on our own main with 1479 commits: 20 commits are 2035, 200 commits are 20304, and all commits are 144642.

    The numbers of the write, web, change log and nesting code are on 01M978CSHFVV5R00C3J442P8YS.
  timestamp: 2026-12-07T03:23:17.512195+00:00
position_column: doing
position_ordinal: a480
title: The git log and other verbs have counts with no source
---
## Why
The rule of the user is: no limit, size, count or timeout without a named source. The coordinator found `Log.defaultLimit`, and a search found more. The commit 09806b4c of 2026-10-06 made the number of the log, and the code names no source for it.

## The places (Sources, on main 2f7a4801)
- `Capabilities/Git/Log.swift:120`: `defaultLimit = 20`, and `LogArguments.limitRange = 1...200` in the same file.
- `Capabilities/Shell/ShellState.swift:784`: `defaultGrepResultLimit = 10`. The branch of 01M96QQ7SVPME2E8FAPBANQVPB changes this file, so wait for it.
- `Capabilities/Files/GlobEngine.swift:91`: `defaultMaximumResults = 10_000`.
- `Capabilities/Files/GrepEngine.swift:123`: `defaultContextLines = 2`.
- `Discovery/SampleSnippet.swift:20`: `defaultAttemptLimit = 3`, which is public.

Not here: the limit of 10 MiB of the shell output (01M96QQ7SVPME2E8FAPBANQVPB), and the two numbers of the session search (01M96RTSA310CA972S1P0JA6SB).

## Work
- [ ] For each place, find the source: a document of a service, a measurement, a convention of the tool that it copies, or an earlier decision on this board. If there is one, write it in the comment at the number.
- [ ] With no source, follow the rule of the lists: with no `limit`, the result has what fits, and it tells how to get the rest. A `limit` has no maximum.
- [ ] Design first. These verbs run in a snippet of `runCode`, so their result is a value of the snippet, and not the text that a model reads. Say what "fits" means there: what a snippet gets from `tools.git.log({})` in a repository with 100000 commits, how long it takes, and how `runCode` cuts the answer. A cursor for the log exists already: the sha of the last commit as `ref`. Check that it does not give one commit two times.
- [ ] Send the design to the main session before the code.

## Acceptance
- [ ] Each number in the list has a named source or is gone. The descriptions that a model reads, the guide and the goldens agree with the code. #no-made-up-limits