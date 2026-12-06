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
position_column: todo
position_ordinal: '8980'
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