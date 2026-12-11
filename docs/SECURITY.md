# Security model

A `runCode` snippet executes inside a fresh, deny-by-default JavaScriptCore
sandbox (`JSCInterpreter`, `Sources/FoundationModelsMultitool/Interpreter/JSCInterpreter.swift`).
Nothing beyond JavaScriptCore's own standard ECMAScript environment (`Math`,
`JSON`, `Array`, `Object`, …) is reachable except a small, fixed set of
globals this package injects. There is no filesystem, network, process, or
Objective-C/Swift bridging access of any kind — a fresh `JSContext` simply
has none of that, and this package never adds any.

## Injected globals

The only globals beyond JavaScriptCore's standard ECMAScript environment that
a fresh `runCode` sandbox can reach:

- `console`
- `tools`
- `help`
- `docs`
- `status`
- `wait`
- `cancel`
- `elicit`
- `notify`
- `progress`
- `fullText`

`console` is a minimal `console.log` shim that appends its arguments to the
captured console output (`ResultRenderer`); it is not the browser/Node
`console` and has no other methods. `tools` is the namespace every wrapped
`Tool` is bound under (`tools.<name>`, or `tools.<group>.<name>` for a
grouped tool) — each `tools.*` entry is a native bridge into exactly one
wrapped `Tool`'s own `call(arguments:)`, nothing else. `help()`/`docs(name)`
are read-only introspection over the same rendered `APISurface` the
registry-backed selection tier (`FoundationModelsMetadataRegistry`'s
`MetadataSearcher`/`SelectionTier`) and `searchTools` use — they cannot mutate
anything.

`status()`, `cancel()`, `elicit()`, `notify()`, and `progress()`
reach exactly one thing: the ambient `ToolContext` the session bound around
this `runCode` call — its own `RunPlane` and its own upstream event
sink, never another session's. Each is bounded by what that surface itself
allows:

- `status()` and `cancel()` are the **background runs**, which carry
  envelopes and outcomes only. A finished run reports its terminal event —
  the short report the tool returned plus the run's identifier. Router carries
  that report whole, so each tool keeps its own report short (`BackgroundTool`).
  The caps are listed in "The detail of a finished background run" below.
  `status()` reports
  a running run's token, op, kind, and latest progress, never its output. An
  unknown completion token is a reportable no-op, not a throw: one snippet
  cannot probe another session's tokens, because the run plane it reaches is
  its own session's.
- `elicit()` asks the user a question mid-snippet through
  `ToolContext.elicit`, the same path a wrapped `Tool` uses. The request is
  the restricted MCP form/URL schema, decoded by the `ElicitationRequest` of
  FoundationModelsExtras, so a snippet can neither widen the schema nor reach
  the user by any other route. `elicit("question")` sends a form with one
  required string field, `answer`, and an accept gives the text as
  `content`. `elicit({ message, url })` accepts only an absolute `http` or
  `https` URL with a host. The five helpers `elicit.confirm()`,
  `elicit.choose()`, `elicit.chooseMany()`, `elicit.askText()` and
  `elicit.askNumber()` are properties of `elicit` that a snippet cannot
  write or delete. Each one sends a form with the one required field
  `answer` on the same path, and an accept gives the plain value of that
  field as `content`. A bad argument throws before a request goes to the
  user. `ToolContext.elicit` checks each
  accepted answer against its form, and changes an answer that is not valid
  to a decline. Each call resolves to `{ action, content, reason }`.
  `content` is `null` unless the user accepted, and `reason` is the reason of
  a decline or a cancel, or `null`.
- `notify()` and `progress()` enqueue one event apiece onto the session's
  outbox and return nothing. They cannot read anything back.

Outside a session — a `MultiTool` constructed and called directly, with no
ambient context — there is no session to reach: `status()`,
`cancel()`, and `elicit()` reject with a named, repairable error, and
`notify()`/`progress()` are silent no-ops. None of the five traps.

`fullText(id)` gives the full text of a `runCode` result that did not fit in the
context of the model. It reaches only the texts that the `runCode` tool of this
session keeps in memory. An id that the tool does not have throws an error.

A fork of a session gets a copy of the texts of that moment. After the fork,
neither session reads a new text of the other. When the host gives new tools to a fork, the fork has no old text.

`wait` reaches nothing. The sandbox `wait()` is removed: a snippet that waits
for a background run holds the model for every session on it, and a settled
run comes back to the session as mail. The name stays only so that a call to
`wait()` throws a repair text at once, in a session or outside one.

Every `tools.*` call is validated (`ArgumentMarshaler`, `ToolInvoker`) before
it ever reaches the wrapped tool: a malformed call fails with a repairable
error text fed back to the model, never a crash, and never anything beyond
that one tool's own `call(arguments:)`.

## Questions from an MCP server

An attached MCP server asks the user a question with `elicitation/create`.
`MCPServer` (`Sources/FoundationModelsMultitool/Capabilities/MCP/`) sends the
question only to a run of this session, or to the `elicitationHandler` of
the host:

- **The link to the call.** Each `tools/call` sends its request id as
  `_meta.progressToken`. A question whose `_meta` holds that token goes to the
  `ToolContext` of that call. A question with no token, or with a token that
  names no call in flight, goes to the one run that holds each call in
  flight. When the calls in flight are of two or more runs, `MCPServer` does
  not select one: the question goes to the handler of the host, else it ends
  with `cancel`.
- **The restricted schema.** The `ElicitationRequestedSchema` of
  FoundationModelsExtras decodes the wire form schema. A schema outside the
  subset gets `decline`, and a URL that is not valid gets `decline`.
- **A headless session.** When no person can answer (`userPresence` is
  `.headless`), the client does not declare the elicitation capability, and
  each question ends at once with `cancel`. No run and no handler gets it.
- **The reason on the wire.** Each decline or cancel that `MCPServer` makes
  itself puts its reason in `_meta.reason` of the result.
- **A held URL flow.** A URL flow waits for its completion on its own
  connection. A disconnect or a reconnect ends each such flow with `cancel`
  and a reason, thus no run and no handler waits for ever. A newer URL flow
  of the host's handler under the same elicitation id ends the earlier flow
  with `cancel` and a reason. The earlier flow never sends `accept`, because
  its completion did not come.

## The web capability

The web capability (`Sources/FoundationModelsMultitool/Capabilities/Web/`)
gives a snippet the two verbs `tools.web.search` and `tools.web.fetch`. It does
not change the sandbox. The sandbox itself has no network access, and it gets
no new global. A snippet gets network access only from a mounted tool, the same
as it gets file access from the files capability. The web verbs are such tools.

- **Off by default.** The web capability is off by default. A host that does
  not call `withWeb` on the builder renders no `tools.web` namespace, thus a
  snippet has no web verb to call.
- **The URL guard.** `WebAddressGuard` checks the URL of each request before the
  request goes out. It refuses a scheme other than `http` and `https`, a URL
  with user info (`user:pass@`), a blocked host name (for example `localhost`
  or `metadata.google.internal`), and a blocked host suffix (`.local`,
  `.localhost`, `.internal`). Then it resolves the host and checks each
  address. One address in a blocked range (for example a loopback, private,
  link-local, or multicast address) is sufficient for a refusal. The
  link-local range includes the cloud metadata address `169.254.169.254`. The
  guard also checks each redirect hop. It refuses a hop back to a URL of the
  chain at once, as a loop (RFC 9110, section 15.4). It stops a request after
  `WebFetchPolicy.maxRedirects` hops (default 20, the limit of the Fetch
  standard, section 4.5 "HTTP-redirect fetch"). A value above 20 has no
  effect: `URLSession` itself stops a chain after 20 hops (a test measures
  this; Apple does not document it). A refusal is a `correction`
  value that the snippet reads, not a thrown error.
- **Known limit: DNS rebinding.** The guard resolves the host, and then
  `URLSession` resolves it again to connect. A DNS server that gives a
  different address the second time (DNS rebinding) can pass the guard. A host
  that must stop this uses a network policy outside the process.
- **Keys.** Keys stay in Swift. The capability uses a key only to make the
  `URLRequest` of its provider. `tools.web.*` has no key parameter, thus the
  sandbox and the model never see a key. `WebAPIKey` shows
  `WebAPIKey(<redacted>)` in its `description`, its `debugDescription`, and its
  `dump` output. Before the error text of a provider goes into `notes` or
  `correction`, the capability replaces each key value in it with
  `<redacted>`.
- **Page content is untrusted data.** A fetched page and a search snippet are
  data from outside. Such text can contain instructions that try to control
  the model. The capability does not remove that text. The host must know that
  the model reads it.
- **SearXNG.** The base URL of a SearXNG instance (`searxng(URL)`, or the
  `SEARXNG_URL` variable) is host configuration. The guard does not check the
  search request to that base URL, because a SearXNG instance on the local
  network is a normal case. The guard still checks each redirect hop of that
  request, and each result URL that a snippet fetches.

## Tool modes and the shell

Each `MultiTool.Builder` has a tool mode, the `ToolMode` of
FoundationModelsExtras. The host gives the mode in
`MultiTool.Builder(mode:sandboxProbe:)`. The `mode` argument has no default
value, so each host must give the mode.
The [Modes](GUIDE.md#modes) section of the guide gives an example.

- **`open` mode** has all capabilities: files, shell, git, snapshots, web,
  environment, MCP servers over stdio and over HTTP, sessions, and operation
  tools.
- **`sandboxed` mode** has files, git, snapshots, web, environment, MCP
  servers over HTTP (or in memory), sessions, and operation tools. It has no
  shell and no MCP server over stdio, because the App Sandbox does not let a
  process start a child process.
- **The check of the process.** `buildRegistry()` and `build()` call
  `ToolMode.validate(probe:)` of FoundationModelsExtras first. In a process in
  the App Sandbox, `open` mode throws `ToolModeError.openModeInSandbox`.
- **The refusal of a child process.** In `sandboxed` mode, a builder with
  `withShell`, or with an MCP server that connected over a
  `StdioServerProcess`, makes `buildRegistry()` throw a
  `MultiToolBuilderError` with the kind `.notAvailable(mode: .sandboxed)`. The
  message gives the fix for that capability. A `StdioServerProcess` made with
  `mode: .sandboxed` starts no process: its `respawn()` throws
  `StdioServerProcessError.notAvailable(mode:)`.
- **Git.** The git capability of this package is read-only and does not
  push. In `sandboxed` mode, a host that pushes a repository cannot push over
  SSH. A push over HTTPS with a token works (D101).

**There is no command sandbox.** In `open` mode, `tools.shell.execute` runs
each command with `/bin/sh -c`, with the rights of the user that runs the
host process. The command can read, change and delete each file that the user
can, and it can use the network. The path guard of the files capability does
not apply to a shell command. Until Step 4 (D174), the shell of OpenTestudo
has no guard. A host that mounts the shell must accept these rights, or use
`sandboxed` mode.

## What the watchdog and caps bound

- **Execution time** — a `runCode` call has at most one outer timeout: the
  tool-level timeout `MultiTool.timeout(from:)`. Its value is
  `MultiToolConfiguration.executionTimeLimit`, which defaults to `nil`: no
  timeout. A background tool has no clock unless the host asks for one, the
  same as the shell `execute` tool with no `timeout`, and the caller cancels
  the run when it must end. When the host sets a value, each
  progress event of the snippet resets this timeout. When the timeout ends,
  the engine cancels the run, and the call ends as timed out. The same
  timeout bounds a snippet that continues in the background after the call
  answers its completion token. The sandbox has no clock of its own. The
  interpreter's watchdog (`JSContextGroupSetExecutionTimeLimit`) is only a
  short poll: at each poll it examines whether the task of the run is
  cancelled. Thus a runaway JS loop stops at the next poll after the
  cancellation, and a snippet that waits for a `tools.*` call ends at once
  and cancels the pending call. The interpreter that a `MultiTool` gets
  through its `interpreter:` parameter has no clock either, thus the
  tool-level timeout bounds it the same way. A `JSCInterpreter` run directly,
  outside any `MultiTool`, has no timeout: it ends only when its snippet
  ends, or when its task is cancelled.
- **Inner-call time** — each `tools.*` call inside a snippet runs to
  completion under `RunBinding.innerCallMount`, and that mount states no
  timeout. A snippet cannot call `tools.runCode`: that call gives a
  corrective and runs nothing. The tool-level timeout of the outer `runCode`
  call, when the host sets one, bounds each inner call.
  When that timeout cancels the outer run, the cancellation goes to each
  inner call in flight.
- **Web time** — the web verbs have no clock of their own.
  `tools.web.fetch` has no `timeout` argument, a search provider has no
  timeout, and the `URLSession` that the capability uses has no request or
  resource timer. The tool-level timeout of the outer `runCode` call bounds
  each web request, through the same cancellation.
- **Cancellation** — cancelling the Swift `Task` running
  `MultiTool.call(arguments:)` stops the in-flight snippet through the
  same watchdog poll, cancels each pending `tools.*` call, and
  propagates `CancellationError` — no leaked interpreter thread, no
  semaphore deadlock.
- **Text that the model reads** — this package has no size limit of its own.
  The host gives the limit with each call (`ToolContext.modelTextBudget`),
  because it knows the context of the model. A text that does not fit is cut
  with `ModelText.fitted` of FoundationModelsExtras, and a mark at its end gives
  the shown part, the total length, and how to read the rest. When the host
  gives no budget, or does not know the free tokens, there is no cut. This is
  also true when the token counter of the host fails; the log then gets a
  record. This limit applies to these results:
  - The result of the outermost `runCode` call. The return value has priority
    over the console output. Notices, notes and the repair directive are never
    cut. For a failed snippet, the message has priority over the errors that the
    `tools.*` calls returned. `fullText(id)` gives the full text to a snippet.
  - An MCP server tool, `git.diff`, `web.fetch` or `shell.execute` that a host
    mounts directly on a session. A diff with one change has an exact choice, as
    `runCode`: the old text has priority over the new text. A diff with more
    changes has a choice that is not always the best one. In 5 of 884 checks of a
    diff with the tokenizer of gemma-3-270m, such a choice cut a text that another
    choice shows whole. The exact choice would count the complete diff one time
    for each combination of its texts. Now the number of these counts does not
    grow with each change. In addition, the counter reads each change alone four
    times.

    Such a diff can also be larger than the free tokens although another choice
    fits. A fixed number of counts cannot find each choice that fits for each
    possible token counter. The tests compare with all choices for a counter that
    divides the number of characters, UTF-16 units or UTF-8 bytes by a number, and
    for one that makes groups of characters of one kind. An estimate of 1/4 token for an ASCII character
    and 2/3 token for each other one gave 338 tokens in a room of 337, and another
    choice had 337. In 9651 checks with the tokenizers of gemma-3-270m and Qwen3.5
    there was no such diff.
- **Values in a snippet** — a value that a `tools.*` call gives to a snippet
  has no character limit, because it uses no tokens of the model. This is true
  for the result of an MCP server tool, the texts of `tools.git.diff`, and the
  page of `tools.web.fetch` with no `maxCharacters`.
- **Disk of the web pages** — the body of a page has no size limit (the
  decision of the user, 2026-12-07: "No limit, to a file"). It goes to a file
  in `WebFetchPolicy.pageDirectory`, and nothing removes the file. A body with
  no end fills the disk until the run is cancelled: the download loop reads
  the cancel at each byte. A body that ends is also read into memory whole,
  for the decode and the conversion, and again for each window of its page
  file. A host can set `WebFetchPolicy.maxBytes`.
- **Memory of `fullText`** — the session keeps the full form of each cut
  `runCode` result until it releases its tools. There is no limit on the count
  or on the size. A text is in memory only, thus it is gone when the process
  starts again, and when the host closes the session and opens it again.
- **Live snippets** — no number limits how many `runCode` snippets run or
  wait at the same time. A snippet executes JS only in short jobs, and a
  snippet that waits for a `tools.*` call holds no thread, only its
  JavaScriptCore context in memory (see `JSCInterpreter`). Each live snippet
  is still bounded by the tool-level timeout above, so no suspended context
  lives past it without progress events.

### The detail of a finished background run

A finished background run comes back to the model as mail, and the mail
carries the `detail` of the terminal event of the run. Router does not cut
that detail (Router commit `f3b72f5` removed its tail cut). Thus the detail fits
in the budget of the host, as each result that a model reads:

- **`runCode`.** The detail is the result of the snippet that the call gives.
  The call reads the context at its start and the free tokens at its end, thus
  the text fits in the room that the context has when the run ends.
- **`shell.execute` that a host mounts directly.** The detail is the report of
  the command. The report holds only the last `Execute.tailLineCount` (32) lines
  of the output, but one line has no length limit. The report keys are sorted,
  so `commandID` comes first, and the mark of the cut names it too. The model
  can read the full output with `getLines`.

`RunCodeBudgetTests` and `ShellExecuteTests` prove each limit with a run that
writes too much output.

This package does not set a limit on the steps of an answer. The retired
hand-rolled ReAct loop had the settings `maxAgentTurns` and `maxRepairTurns`.
We removed these settings with that loop. The native tool-calling loop of the
session sets the limit. This loop is the shipped main loop. It runs in the
`RoutedSession` that a host mounts the vended tools on. It sets how many
`searchTools` and `runCode` calls one answer to a message can use.

## One kind of connection

There is one kind of connection to the GraphQL endpoints of this package. A
client with a valid token has full access. A client with no valid token has no
access. The host checks the token before a call gets to an endpoint.

- Each client sees each session, and changes each session, as the agent does.
  The `sessions` and `snapshots` endpoints apply no rule of an owner or of the
  connection that started a session.
- One difference: when the snapshots of the session that makes a call are not
  available, the `snapshots` endpoint refuses each field of the call. A person
  (a viewer with the trust `userDevice`) is not such a caller, and still reads
  and rolls back each session whose snapshots are available. This rests on the
  `userDevice` trust, which is an open question: a stdio connection with no
  header gets it, and `GraphQLViewer` of Extras gives it to a viewer by
  default.
- Each client reads and changes the servers of the `mcpServers` endpoint, and
  each client sends each mutation of the `files` endpoint.
- The viewer of a call still identifies its client. For example, a message from
  a client comes from the user of that client, and a session that a client
  starts opens a tab only on that client.

## A deny rule about a folder, and the files that a read reaches

The checks of a host (`withInnerCallCheck(_:)` and
`withGraphQLFieldChecks(_:)`) run before a call, with the arguments of the
call. The arguments of a search of the session folder, of a diff or of a git
read name no file that the call reads, so a rule about a folder cannot select
them by those arguments.

Thus each built-in read records the files that it reaches, and each check that
allowed the call gets the call a second time before the result leaves it: the
same arguments, and `readPaths`, the absolute path of each reached file. When a
check denies it, the call gives no result. A patch asks before it writes.

- A file is reached when the result shows its content or depends on it: a
  text, a size, a hit or a miss of a search, a count, a total, a diff. A search
  reaches each file that it searches, not only each file with a hit. A path
  through a symbolic link reaches its target too.
- A result that tells which files changed (git status, the diffs of the files,
  a commit, the changes of a range, the files of a snapshot) reaches each file
  that it compares, also each file that did not change. Otherwise the refusal
  would tell that a denied file changed. Thus such a read is denied in a
  repository that has a file in a denied folder. The diff of one file, a blame
  and a read of one file reach only that file.
- A patch, a take of a snapshot and a rollback ask before they change anything.
- The call fails closed with `READ_NOT_CHECKED` when its files cannot be
  listed, or when the host has a check and none can be asked about the call.
- A host rule must select a call when **one** of its paths is in the folder of
  the rule. A rule engine that selects a call only when each path is in the
  folder lets a search of two folders through. FoundationModelsRules selects by
  one path from its commit `23ec378`.

These give no second question:

- a call that gives only the names of files and reads no content: `glob`, a
  listing with no text and no size, the count of the files of a removed
  folder, the log of git;
- a change feed, which only a client of the host reads (the model tool refuses
  a subscription): it gives paths, ids and times, and no content;
- text that an earlier call already gave: `fullText()`, the history and the
  output of the shell, the transcripts of the sessions;
- a tool that is not a part of this package, for example a tool of an MCP
  server or a tool of the host.

### The paths of a file operation

A check of the host selects a call by the paths in its arguments. The caller
wrote those: a relative path, a path through a link, a header inside a patch.
So the arguments of a file operation also have **`readPaths`**: the absolute,
resolved path of each file and folder that the operation touches, **from the
first question**. The key is `readPaths` in `InnerCall.argumentsJSON`, and in
`fieldArgumentsJSON` and `rootArgumentsJSON` of a field check.

- Each path of the call is there made absolute, as written and as it resolves:
  each symbolic link of its folders followed, also when nothing is at its end.
  The operation then uses the resolved place.
- A patch gives each header: add, update, delete and the destination of a move.
  A patch whose headers cannot be read is refused with `PATHS_NOT_CHECKED`.
- A removal of a folder (`trash`, `removeFolder`) also gives each file and
  folder in it. A removal of a link gives the link and its target.
- A path of a GraphQL document is the value that its resolver gets: a literal,
  a variable, a default of a variable or of an input object, or a field of a
  fragment (`GraphQLRootFields.select` of FoundationModelsExtras applies them,
  after the limits of the package and the validation of the engine). A document
  whose arguments cannot be determined is refused with `PATHS_NOT_CHECKED`.
- This holds for `tools.files.*` and `tools.graphql` in a snippet, for each
  field check of the `files` and `git` groups, for the model tool `graphql`
  with only the inner-call check, and for a direct call of the `files` tool
  with `checkingContentReads(with:)`.
- **A host that gates the `files` or `git` endpoint itself**, with
  `GraphQLGate.check` for a call of its clients, must give the gate
  `endpoint.declaringTouchedPaths(checks)` and not `checks`. The package cannot
  add the paths to a gate that the host runs. Without it, a rule about a folder
  does not see a path in a patch or a path through a link.
  The check of this line sees only the values of the call: an argument that
  reads a default that the call does not send gets no path there, and the
  endpoint then refuses to run that document (`GATE_CANNOT_CHECK`), so nothing
  is read. The host sends each value in `variables`.
- The verbs `tools.git.blame`, `log`, `show` and `diff`, and the sides of
  `git diff`, give the files that they name from the first question too.

What does not have it:

- A search, a diff or a listing of the git state names only its folder, or no
  path. The files that it reaches come in the second question.
- `export session` writes in the folder of a session. Its check gets the
  resolved file in a question before the write, not in the first question. An
  export through a link out of the session folder is refused.
- A take and a rollback of a snapshot name no path. They ask about each file of
  the work tree before they change anything.
- A host that checks a direct call of a tool itself, with no
  `checkingContentReads(with:)`, sees only what the caller wrote.
- A link that another process changes between the check and the operation is
  not covered.

## An edit of a file that the caller cannot read

An edit by content answers a question about the text of its file: a find
applies, or it does not, or it has two matches. Each answer is one fact about
the text, so many answers are the text. So before such an edit, the verb asks
each check of the host about `read file`, with the absolute path of the file, as
the caller wrote it and as it resolves, in `readPaths`. A path with nothing at
its end resolves too: from the deepest folder that is there, and through a
link that goes to nothing. On a denial the call is
refused with the code `FILE_EDIT_NEEDS_READ` before the verb looks at the file.
The refusal is the same text for each file and each find, also for a file that
is not there, is not text or is empty. Nothing changes. This holds for
`tools.files.edit` and `tools.files.patch` in a snippet, for `updateFile` and
`patchFiles` of GraphQL, and for `edit file` of the `files` tool.

| Operation | With `read file` denied |
|---|---|
| `edit`, `edit file`, `updateFile` with `find` and `replace`, also with `replacesAll` or `occurrence` | Refused |
| `edit`, `edit file`, `updateFile` with no `content`, or with `content` and an argument of the pairs | Refused |
| `patch`, `patchFiles` with an Update section, a move with no find included | The whole patch is refused |
| `edit`, `edit file`, `updateFile` with only `content` | Runs |
| `write`, `write file`, `addFile` | Runs |
| `patch`, `patchFiles` with only Add and Delete sections | Runs |
| `delete`, `removeDirectory`, `trash file`, `removeFile`, `removeFolder`, `trashFile` | Runs |

Each one that runs still needs its own permission to change the file. Its answer
comes from the input of the call, and not from the old content. There is no verb
that appends to a file.

An answer of a change also gives no old content as a side answer:

- `updateFile` and `addFile` return a `File`. After a write of the whole
  content, its `text` is the content of the call.
- `trashFile` returns a `File` with its id, path, name and kind, and a null
  `text` and `size`. A rule on the read of the file names its place in the
  session, and a read of the item in the Trash would not meet it. Read a file
  before you trash it.
- The diffs of a snapshot (`Snapshot.changes`, also in the answer of
  `takeSnapshot` and `rollbackSnapshot`) hide the diff of each file that the
  caller cannot read.
- `removeFile` gives a null `file`. A patch gives its paths, counts and hashes
  of what it wrote. A snapshot record gives the names of its files.

A trash moves a file out of its folder. A rule on a folder does not cover the
Trash. The path guard refuses the Trash unless a folder of the session holds it,
but a shell command can read it. To stop that, deny the change.

A session that records changes also gives the model a progress event with the
old and the new text of each change: of a write, an edit, a patch, a delete and
a removed folder. The same question holds the text back from that event. The
display diff and the attached record go only to the host, and keep it.

- A host that calls the `files` tool directly gives it the check with
  `FilesTool.checkingContentReads(with:)`. Without it the tool asks nothing.
  `FilesTool.perform(_:)` asks nothing, and so do the verbs of
  `FilesCapability.tools` that a host mounts itself.
- **An answer still tells if something is at a path.** An Add and `addFile`
  refuse a path that has a file. A write of the whole content with `edit` or
  `updateFile`, and each delete, refuse a path that has none. The progress event
  of a write says if it added or changed the file. A delete of a folder gives the
  number of its files. To stop these, deny the change.
- The question is about `read file`. A rule on that one operation does not stop
  another read of the same text: `grep`, `search files`, the diffs of the
  `files` endpoint, `git show` or a shell command. A rule on each read of a
  folder stops those that name or reach a file of the folder.

## What is NOT guaranteed

- **In-snippet tool-call arguments are not token-constrained.** Once the
  model is inside a `runCode` snippet, the arguments it writes for a
  `tools.X({...})` call are ordinary code the model authored — not
  schema-constrained at the token level the way a direct tool call under
  Apple's built-in tool-calling loop would be. `ToolInvoker`/
  `ArgumentMarshaler` validate every call before it reaches the wrapped tool
  and return a precise, repairable error on a mismatch, but that is
  validation *after the fact*, not a generation-time guarantee.
- **Escape hatch**, when the hard argument guarantee matters for one tool:
  mount that tool on the session alongside the vended ones. The shipped main
  loop is already `FoundationModels`'s own native tool-calling — the
  `RoutedSession` that `profile.standard.makeSession(tools:)` vends runs it
  over the Router-resolved model — and every tool mounted on the session gets
  schema-constrained argument generation as a basic property of native
  tool-calling itself. So a tool not meant for JS-snippet composition is
  simply mounted as its own separate `Tool` alongside `multiTool` and
  `searchToolsTool`, rather than routed through `MultiTool`'s registry at
  all.
- **A wrapped tool's own behavior is out of scope.** The sandbox bounds what
  a *snippet* can reach; it says nothing about what a wrapped `Tool`'s own
  `call(arguments:)` implementation does once invoked (e.g. a tool that
  itself makes network calls) — that is the tool author's responsibility,
  the same as if the tool were called directly rather than wrapped.
