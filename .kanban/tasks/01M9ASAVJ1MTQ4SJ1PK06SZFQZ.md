---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b0entqrwq15nt1w168mjzj
  text: 'Mount note (from the shell noun tool lane, 2026-12-08): the nouns `shell` (and likewise `files`, `web`, `snapshots`) are already claimed by their old capabilities. So `withOperationTool(noun: "shell", …)` for the new noun tool clashes until the old verbs go at step 5. The M6 mount must either replace the capability''s verbs with the noun tool''s model view in one step, or wait for step 5. Decide it in M6, with the coordinator.'
  timestamp: 2026-12-08T14:20:51.415922+00:00
- actor: claude-code
  id: 01m9b1k8k6zvayehq21nqybp0n
  text: 'Decision (coordinator, 2026-12-08): a noun with `exposure: .graphQL` on EACH operation has an EMPTY model view (marketplaces, rules, kanban, schedules, settings, profiles, MCP servers, git, environment). That is legal and means "no model tool". Extras gives one value on `OperationTool` for it (it sends the id and the name). The ONE mount skips such a tool as a tool: no direct tool, no `runCode` function, no `searchTools` entry. It takes only its group. Build M6 for that case, and test it.'
  timestamp: 2026-12-08T14:40:50.278179+00:00
- actor: claude-code
  id: 01m9b1kr3xbegnsp3ta7h4yygw
  text: The Extras value is `OperationTool.hasModelOperations` (false = no model tool), Extras card ^zpg8a75; the design rule is in Extras 44c9927, part 1. Read that value when its id lands, in place of checking for an empty `modelOperationDescriptors`.
  timestamp: 2026-12-08T14:41:06.173533+00:00
- actor: claude-code
  id: 01m9b3ps5435r1emqczsxbqay2
  text: 'From the files noun tool lane (2026-12-08): a direct call of a noun tool wraps a single string into a string list only for CANONICAL argument names (through `ToolInvoker.wrappingStringsInStringArrays(_:of:toolName:)`). An alias given as one string (for example `oldText: "x"`) is not wrapped on a direct call, while a snippet call renames before it wraps. When M6 mounts the noun tools as direct tools, the direct path must rename the arguments first, as the snippet path does, with one shared code path.'
  timestamp: 2026-12-08T15:17:42.692467+00:00
- actor: claude-code
  id: 01m9b46v80qhxaa5rjvmd0vw0r
  text: 'Extras card ^jseqfnk (agreed 2026-12-08): `hasModelOperations` becomes a REQUIREMENT of `OperationDescribing`, with the default `!modelOperationDescriptors.isEmpty`. So each mount reads one value through `any OperationDescribing`, including SessionsTool, MCPServersTool and hand-written tools. M1 (f8080da1) reads an empty `modelOperationDescriptors` in one marked place until then; switch it to `hasModelOperations` when ^jseqfnk lands.'
  timestamp: 2026-12-08T15:26:29.120363+00:00
- actor: claude-code
  id: 01m9b79mffgt61fp1a0ydnpdmp
  text: 'AGREED with the coordinator (2026-12-08), from the contract "one tool for each noun, with the VERB as op": the form that a model sees DROPS the noun when the op''s noun IS the tool''s noun (singular or plural): `files({ op: "read" })`, `tools.files.read`, `shell({ op: "run" })`, `tools.snapshots.take`, `ask({ op: "confirm" })`. When the noun is ANOTHER noun of the tool, it stays: `tools.sessions.read` (read session), `tools.sessions.readInbox`, `sendMessage`, `replyMessage`. The name matcher accepts both spellings. The declarations keep verb + noun. CONDITION: ONE function in Extras makes the short form, used by OperationTool''s direct op choices, our `OperationVerbTool.verbName`, the searchTools entry and the generated description; no copy in Multitool (asked of Extras). For sessions and mcpServers, today''s snippet paths change with M6 or step 5, as a named break.'
  timestamp: 2026-12-08T16:20:26.223436+00:00
- actor: claude-code
  id: 01m9b7a7xx1nybyny82qv3dzf3
  text: 'Extras''s ONE function (card ^d2kb9zx; design part 2, main 9a1064b): `ModelOperationName.of(verb:noun:toolNoun:) -> ModelOperationName { op, snippet }`, and `OperationDescriptor.modelName(inTool:)`. It drops the noun when it is the tool''s own noun in either number (by the noun table); another noun stays (`read inbox` → snippet `readInbox`). Its users: OperationTool''s op choices, op resolution (both spellings), generated description and correctives; our `OperationVerbTool.verbName`; the searchTools entry. WATCH: the Extras pin that takes ^d2kb9zx changes the op text and the tool-description goldens of every OperationTool. For sessions and mcpServers that pin move is a named break of their model forms and snippet paths: send the old and new lines to ACPAgent and TestudoApp at that merge.'
  timestamp: 2026-12-08T16:20:46.141199+00:00
- actor: claude-code
  id: 01m9ccscj1hs5fjqrx82jb69re
  text: |-
    From the Router's ^y2z0j2t analysis (2026-12-08). The `replaceTools` call belongs to THIS step, because a registry swap changes tool NAMES only once direct noun tools exist. Until then the bundle stays [searchTools, runCode, graphql], and descriptions reach the model live.
    - Q1: the HOST is the caller. Multitool does not link the Router, so the host binds a replacer per session on `RegistryStaging`, and the swap calls it with the new instances.
    - Q2: forks share one `RegistryHolder`, and the replacer per session handles each fork.
    - Q3: the host maps `ToolReplacementError.backendKeepsItsTools` to "keep the SDK path, log one time".
    - Q4: the new instances are copies of the mounted structs, which share the stores.
    Tests: a swap that adds or removes a noun tool calls the replacer one time per session; an equal list calls it with no change.
  timestamp: 2026-12-09T03:15:39.713687+00:00
- actor: wballard
  id: 01m9fvr0wm60a7zdbctjwcnv6x
  text: 'STALE: overtaken: the host mounts each noun tool as an operation tool (ACPAgent Tools/CatalogMounts.swift), the noun tools are on main (files, shell, web, snapshots, with generated descriptions), and the old surface goes with step 5 (branch step5-old-surface).'
  timestamp: 2026-12-10T11:34:46.932248+00:00
depends_on:
- 01M9ASA3CZV559GZWD1SWAV13Q
- 01M9ASAQCVA737WDW7DTF0MYC9
position_column: done
position_ordinal: ffffffffffb080
title: 'M6: the generated direct noun tools from makeSessionToolsAndStaging'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Design: Extras SHARED-SURFACES parts 2 and 8; our half "THE RULE of how a tool is offered".
DEPENDS ON: M1, M5; Extras step 1 piece (4) `toolGuidance`.
- [ ] A new form of `makeSessionToolsAndStaging` (beside the old one, which stays until step 5) returns the 3 doors (searchTools, runCode, graphql) plus ONE direct tool for each catalog noun that has tool-exposed operations. It reads the same `RegistryHolder`.
- [ ] Each noun tool is the model view of its operation tool. Its `op` choices and its description, with the `toolGuidance` lines, are GENERATED from the declaration.
- [ ] MCP server tools and app tools are FOUND only: in `tools.*` and the index, never direct.
- [ ] The list and the descriptions are computed only at a registry change (see 01M9ARXE9X2HSEXGKJGY2Z0J2T for `replaceTools`).
- [ ] Tests, and goldens of the generated descriptions. #unified-namespace