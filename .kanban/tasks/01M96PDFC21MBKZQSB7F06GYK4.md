---
position_column: todo
position_ordinal: '8980'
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