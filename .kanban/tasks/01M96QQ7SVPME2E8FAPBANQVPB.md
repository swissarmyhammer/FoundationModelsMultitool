---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m96qydtppnwvayrfd32pkwdc
  text: |-
    ### The runner of Extras is on origin (2026-12-06)
    FoundationModelsExtras origin/main 324dd2c has `ProcessRunner.run(executable:arguments:workingDirectory:timeout:outputFile:registry:)`. The child writes stdout and stderr to the file in the order of arrival. The result is `FileOutcome` (`termination`, `duration`, `outputLength`). The caller owns and deletes the file. The run ends when the child ends, but a background process that the child left can still write to the file. The design is in work.
  timestamp: 2026-12-06T22:35:12.598416+00:00
- actor: claude-code
  id: 01m96r0vaejfjf5s6y14vt0680
  text: |-
    ### design — sent to the coordinator (2026-12-06)
    The facts are from limits-source aa6fae85 and Extras 324dd2c. No build and no test was run.

    Today
    - The output goes to one shared file, `.shell/log`. Each command also has up to three `OutputBuffer` copies of 10 MiB in memory, and a queue with no bound (ShellRunner.swift:633).
    - `getLines` and `grep` load the full log of all sessions (ShellState.swift:810-838). The report reads all lines to show 32.
    - Losses: the rest after 10 MiB, blank lines (ShellState:833), and a read error that looks like the end (ShellRunner:790-795).
    - Nothing removes the log, and the code sets no permissions. The log files that the designer looked at have mode 0644, and one has 123 MB.

    Design
    - The runner reads the two pipes and writes three files for each command: `stdout`, `stderr` (raw bytes) and `lines` (an index of 16 bytes for each line: stream, offset, length). The index keeps the order of arrival.
    - Each reader writes one chunk before it reads the next. The memory is then two pipe buffers, and a slow disk makes the child wait.
    - Place: `<store>/output/<pid>-<start time>-<session UUID>/`. Folder 0700, files 0600. `ShellState.deinit` removes the folder. After a crash, the next `ShellStore` removes each folder whose owner is not alive.
    - A write error (for example a full disk) stops the command. The record gets the status `output_failed`, and the stored lines stay readable.
    - The record stores the output length at the end, and each reader of an ended command stops there.
    - `getLines` with a range reads only the index records and the bytes of the range. `grepHistory` reads one line at a time, outside the actor. The report reads the last 32 records. A snippet loads the lines only when it reads them. The live view reads from the file and has no 1 MiB budget and no gap.
    - Old data is not converted. Do not delete `.shell/log` in a project folder, because the Rust tool uses the same folder name.

    The runner of Extras does not fit: it has no environment argument, the child inherits the stdin of the host, the caller gets no kill right and no pid, there is no group kill before the reap, and a full disk is seen only by the child (a silent loss).

    Sequence
    1. The writer and the reader of the files, with tests. 2. ShellState and ShellStore. 3. OutputChunkStream with `outputInfo(for:)` and `readOutput(for:stream:from:count:)`; keep the cap. 4. FoundationModelsACPAgent stops the full replacement at exit (TerminalStream.swift:362-365, 425-439). 5. ShellRunner writes directly; `maxOutputSize` and OutputBuffer.swift go away. 6. Execute and the snippet value. 7. docs/SECURITY.md.
    Step 4 must come before step 5, or one exit message can have the size of the full output.

    Not adopted from the design: to kill the process group when the shell exits. Today the runner waits for the pipes, so a command such as `(sleep 5; echo done) &` gives its output. Keep this, unless the coordinator decides differently.
  timestamp: 2026-12-06T22:36:31.950605+00:00
- actor: claude-code
  id: 01m96r287n2080c1k7qj663qry
  text: |-
    ### design — accepted by the coordinator (2026-12-06)
    - Our runner writes the files, not the child.
    - A write error stops the command, with the status `output_failed`.
    - Blank lines are stored.
    - The runner waits for a background process that holds the pipe, as today.
    - The default store, when the host gives none, is a temporary folder of the user.
    - The files have mode 0600. The store folder has mode 0700.
    - The terminal bytes in memory of FoundationModelsACP and ACPAgent are a separate card. The coordinator gives ACPAgent the two points: the full output in one message at exit, and the old `.shell/log` files.
    - Start steps 1 to 3 after the branches `limits-source` and `snippet-full-text` are on main. Step 5 (the limit goes away) waits until ACPAgent can read a part of the output at exit.
  timestamp: 2026-12-06T22:37:17.941986+00:00
- actor: claude-code
  id: 01m96t66wk2trw3ckc5n1jbxdh
  text: |-
    ### The store folder can come from the host (2026-12-06)
    FoundationModelsExtras gets an optional `toolOutputFolder` on `MountSite` and `ToolContext`: a folder of the session for large tool outputs, which the host removes. The shell output files can use it as the store when the host gives it. With no folder from the host, the store is the temporary folder of the user, as the design says. The coordinator sends the commit id. The modes stay 0700 for our folder and 0600 for the files.
  timestamp: 2026-12-06T23:14:24.787447+00:00
- actor: claude-code
  id: 01m96tbg3rra7m2rsda74zr8sy
  text: |-
    ### Decision: the store uses the folder of the host when the host gives it (2026-12-06)
    FoundationModelsExtras origin/main 5353124 has `ToolContext.current?.toolOutputFolder` (a `URL?`, commit 98a4437). An inner call has the same folder. A child never gets the folder of its parent.

    With a folder from the host
    - The files of a command go into this folder, in a subfolder of our store with a name that no other store uses (the process, its start time and the session UUID of the design). We never write over a file that exists.
    - The host owns the folder and removes it. We remove nothing there: not in `ShellState.deinit`, and not in the sweep after a crash.
    - We make the folder with mode 0700 when it does not exist, and each file with mode 0600.
    - Read the folder at the start of the call, because a background command can end after the context is gone. All files of one command stay in the folder that its start used, and the record keeps that path.
    - If the host removed the folder and a caller reads the lines of an old command, the answer is a clear text that the output is gone. It is not an empty output.

    With no folder from the host
    - The store is the temporary folder of the user, as the design says. `ShellState.deinit` and the sweep remove it. The documents say this.

    To verify before code: a `ShellStore` of ACPAgent can have several sessions (ShellStoreLease.swift). Check that the commands of one session never go into the folder of another session.
  timestamp: 2026-12-06T23:17:18.072013+00:00
- actor: claude-code
  id: 01m96tjmxm47kdg21h3d8m7ca2
  text: |-
    ### Use ToolOutputFile of Extras (2026-12-06)
    FoundationModelsExtras origin/main 842c5b4 has `ToolOutputFile`. Write no copy of the file rules.
    - `ToolOutputFile.create(in: folder, named: "shell", pathExtension: "log")` gives `url` and an open `FileHandle`. The file has mode 0600 from the first moment. The folder and each missing parent get mode 0700. The name is the label and a new ULID, and it never writes over a file. A failure throws `POSIXError` with the path.
    - The folder is an argument, so the same call serves `toolOutputFolder` of the host and our default folder.
    - A command has three files (stdout, stderr, the index of the lines). Each one gets its own name from this function, so the record of the command keeps the three URLs. The fixed names `<commandID>.stdout` of the design are then not necessary.
    - The folder of our store for the case with no host folder keeps the owner in its name (process, start time, UUID), because the sweep after a crash needs it.
  timestamp: 2026-12-06T23:21:12.372645+00:00
- actor: claude-code
  id: 01m96v6hax7nj5s3xsqqng6mjc
  text: |-
    ### A failed spawn must not look like a command that ran (2026-12-06)
    Found in the limits work (bb48ec56): a command that the system refuses for its length (E2BIG) now leaves no record. But another failed spawn still has the old fault: a `workingDirectory` that does not exist leaves a record with the status `completed` of a command that never ran, and an existing test requires that record. `getLines` with a snippet token can then give its empty lines. Solve it in this task, because it changes the record and its status: a command that did not start has no record, or a status that the readers do not count as a run. Correct the old test.
  timestamp: 2026-12-06T23:32:04.061858+00:00
- actor: claude-code
  id: 01m96yb2m393x7xcyavgekcbag
  text: |
    ### implement — changed
    - evidence: commit e012d1bf on the branch shell-output-file (steps 1 to 3). Filtered run: 267 tests in 24 suites passed. One full `swift test`: 3681 tests in 306 suites passed. Extras d66db41d, Router f5c836e1, registry 6514a953.
    - next: review. Then step 4 (FoundationModelsACPAgent reads a part of the output at exit), then steps 5 to 7.

    What changed
    - `ShellCommandOutput` writes and reads the three files of a command. `ShellOutputFolder` gives the folder name and the sweep. `OutputCap` has the rules of the 10 MiB limit only, and it replaces `OutputBuffer`.
    - `getLines` with a range, the report (32 lines) and `grepHistory` (one line at a time) read only what they need, outside the actor.
    - `ShellOutputChunkStream`: `outputInfo(for:)` gives `ShellOutputInfo`, and `readOutput(for:stream:from:count:)` gives `[UInt8]?`. `snapshot(for:)` stays compatible and reads the files. It gives nil when the files are gone.
    - A failed write stops the command with `output_failed`, and the report says why.
    - A command that did not start has no record. This includes an absent working directory and an output whose files cannot be made.

    Decisions
    - The place: the folder of the host for the call, if there is one. If not, `<store>/output/<pid>-<start seconds>-<start microseconds>-<session UUID>/`. When the caller gives no store directory, the store is `.shell` in the temporary folder of the user (before: `<cwd>/.shell`). A store directory that does not prepare also uses this default.
    - The folder of the host is read for each command, not for each store. A test proves that two sessions on one store do not mix.
    - The 1 MiB budget and the gap events of the live view stay until step 5. The live events also carry the bytes past the 10 MiB limit, and the files do not have these bytes.
    - The runner writes a chunk to the files before it gives the chunk to the live view. Before, the order was opposite. A host that saw a chunk can now always read it back.
    - `grepHistory` goes through the commands in the order of their start. Before, the matches of commands that ran together had the order of the shared log. It has a new field `note` for the commands whose output is gone.
    - The mark of a cut is always the last line.

    A fault found by a new test: when the files could not be made, a later cancel waited for all time, because the token was not marked as not started. It is corrected.
  timestamp: 2026-12-07T00:26:58.563794+00:00
- actor: claude-code
  id: 01m96yrhpjtepgvfsbhq34pqhe
  text: |-
    ### review — findings
    - evidence: the part by hand of b3c464b5..e012d1bf, 10 findings: ShellRunner.swift:438, Execute.swift:310, ShellRunner.swift:838, ShellRunner.swift:873, OutputCap.swift:25, ShellCommandOutput.swift:473, ShellCommandOutput.swift:396, ShellOutputFolder.swift:41, ShellRunnerTests.swift:1038, ShellRunnerTests.swift:646.
    - the five rule scripts ran on all changed Swift files. They gave 4 reports on changed lines (3 of the findings) and 2 reports on lines that did not change (ShellRunner.swift:555, Execute.swift:519), which are not findings here.
    - not checked: the `review` engine did not run, and no build or test ran in this review. The faults come from a read of the code. A full disk, too many open files and a crash were not produced.
    - next: implement the findings. Then the engine part of the review is also open.
  timestamp: 2026-12-07T00:34:19.986437+00:00
- actor: claude-code
  id: 01m96ysv3vaqdr64r96023ypqc
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — steps 1 to 3, 25 files
    - test: green — swift test on e012d1bf, 3681 tests passed
    - commit: e012d1bf (shell-output-file), not pushed
    - review: findings — by hand, 10 items: ShellRunner.swift:438, :838, :873; Execute.swift:310; OutputCap.swift:25; ShellCommandOutput.swift:473, :396; ShellOutputFolder.swift:41; ShellRunnerTests.swift:1038, :646. The engine part is open.
    - next: first the cancel that waits forever (Execute.swift:310), on a branch from main if main has it
  timestamp: 2026-12-07T00:35:02.395937+00:00
- actor: claude-code
  id: 01m96zd7w0yej2910434xw3692
  text: |-
    ### review — findings
    - scope: d458c96b on main, the part by hand. Result: push. The cause of the finding Execute.swift:310 is corrected, and the commit makes nothing worse than before.
    - finding 1: `Sources/FoundationModelsMultitool/Capabilities/Shell/ShellState.swift`, the documents of `pidWaiters` and of `resolvePidWaiters` (above the changed lines). They say that only `registerProcess` and `completeCommand` end a wait ("the two callers"). This commit adds a third caller, `callEnded`, and it is the only one that ends the wait of a refused call. Failure: a reader who trusts the text can remove `callEnded` as not necessary, and the hang comes back. Name the three callers.
    - evidence, the paths: a cancel before the call, during the checks, before the spawn, during the spawn and after the end each get an answer. The record is final on each path of `ShellRunner.run`, and a call with no record is in `unstartedCommandIDs`. `callEnded` also runs when the Swift task is cancelled, because an actor call does not stop at a cancel.
    - evidence, two cancels: `resolvePidWaiters` removes the list before it resumes, thus no continuation is resumed two times.
    - evidence, a background command: the body of the run continues behind the pending envelope, and `callEnded` comes only after the process ended. The cancel of the process stays correct.
    - evidence, the callers: only `Execute.call` calls the runner in Sources, and only its canceler calls `groupToCancel`. An inner call of a snippet runs to completion and has no canceler. The run plane refuses a token that is used two times, thus the set cannot hide a live process.
    - evidence, the set: it grows by one token for each refused call. The list `commands` already grows by one full record for each command, for the same life.
    - evidence, the test: the order is fixed, because `Task.immediate` runs in the actor up to the wait. Four of the five arguments fail with no correction, before and after the call. The absent folder passes also with no correction, because its record was already final.
    - the five rule scripts: no report on a changed line. Two reports on lines that did not change (ShellState.swift:583, Execute.swift:550).
    - not checked: the `review` engine did not run, and no build or test ran in this review. The merge with the branch shell-output-file, which has its own `unstartedCommandIDs`, was not examined.
    - next: correct the two comments with the other findings of this card.
  timestamp: 2026-12-07T00:45:38.048230+00:00
- actor: claude-code
  id: 01m971n8te3rj4yaz6xxq2twn8
  text: |-
    ### review — clean (the engine part of d458c96b)
    - the engine part of d458c96b is complete, 0 findings
    - evidence: `review sha 605de58b..73c22ce3`, run one time: 35 tasks attempted, 0 failed, 0 skipped. 3 findings confirmed and 7 refuted in the full range. None of the 10 is on a line of d458c96b.
    - not checked: the branch shell-output-file is not in this range. This pass did not read d458c96b by hand. The findings of the part by hand do not change.
    - next: the open findings of this card stay open.
  timestamp: 2026-12-07T01:24:58.318610+00:00
position_column: review
position_ordinal: 8f80
title: The output of a shell command is in a file, with no memory limit
---
## Why

The rule of the user (2026-12-06): no limit, size, count or timeout without a named source. `ShellRunner.defaultMaxOutputSize` is 10 MiB for the stored output of one command. It has no measured source, and it loses output. The TestudoApp coordinator decided that it must not stay as a number that protects memory. This work came out of the limits task (01M96PDFC21MBKZQSB7F06GYK4).

## What

- The stdout and the stderr of a command are in a file for the life of the command id. The only limit is the disk.
- `getLines`, `grepHistory` and the report read from that file. No verb loads the full output into memory when it needs only a part.
- `defaultMaxOutputSize` and its cut go away.
- FoundationModelsExtras adds a `run` with `outputFile: URL` (the child process writes to a file of the caller) and `timeout: Duration?`. Use it if `ShellRunner` can. The live output stream of the shell is the point to examine. The coordinator sends the commit id.
- Say in the code what makes the file, where it is, and what removes it: the end of the session, and a process that stopped with no cleanup.

## Design first

Send the coordinator the design before code. If `ShellRunner` cannot use the runner of Extras, say why.

## Tests

- An output that is longer than the old limit is complete, and the test uses no large load (make the old limit a parameter of the test, or use a small file).
- Each verb that reads the output gives the same result as before for a small output.
- The file is gone after the session ends. #no-made-up-limits

## Review Findings (2026-12-06 18:33)

Scope: b3c464b5..e012d1bf, the part by hand, steps 1 to 3. The paths are below `Sources/FoundationModelsMultitool/Capabilities/Shell/` when they have no folder.

- [ ] `ShellRunner.swift:438` and `ShellRunner.swift:486` — a command that does not start keeps three files open. `run` gives the output to each live view (`live.follow(output)`) before the spawn. When the spawn fails, `removeUnstartedCommand` removes the record, but nothing calls `output.finish()`. The live view of the host keeps the `ShellCommandOutput` in `outputs` for its full life (`OutputChunkStream.swift:607`), thus the three `FileHandle` values stay open. Failure: a host that has one `ShellOutputChunkStream` for a session (FoundationModelsACPAgent does this) loses three descriptors for each call with an absent `workingDirectory` or a command that is too long. With the default soft limit of 256 of macOS, approximately 80 such calls make each later command and each other open fail with `EMFILE`. Close the files on the path of a command that did not start, and let the live view forget the output. Add a test with a host stream.
- [ ] `Execute.swift:310` to `Execute.swift:324` — a second path of the hang of a cancel. A blank command, an environment that does not parse and an environment value that is refused each return a correction before `ShellRunner.run`. The store then has no record and no entry in `unstartedCommandIDs` for the token. A cancel that comes while the run is open goes to `groupToCancel` (`ShellState.swift:496`), finds nothing and waits. No later call resumes it. The run is on the run plane, with its canceler, before the body starts: the body waits for the open record and the pending envelope. In FoundationModelsExtras d66db41d, `ToolRun.settle` waits for `state.stopOutcome`, which is the result of that canceler. Failure: a cancel or a sweep of the session in that time waits for all time, and the run never settles. These lines are older than this commit, but it is the same fault that this work corrected for the files that cannot be made. Tell the store that the token never starts on each path that returns with no run. Add a test with a fixed order: the cancel waits first, and then the call is refused.
- [ ] `ShellRunner.swift:838` to `ShellRunner.swift:849` — a failed write breaks the contract of the live view. `append` adds the chunk to `arrived` (`ShellCommandOutput.swift:113`) before the write. When the write fails, the `catch` skips `live.send`, thus the chunk is in no `.output` event and in no `.gap` event. The chunks that are in the queue after it are also in no event. `OutputChunkStream.swift:163` says that each byte that arrived is in exactly one of the two events. Failure: on a full disk the host sees the end of the command with no gap, the sum of its events is less than `arrivedByteCount`, and the text that the child wrote (frequently the message about the full disk) is lost although the live view needs no disk. Give the failed chunk and the chunks after it to the live views, with correct counts. Add a test.
- [ ] `ShellRunner.swift:873` and `Execute.swift:724` — the report of a command that ended by itself says that it was stopped, and its exit code is lost. The consumer writes a chunk after the reader took it from the pipe, thus a short command can end with exit code 0 before the write fails. The write in `finish()` always comes after the two streams ended. `finalizeResult` then ignores `terminationStatus` and gives `absentExitCode`, and the note says "The command was stopped, because its output could not be written". Failure: `git push` prints one line and ends with 0 on a full disk. The model reads `exitCode: -1` and "was stopped", and it runs a command again that was complete. Keep the status `output_failed`, but give the exit code when the child exited by itself, and say "stopped" only when the runner stopped it. Add a test for the two ends.
- [ ] `OutputCap.swift:25` — the rule of this card: no size without a named source. `binaryDetectionSampleBytes = 8_192` decides which output is binary, and its text gives no source. The value came from the deleted file with no change. The result also depends on how the pipe divides the output: the same null byte is found when it is in the first 8 KiB of a chunk, and it is not found when it is later in the chunk. Failure: one run of a command gives its lines, and a second run of the same command gives "[Binary content: N bytes]". Examine the full chunk, which needs no number, or name the source.
- [ ] `ShellCommandOutput.swift:473` — `disallowed-constructs`: force_unwrapping: Force unwrapping should be avoided (`buffer.baseAddress!`). Remove the force unwrap.
- [ ] `ShellCommandOutput.swift:396` — `magic-numbers`: Magic numbers should be replaced by named constants (`2 * wordByteCount`).
- [ ] `ShellOutputFolder.swift:41` — `magic-numbers`: Magic numbers should be replaced by named constants (`parts[2]` and `parts[3]`, two reports on this line).
- [ ] `Tests/FoundationModelsMultitoolTests/ShellRunnerTests.swift:1038` — a test waits for a real time. The command of `aFailedWriteOfTheOutputStopsTheCommand` is `while sleep 0.01; do echo more; done`, thus the write that must fail comes only after a real sleep. The number has no source. Use a gate that the test opens after `failWrites()` (the tests already have FIFO gates), and then let the command write and wait with no clock.
- [ ] `Tests/FoundationModelsMultitoolTests/ShellRunnerTests.swift:646` — the comment says that `OutputBufferTests` covers the logic of the cap. This commit deleted that suite. The tests of the cap are in `ShellCommandOutputTests`.