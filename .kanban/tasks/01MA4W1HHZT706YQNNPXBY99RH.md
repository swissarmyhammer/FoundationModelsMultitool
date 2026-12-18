---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffc380
title: Every root-level tool of a session is also callable in runCode as tools.<name>.<op>
---
WHY: SWE-bench default24c django-13710 (session 01MA4TXBNDD32CXE8JTSEPYVWZ): `tools.agents.start({...})` inside runCode failed with "agents is a top-level tool, not a runCode group". The model then started the planner through sessions.sendMessage, which was not counted as work, and the task ended with an empty patch. User rule: "our root level tools should also be available via multitool".

SCOPE
- Each root tool the mount gives (the direct tool of each noun, each direct-only tool such as `agents`) is also `tools.<name>.<verb>` in runCode. It uses the same instance (OperationVerbTool over the registered tool, the same `perform` and argument decoding), with the caller session's ToolContext (RunBinding inner mount). There is no second implementation.
- Forgiving: `tools.agents.start({name, prompt})` and `tools.agents({op: "start", name, prompt})` (also `op: "start agent"`) both work.
- searchTools, help(), docs() and the runCode description list the verbs.
- The "is a top-level tool, not a runCode group" corrective no longer fires for a mounted root tool.
- Host hook: none needed. `withDirectOnlyTool(_:)` and `withOperationTool(noun:tool:)` already carry the tools.

TESTS (DirectOnlyToolMountTests): surface entry, snippet call reaches the same instance, call after a swap reaches the replacement, callable group with op, help/docs/searchTools/description name the verb.