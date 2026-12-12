---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m971m81jfyt1aag443p5ds4h
  text: |-
    ### The card must remove the cause at its root (2026-12-06)
    Five reviews of ^hgthdmr found the same cause in another place each time, because each step of the reader tests for a blank key by itself. The last one: a blank op next to a wrapper, {"op": "", "arguments": {"op": "rename session", ...}}, hides the full call.
    - Proposed form: the first step of the one function removes each key with no value from the payload, at the top and in the wrapper, before another step reads a key. The later steps then cannot see a blank key, and they have no test for it.
    - An operation where an empty text has a meaning (for example to remove a title) must be named in its descriptor, and the first step keeps the key there. Make the list of these parameters first.
    - The order of the steps is: read the JSON text, remove the blank keys, take the payload out of the wrapper, remove the blank keys of the payload, choose the op, read the parameters.
    - Extras has OperationResolver.unwrappingArguments(_:). If the first step belongs there, send the coordinator the signature before code.
    - ^hgthdmr waits for this card.
  timestamp: 2026-12-07T01:24:24.754416+00:00
- actor: claude-code
  id: 01m972wr10g3at30tf6ddby1sa
  text: |-
    ### Two cases of ^hgthdmr that this card must correct (2026-12-06)
    A reviewer ran many calls through a copy of the reader (SessionsPayloadReader.swift at 8a8e2327). These two groups have faults, and they are good input for the table test:
    - Line 81: a blank op next to a wrapper. {"op": "", "arguments": {"op": "rename session", ...}} gives "No operation is named", but the same call with no outer op runs. 7680 of 8415 calls failed.
    - Line 87: a call with no op where a blank spelling is there and no single operation fits. {"ID": null, "id": "x"} gives the list of all operations, and not the list of the operations that fit. No wrong operation runs; only the text is worse.
    The other groups had no fault: a blank op in the same payload, an op with a blank spelling of a parameter, and no op with one operation that fits.
  timestamp: 2026-12-07T01:46:31.840206+00:00
- actor: wballard
  id: 01m978e169g6c5b1brwg72n292
  text: |
    **One reader for the names of a parameter (for the Extras session)**

    Source: card 01M96ZDBNBGWP8B8TY0CWFTYJE of FoundationModelsMultitool. Base: Extras origin/main 526efe9.

    **The cause**

    A parameter can have more than one spelling in a call: its name, its aliases, and each other letter case or separator. Four places read them now, each with its own rule:

    - `OperationResolver.matchingKey` (Extras): the first key that matches wins, and the name is first. A name with no value (null or a blank text) hides an alias with a value. A second different value is ignored with no message.
    - `ToolInvoker.renamingArgumentSynonyms` (Multitool).
    - `SessionsPayloadReader` (Multitool), which corrects the first rule for one tool.
    - `AgentsTool.agentNameConflict` and `resolvingOp` (Agents), which correct it for one tool.

    Example: `{"op": "rename session", "id": "", "sessionId": "X"}` must use `X`. Example: `{"id": "A", "sessionId": "B"}` must not choose one in silence.

    **The API (module Operations)**

    ```swift
    /// The spellings of one parameter.
    public struct ParameterSpellings: Sendable {
        public let name: String
        public let aliases: [String]
        /// True when an empty text is a value. Then only null is no value.
        public let acceptsEmptyText: Bool
    }

    /// Two keys of a call give one parameter different values.
    public struct ParameterConflict: Error, Equatable, Sendable {
        public let parameter: String
        /// The keys as the call wrote them, sorted. Never a value.
        public let keys: [String]
    }

    public struct ParameterReading: Sendable {
        /// One field for each given parameter, under its name.
        public let parameters: [String: GeneratedContent]
        /// Each field that names no parameter, as written.
        public let others: [String: GeneratedContent]
    }

    public enum ParameterReader {
        public static func read(
            _ fields: [String: GeneratedContent], for parameters: [ParameterSpellings]
        ) throws(ParameterConflict) -> ParameterReading

        /// The payload out of its wrapper, with no blank op.
        public static func payload(of content: GeneratedContent) -> GeneratedContent
    }
    ```

    Also:

    - `ParamMeta`, `OperationParameterDescriptor` and the macro `OperationParam` get `acceptsEmptyText`, with the default `false`. Each old initializer call still compiles.
    - `OperationError` gets the case `conflictingParameter(ParameterConflict)`. `call(arguments:)` gives its text as a corrective. `perform` throws it. The operation does not run.

    **The rules of read**

    1. The keys of a parameter are its name, its aliases, and each other letter case or separator of these. A key that is the name of another parameter, exact or normalized, always belongs to that other parameter.
    2. No value is null, or a text with only space. With `acceptsEmptyText`, only null is no value. An empty list, an empty object, `false` and 0 are values.
    3. One key with a value: that value goes under the name. The keys with no value go away.
    4. More than one key with a value, all equal: that value goes under the name.
    5. More than one key with a value, not all equal: `ParameterConflict`. It has each key with a value, also a key that is equal to another one. A key with no value is not in it.
    6. Only keys with no value: one blank field stays under the name (the field of the exact name if it is there, or else of the first key in sorted order). Reason: the operation must see it. `edit session {title: "", tags: ["a"]}` must give the corrective for the title. If the blank field went away, the call would change only the tags, and the model would not know.
    7. The order of the keys and of the aliases never changes the result.

    **Equal values**

    Only "exactly equal" is possible at this place. The rule "equal after the conversion to the type" is not possible:

    - `OperationTool.resolve` makes no conversion. The operation decodes the fields with its own `init(_ content:)`, after the read. `ParamMeta` has the type, but no function that converts. Foundation Models also does not convert: I ran `GeneratedContent("7").value(Int.self)`, 7 as `String` and `"a"` as `[String]`, and all three throw.
    - In `ToolInvoker`, the conversions run after the rename, because each one needs the property that the key names.

    A second list of conversions in the reader could become different from the conversion that the call uses. Thus:

    - Equal is the same JSON kind and the same value, also in lists and objects. The order of the keys in an object is not important. Numbers compare as numbers: 1 and 1.0 are equal.
    - `7` and `"7"` are different. `["a"]` and `"a"` are different. `"a"` and `" a"` are different. Each pair gives the conflict. The model corrects it in one step, and no call uses a wrong value.
    - Do not use `==` of `GeneratedContent` alone. I ran it: the object order and 1.0 are correct, but the same text with and without a `GenerationID` is not equal. Compare `kind` recursively and ignore the ids.

    **The text of the conflict**

    The call gives the parameter id two times, as agentName and ID, with different values. Give one of them.

    With three or more keys: "The call gives the parameter id 3 times, as a, b and c, with different values. Give one of them."

    - It names the parameter, and the keys as the call wrote them.
    - It never has a value, because a value can be a secret (`env`, `secretEnv`, headers). `ParameterConflict` holds no value, so a log of the error is also safe.

    **The rules of payload**

    1. Read a payload that is a JSON text as its object.
    2. Remove the blank keys beside the wrapper `arguments`, then take the payload out of it, as `unwrappingArguments` does now (one level; a list under `arguments` stays a parameter).
    3. Remove each blank op, in each spelling of `op`.

    Thus `{"op": "", "arguments": {"op": "rename session", "id": "X", "title": "T"}}` runs. Beside an op with a value, `arguments` stays a parameter, as now.

    Two different ops (`OP` and `op`) are not a part of this change: the exact key `op` wins, as the test `keyOpWinsOverAnotherKeyThatNormalizesToOp` says. An op is not a parameter, and no real call with two ops is known.

    **A call with no op**

    The resolver calls `read` for each operation that it can infer.

    - An operation fits when `others` is empty, no necessary parameter is absent and there is no conflict. A blank field is present, as now.
    - `{"ID": null, "id": "x"}` fits as `{"id": "x"}`.
    - When no operation fits, and the only fault of one or more operations is the conflict, the error is the conflict of the first one in tool order. An unknown-op error would hide the cause.
    - The `inferOp` hook and `isInferable` stay as they are.

    **The table of the tests**

    Make one parameterized test from the descriptors: each parameter with an alias, each alias. Run it with `call` and `perform`. N is the name, A is an alias.

    - N = null, "" or " "; A = v gives: v
    - N = v; A = null, "" or " " gives: v
    - N = v; A = v gives: v
    - N = v; A = w gives: conflict with N and A; the operation does not run
    - A = v; another alias = w, no N gives: conflict with the two aliases
    - N = v; N in another letter case = w gives: conflict
    - N = blank; A = v; another alias = w gives: conflict with the two aliases, not N
    - N = "" and A = "", no other value gives: one blank field under N; the operation decides
    - N = "" with acceptsEmptyText; A = v gives: conflict
    - N = null with acceptsEmptyText; A = v gives: v
    - N = [], false or 0; A = another value gives: conflict
    - 7 and "7"; ["a"] and "a"; "a" and " a" gives: conflict, each
    - 1 and 1.0; two objects with another key order gives: equal
    - the same text with and without a GenerationID gives: equal
    - A key that is the name of another parameter and also an alias gives: it fills only the other parameter
    - A value with the text "s3cret" in a conflict gives: no text and no description of the error has "s3cret"
    - {"op": "", "arguments": {"op": ..., ...}}, also as JSON text gives: the inner op runs
    - No op, {"ID": null, "id": "x"} gives: the same operation as {"id": "x"}
    - No op, two different values, one operation fits without it gives: conflict

    Extras tests that change on purpose, to the conflict:

    - `OperationToolTests.explicitCanonicalKeyIsNeverOverriddenByAnAlias` (`title` and `name`).
    - `OperationToolTests.explicitCanonicalKeyIsNeverOverriddenByANormalizedKeyMatch` (`authorName` and `author_name`).

    Tests that must stay green: `keyOpWinsOverAnotherKeyThatNormalizesToOp`, `emptyOpStringIsInferredFromTheKeys`, `argumentsBesideAnExplicitOpStayTheParameterOfTheOperation`.

    **The users that change**

    - Extras: `OperationResolver` and `OperationTool` use the reader. `matchingKey` goes away.
    - Multitool, after the Extras id: `ToolInvoker` (the spellings come from the schema, `argumentSynonyms` and `ArgumentAliasing`; a name that stands for two parameters stands for none), `SessionsPayloadReader` (keeps only: `show sessions` with no id is the list, and an op of one word is split), and the special order of `cwd` and `folder` in `add session` goes away. `FileNames.swift` changes only after the branch of the card p0jmsgx is on main.
    - Multitool marks `acceptsEmptyText` for `files.write.content`, `files.edit.content`, `files.edit.replace`, `git.diff.leftText` and `git.diff.rightText`.
    - Multitool tests that change on purpose: in `FilesAliasTests`, all 10 cases of `twoNameCalls` (for example `read({file: "a.txt", id: "7"})`) and 3 of the 6 cases of `twoNameWrites` (`write` with `file` and `id`, `write` with `content` and `text`, `edit` with `file` and `id`) become the error. The 3 cases of `edit` with `find` or `oldText` and a `text` stay, because `text` is not `content` there.
    - The GraphQL endpoints do not change. They refuse two names of one field now, also two equal ones (`FilesAliasTests.theEndpointRefusesTwoNames`).

    **Who can break**

    I read origin/main of each sibling. I did not build them with the change. All of them except Kanban follow the branch main of Extras with no tracked Package.resolved, so a push to Extras reaches them at once.

    Must change before the push to Extras:

    - Skills 28f659d: `PlainTextOperations.isResolutionFailure` has an exhaustive `switch` over `OperationError`. A new case does not compile. Skills can first push a `default: true` (no behavior change), then Extras pushes.

    A test goes red with the push, so the change must be ready:

    - Agents b89030e: `AgentsAliasesTests.theRunIDWinsOverAnAgentName`. `check agent`, `cancel agent` and `send agent` take the id of a run, but the resolver table also gives them the aliases of the id of an agent. Today `{id: run, agentName: x}` acts on the run, and the text in `AgentsAliases.toolNouns` says so. After the change it gives the conflict. The Agents session decides: accept the conflict, or remove these aliases from the three operations.
    - Agents, not red: `agentNameConflict` runs before the resolver and has its own text with the two agent ids. Its tests (`twoAgentsAreRefused`, `addOrEditWithTwoAgentsIsRefused`, `addWithConflictingIDsGivesTheCorrective`) stay green. It removes the space around a name before it compares, the reader does not: `"a"` and `" a"` pass its check and then give the conflict of the reader. `checkAgentKeepsItsRunID` (`id` and `name`) stays green, because `name` is not an alias there. The blank rule for the `id` of `show agent` can use the reader later.

    An empty text has a meaning. Without the mark, a call with one spelling still works, because the blank field stays under the name (rule 6). The mark is necessary only so that an empty text and another spelling with a value give the conflict. These can add the mark after the push:

    - Marketplaces 3360a7c: `ref`, `pinnedSha` and `path` (add and edit), `alias` (edit): "An empty text clears it." The test `MarketplacesToolOldCallTests` with `alias: ""` and `sha: ""` stays green. In `add marketplace`, `alias` is an alias of `id`, so the two with different values give the conflict.
    - Rules 39ef85e: `name` in `edit rule` (an empty name removes it), and `body`.
    - Skills: `body`, and `content` with a `path` (an empty file), alias `text`. Skills writes some `ParamMeta` by hand; the default keeps them.
    - Agents: `body`, and `content` with a `path` (an empty file), alias `text`.

    No break found:

    - CodeContext a2e2ca6: three operation tools with many aliases, no empty text with a meaning, no test for two spellings. A call with two different spellings gives the conflict.
    - Models (in ACPAgent c8ec3a05): no text says that an empty value has a meaning, no test for two spellings.
    - Settings (in ACPAgent) and Kanban 2ebbda6: GraphQL document tools with their own reader. They do not use the resolver.
    - TestudoApp: its two tools have no aliases and their own `perform`. Router e82be3df: only test fixtures.

    **The order**

    1. Skills: `default: true` in the `switch`.
    2. Agents: the decision about the id of a run. If it removes the aliases, it can push before Extras.
    3. Extras: the reader, the mark, the error case, the tests. Give the commit id.
    4. Marketplaces, Rules, Skills, Agents: the marks.
    5. Multitool: the callers.
  timestamp: 2026-12-07T03:23:21.161803+00:00
- actor: wballard
  id: 01m978pejj3xs73ttbjznyvjx2
  text: |-
    **Extras accepts the design, with five changes (card 01M978J57400RCHFR1ATB4XPCA of Extras)**

    The coordinator accepts them too. They replace the text of the design where the two differ.

    1. Rule 6: a blank text wins over a null, and then the exact name wins. Reason: `{title: null, name: "", tags: ["a"]}` must not change only the tags.
    2. `payload` removes only a blank `op` and the nulls beside `arguments`. With another key beside it, `arguments` is not a wrapper.
    3. An alias for two parameters of one operation stands for none, and a check reports it. The table test of this package uses this check.
    4. With no op, a conflict comes only from operations that can be inferred.
    5. `unwrappingArguments` and `explicitOpString` stay public in the first push of Extras. The change here must remove the last use of `unwrappingArguments`. Then the coordinator tells Extras.

    The 13 cases of `FilesAliasTests` that become the error are accepted. The callers here wait for the commit id of Extras.
  timestamp: 2026-12-07T03:27:57.010613+00:00
- actor: claude-code
  id: 01m98a9j96qefrehejrn05b6j7
  text: 'Order of the user (2026-12-07, contract TestudoApp f06aadeb, rule 5): each verb of each tool has a GraphQL field with the same parameter names and aliases. New endpoints come for git (01M98A3KTCYXXTF03860W0TJ81), shell (01M98A4AH77WS3VATNHZ36S2CR), web (01M98A4N37WCJ03QF9BYTTFSW1), environment (01M98A50TKEVK15XPJF2TVP20W) and the MCP server tools (01M98A5B5Y65BZ9A2N2EWGGPCZ). Each reads one alias table for the tool and the endpoint. The one function of this card must cover these new tools and fields, also the arguments of an MCP server tool, which come from the schema of the server. The alias `find` of `search` is card 01M98A8VK8FJCHQJPRNJDXGEKT. The mcpServers names `secretHeaders` and `headerSecrets` are card 01M98A6J7NZ3YBHAP4D2CMPH0N.'
  timestamp: 2026-12-07T13:15:06.407+00:00
- actor: wballard
  id: 01m9fvqmra655dq8ks4kpebvt4
  text: 'Waits for the step 5 lane: the work changes ToolInvoker and the files verbs (files.write.content, files.edit.content, git.diff.leftText/rightText) and FilesAliasTests; step5-old-surface edits FilesCapability.swift, FileNames.swift, the git verbs and the Invocation files. Still real on origin/main a7a795e6: Extras ParameterReader exists and SessionsPayloadReader uses it, but ToolInvoker.renamingArguments does not, and no parameter has acceptsEmptyText.'
  timestamp: 2026-12-10T11:34:34.506826+00:00
- actor: claude-code
  id: 01m9gspp25nh8m39fp7qwzz14m
  text: |-
    ### implement — stuck
    - evidence: no files changed. The one function is Extras ParameterReader (at our pin 6614ca1 only the op inference uses it). The named-op path, OperationError.conflictingParameter and acceptsEmptyText are uncommitted on Extras branch parameter-reader (Extras card 01M978J57400RCHFR1ATB4XPCA).
    - open here after Extras pushes: ToolInvoker.swift:697 renamingArguments uses the reader; SessionsPayloadReader.swift:181 and :190 no longer take the first value; declare acceptsEmptyText for files write/edit and git diff texts; the table test.
    - decided by the lead: remove ArgumentAliases.swift:163 ambiguousClaim (an alias of two parameters stands for none, as the card's accepted design says).
    - GraphQL needs no change: it is strict.
    - next: waits for the Extras commit id
  timestamp: 2026-12-10T20:18:20.357836+00:00
- actor: claude-code
  id: 01m9gw6r7v6xk8hbqka0gcphcj
  text: |-
    ### unblocked
    - evidence: Extras main bfb4348 has the reader: ParameterReader.read/payload (unchanged), ParameterSpellings(name:aliases:acceptsEmptyText:), OperationError.conflictingParameter, acceptsEmptyText on @OperationParam/ParamMeta/OperationParameterDescriptor
    - next: pin bfb4348; ToolInvoker and SessionsPayloadReader use the reader; mark acceptsEmptyText on files.write.content, files.edit.content, files.edit.replace, git.diff.leftText, git.diff.rightText; change the twoNameCalls/twoNameWrites cases in FilesAliasTests; remove ArgumentAliases.ambiguousClaim; look at GitNames.commit giving sha/commit/revision to both ref and rev. Starts when a lane slot frees.
  timestamp: 2026-12-10T21:02:04.027844+00:00
- actor: claude-code
  id: 01m9h86s62edh3q5a9wyh08nst
  text: |-
    ### review — clean
    - evidence: main c0054a0e (5553 passed, 1 known issue); pin Extras 076bc6ae; sah review: 7 then 2 findings fixed, last pass 0
    - one Extras reader everywhere, also in the JavaScript preamble; two different values are refused (CONFLICTING_PARAMETER); ambiguousClaim removed; the host check sees the arguments after the reader
    - next: Extras can be told that this package no longer uses OperationResolver.unwrappingArguments
  timestamp: 2026-12-11T00:31:47.906228+00:00
position_column: done
position_ordinal: ffffffffffd880
title: One function reads the spellings of a parameter, in code mode and in each tool
---
## Why

In code mode, a key with no value hides another spelling of the same parameter that has a value. `ToolInvoker.swift:213` changes and checks the payload before the tool gets it. Example: `tools.sessions.addSession({ message: "go", tags: "", Tags: ["new"] })` starts a session with no tag and gives no message. `renameSession({ id, title: null, Title: "y" })` is refused, but `{ id, Title: "y" }` works. The code is shared by all tools. It was found in the fourth review of ^hgthdmr. The coordinator decided that it is a card of its own (2026-12-06).

## What

One rule for all tools:

- A key with no value never hides another spelling of the same parameter that has a value.
- Two spellings of one parameter that both have a value and differ give an error that names the two. There is never a silent choice. Two spellings with the same value are accepted.
- What "no value" means is defined one time: null and a text with only space. An empty list is a value. Look at each parameter where an empty text has a meaning, and record it.

The rule is ONE function. `ToolInvoker` and the reader of the `sessions` tool (`SessionsPayloadReader`, a0368afa) use the same one. The reader takes the first value today when two values differ, so this changes there too.

## Design first

Examine if the function belongs in FoundationModelsExtras beside `OperationResolver.unwrappingArguments(_:)`. If yes, send the coordinator the signature and the rule before code, and Extras makes it. Examine also the GraphQL endpoints: what does the toolkit do with two aliases of one argument?

## Tests

- A table over each parameter of each tool, made from the descriptors, in code mode and in a direct call: a blank main name with a value in another spelling, the opposite, two equal values, and two different values.
- The table finds a new tool with no change of the test.
- A normal call gives the same result as before. #tool-consistency