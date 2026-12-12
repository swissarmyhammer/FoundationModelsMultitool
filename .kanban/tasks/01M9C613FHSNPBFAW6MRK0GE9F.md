---
assignees:
- claude-code
position_column: done
position_ordinal: fffffffff780
title: 'ToolInvoker: the resolver decides op, and a model''s validation failure is an answer, not a throw'
---
From TestudoApp at ACPAgent's lane K pins; Extras read it (coordinator, 2026-12-08). Invocation/ToolInvoker.swift.
(a) Layer 1 (`validate`) checks each top-level property against the schema's `enum` BEFORE `tool.call`. For the `op` of a tool that describes its operations (`OperationLookup.describing(tool) != nil`), skip the enum check. The enum lists only the model forms a constrained model is SHOWN; the resolver decides (short form, declared `verb noun`, synonym, family) and answers an unknown op in band. Today `add rule`, `change`, `delete` and `run` are refused before the resolver. The other layer-1 checks stay.
(b) On a MODEL's call path, a validation failure is NEVER thrown: a thrown tool error does not go back to the model, and the turn stops with no answer. Return it as the tool's answer in the two-part form `CodedError.toolAnswer` (code, message, correction). Inside a snippet it can stay an exception that the snippet catches.
Tests:
- a direct call with the declared name, a synonym and a family word reaches the resolver and runs;
- a wrong type of another property answers the turn with the coded refusal and does not throw;
- the snippet path still throws a catchable error.
Also: say which path TestudoApp's stub call took.
#invocation #bug