---
assignees:
- claude-code
position_column: todo
position_ordinal: '9080'
title: Forgotten-await message names a deleted host global (__tool<N> / __rootTool<i>) instead of the tools.* call
---
Found in the review of ^5m91f20. JSCInterpreter.wrapInForgotAwaitProxy puts the host function name into the "did you forget `await`?" message, so its suggested fix reads `await __tool<N>(...)` / `await __rootTool<i>(...)`. Those globals are deleted from the sandbox after the preamble binds them, so the model is told to call a name that does not exist. Fix: the message names the call as the model wrote it (tools.<group>.<verb>, tools.<root>, or the standalone tool's tools.* name), from one place, for every bound tool. TDD: a forgotten await on each kind of call names its tools.* path.