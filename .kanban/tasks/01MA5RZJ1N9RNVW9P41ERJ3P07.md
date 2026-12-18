---
depends_on:
- 01MA5RZGSYFB693Y34G5M91F20
position_column: todo
position_ordinal: '8280'
title: One argument normalizer at the root-tool boundary (D2 + D16)
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

## Items (from ^4zxajyy, verbatim)

- [ ] **D2. Arguments are normalized one way for a snippet call and another way for a direct call.**
  - Implementation 1: `ToolInvoker.validated` (Invocation/ToolInvoker.swift:319-332). It renames arguments (`renamingArguments` 688-765), wraps a string into a string array (530-543), encodes an object or array into JSON text and joins a shell `command` array (561-605), maps enum synonyms (637-685), and validates layer 1. Only the snippet route runs it (MultiTool.swift:1741-1756 → `invokeNoting`). The model door `ToolInvoker.answer` (:235-243) runs it for a scripted stub model only.
  - Implementation 2: `FilesTool.normalized` (Capabilities/Files/FilesTool.swift:184-210). It reads spellings with `ParameterReader.read` plus the public `ToolInvoker.wrappingStringsInStringArrays` (ToolInvoker.swift:497-503). It runs on both `call` and `perform`, so a snippet `files` call reads the spellings three times.
  - Every other direct root tool does none of these steps: `ShellTool.call` (:158), `SessionsTool.call` (:245), Web, Ask, Snapshots and MCPServers pass the arguments straight to `OperationTool.call`.
  - Differences:
    - A direct `files` call gets the rename and the wrap only. Every other direct tool gets none. A direct `shell({command:[…]})` gets no join.
    - On a conflict, `FilesTool` uses `try?` and passes the arguments through; `ToolInvoker` throws `conflictingParameter`.
    - Tests that drive `ToolInvoker.answer` check behavior that a real model does not get.
  - Fix: Make the schema-driven steps of `validated` one function over an `OperationDescriptor` and its payload. Call it in one wrapper at the root-tool boundary that both the direct mount (`makeSessionTools`, MultiTool.swift:360-390) and `OperationVerbTool.call` pass through. Then:
    - Delete `FilesTool.normalized` and the public `wrappingStringsInStringArrays(_:of:toolName:)`.
    - `ToolInvoker.answer` becomes that wrapper's `call`, or is deleted.
- [ ] **D16. An answer text is parsed as JSON twice, and `plainText` is applied in each tool.**
  - Implementation 1: `OperationVerbTool.output`/`isJSONContainer` (Surface/OperationVerbTool.swift:368-381) uses `JSONSerialization`.
  - Implementation 2: `ArgumentMarshaler.jsonContainer` (Invocation/ArgumentMarshaler.swift:384-394) decodes `InterpreterValue`. The snippet route runs both, one after the other (`SnippetOutput.value` → `renderOutput`).
  - `OperationToolAnswer.plainText` (Surface/OperationToolAnswer.swift:18-20) is called by hand in the `call`/`perform` of Shell, Sessions, Web, Ask and MCPServers, and not in Files or Snapshots.
  - Differences: For well-formed JSON the two parses agree. Whether a JSON-string answer is unwrapped depends on the tool, not on the route.
  - Fix: `OperationVerbTool.call` returns the text, and `jsonContainer` does the one parse. Apply `plainText` once, in the shared wrapper of D2.