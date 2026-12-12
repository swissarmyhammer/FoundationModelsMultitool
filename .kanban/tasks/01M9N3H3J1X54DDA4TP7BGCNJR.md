---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n3mhkzs0cegp30nazb20q5
  text: 'ADDED (2026-12-12, the user''s answer "Remove it (Recommended)"): the secret-value mechanisms go NOW, without waiting for the app. REMOVE: the refusal of a call that carries a raw secret (ModelSecretValueCheck, SECRET_VALUE_REFUSED, SecretFreeArgumentsCheck), the redaction (SecretArgumentPaths), the readings (SecretNameReadings), the viewer/caller-trust code behind them (userDevice), and the JSON-text duplicate-key / zero-byte reading that exists for them (JSONTextCheck beyond a crash guard), with their tests and docs. KEEP only: secrets are stored in the Keychain and config refers to them by a `keychain:` name. Card 8jjm66q no longer gates this. NOT in this card: the web address guard (the user''s question about it is next; leave it untouched).'
  timestamp: 2026-12-12T12:28:53.759239+00:00
- actor: claude-code
  id: 01m9n3p35sc8dd8836wyr759nn
  text: 'ADDED (2026-12-12, the user''s answer "Remove it (Recommended)" and their words: "local tools -- you added a bunch of security worry-wart code that does not matter and is hard coded. if we decide we need that sort of thing later, we will add a proper generic mechanism as a tool filter"): REMOVE the web address guard (WebAddressGuard, BlockedAddresses, HostResolver, IPAddress, and the key redaction in logs if it only serves the guard): a fetch goes where the model asks, loopback and private addresses included; a rule at the fetch tool call''s lifecycle event is how to restrict it. THE TEST for every remaining hard-coded check in any tool: if it is a hard-coded worry about what a local tool might be asked to do, it goes; a later generic tool filter is the place for it. Decide by that sentence without asking again, and LIST in the report each thing removed (name, lines). Keep: crash guards where a model''s text can end the process, root as the base of relative paths, additionalRoots, excludePatterns, ExactText, sandboxed mode, the hand-off to the host''s rule hook.'
  timestamp: 2026-12-12T12:29:44.505812+00:00
- actor: claude-code
  id: 01m9n4f5cnwe0dfqeyyrr1bdfz
  text: |-
    ADDED from the coordinator's audit (/tmp/sah-shared/audit/FoundationModelsMultitool.md), compared with 0kth8ya and this card on 2026-12-12; the user's frame: LOCAL agent, LOCAL models, LOCAL tools; MCP tools are remote and protect themselves; the OS does its job; secrets in memory are fine; the only secret requirement is that a config file names a Keychain item and never holds the value. Test for each hard-coded check: a worry about what a local tool might be asked to do goes.
    Missed by the two cards, now in scope:
    - [ ] #23 SOURCE_NOT_CALLER (SessionsGraphMutations.swift:~304, SessionsRefusal.swift:73): remove.
    - [ ] #24 session export path confinement (SessionsToolInput.swift:~217, SessionsToolExportOperation.swift:~148, INVALID_PATH, the resolved file sent to the hook): remove; export writes where it is told, a relative path against the root.
    - [ ] #25 SessionAccessSource (dead protocol kept "so hosts compile"): remove.
    - [ ] #14 web API key redaction in error texts (KeyRedaction.swift, WebConfiguration.swift:126; `<redacted>`): remove (secrets in memory are fine); WebAPIKey printing may stay if it is plain debugging hygiene: decide by the sentence.
    - [ ] ResponseKeyConflict (182 lines; its comment gives the gate as the reason): remove. KEEP GraphQLDefinitionNameCheck and GraphQLEmptyEnumCheck as crash guards, but decouple them from the DOCUMENT_LIMIT refusal type.
    - [ ] PathGuard literals: `../`/`..\`/NUL refusal, control-character refusal, PATH_MAX refusal, blocked patterns, mode-bit checks 0o222/0o444 ("read-only"/"not readable" by mode bits instead of letting the system call fail), refusal of the filesystem root as a search root: remove; keep a plain path lookup and a plain message for a path outside the root.
    - [ ] personOnlyFields = [] / parentOnlyFields = [] (GraphQLToolFieldMarks.swift:35, :45): remove with the marks.
    - [ ] GraphQLQueryFacts (parses a document to derive facts per field) and the made-up `read file` / `show session` calls (FileReadAccess.swift:72-81, SessionShowAccess.swift:31-37): remove; a graphql call hands the whole call to the hook once (every fact, as any tool call); the operation facts of the other tools stay (InnerCallFacts for MCP tool/shell/other tools).
    - [ ] Shell environment value refusal (Execute.swift:~816): remove the line-feed/carriage-return rule ("the policy of the sibling"); keep a plain failure for NUL (a system limit). The JSONTextCheck on the shell `environment` argument (Execute.swift:~9x) goes with the secret reading.
    - [ ] SandboxGlobalGate special rule (fullText(id) gives no text for an id the snippet does not state literally): remove; the gate is only the hand-off of status/cancel/notify/progress/fullText to the hook.
    AUDIT ROW THAT IS WRONG: #12 (a literal secret in an MCP HTTP header is refused unless it is `keychain:<name>`, LITERAL_SECRET, MCPServerRegistry.swift:~930, MCPServerEntry.swift:115) is the user's ONE secret requirement ("a config file names a Keychain item and never holds the value"): KEEP. Unchanged KEEP: ExcludePatterns, MISSING_CALLER, MCP entry validation (RELATIVE_COMMAND, RESERVED_NAME, INVALID_URL), elicitation protocol handling, shell output cap (storage sizing), redirect limit 20 (the Fetch standard), `sandboxed` mode, MCPServerSecrets (Keychain port).
  timestamp: 2026-12-12T12:43:25.973546+00:00
- actor: claude-code
  id: 01m9na0qhpyfp9r2d9znwtgewq
  text: 'Done on main (2026-12-12): part C files 036c2ce5 + 24a7e97b, part D web 8870ac49, part A gate/secrets 3e76b7c3 (diff 154 files, +1004/-19,800: sources +596/-6,443, tests +351/-13,159, docs +57/-198). What remains goes with card 9e92ave (the Extras pin): GraphQLCrashGuard (name check, empty enum, depth, escape, type-system scan) replaced by Extras'' admit door; `executableSchema: nil` / `fieldMarks: .none` in GraphQLSchemaOnlyGroup.swift (the pinned Extras initializers require them); IDChangeLog `.trusted` (Extras KeyedChangeLog requires it); `facts:` on every @Operation and InnerCallFacts.unknown fallback.'
  timestamp: 2026-12-12T14:20:24.502831+00:00
position_column: done
position_ordinal: ffffffffffff8e80
title: 'Remove the fake security: everything that defends a tool against its own caller (tools run IN PROCESS); keep only the hand-off to the host''s lifecycle rule hook'
---
The user's decisions (2026-12-12): rule grain "One event per call" (a rule sees a whole `sah` call as ONE session lifecycle event; no per-field gate, field marks or argument resolution for it); refusal of a change with no known caller removed; basic cancel only (no per-loop cancel points); and: "our tools are all going to be used IN PROCESS -- we don't need to be protecting them from rogue network calls -- no such thing ... you likely have a whole bunch of 'fake security' code as a result to find and eliminate in all of our tools". Also "no redundant security, work with the OS features". Break and fix; no alias, no compatibility step.
REMOVE (inventory file /tmp/sah-shared/multitool-inventory-2026-12-12.md has the sizes):
- [ ] GraphQLViewer trust use (userDevice / external; the user ordered it removed 2026-12-08), personOnly/externalViewer marks and PERSON_ONLY plumbing, snapshots caller trust and IDChangeLog audience if they only defend against a caller.
- [ ] UNKNOWN_CALLER / refusesUnknownCaller (a change with no known caller), GATE_CANNOT_CHECK, unknownFacts, the other fail-closed refusals.
- [ ] The per-field gate: gate schemas/executableSchema on endpoints and groups, GroupPrePass, NestedFieldProof, MutationReturnReads (nested-id proof and mutation-return reads), the per-field facts and field marks and their tables (GraphQLToolFieldMarks, rootFieldOperations / contentFieldOperations), PackageDoorGate, ComposedGraphQLGate checks, the per-field read questions.
- [ ] InnerCallCheck / SandboxGlobalGate as far as they are GATES: reduce them to the plain hand-off of a call (the whole call and its document text, once) to the host's rule hook (the host's check closure), nothing derived or proven.
- [ ] Content-read questions (ContentReads, SessionsToolContentReads, SessionCheckArguments, ReadAccess, FileReadAccess, FILE_EDIT_NEEDS_READ, hidden-content notes).
- [ ] PathGuard beyond plain path lookup: remove allowSymlinks and readOnly and every symlink/containment/denial logic; keep a plain message for a path outside the root.
- [ ] Our own name check and document limits that exist for the gate; no per-loop cancel points (basic cancel only).
KEEP: the hand-off of a tool call to the host's rule hook (and every other lifecycle event hand-off); root as the base of relative paths; additionalRoots; excludePatterns; ExactText (byte compare); sandboxed mode (works with the OS); a crash guard ONLY where a model's text can end the process.
HELD for the user (do not touch until the coordinator sends the answers): the secret-value mechanisms (ModelSecretValueCheck, SecretArgumentPaths, SecretNameReadings, redaction; card 8jjm66q) and the web address guard (WebAddressGuard etc.).
Order: after 0kth8ya (paths) lands on main; independent of Extras (Multitool stops calling the Extras gate; Extras removes its API later and sends the names). Report: what was removed with line counts, the main id, every API break for ACPAgent, Rules, TestudoApp. #break #security-removal