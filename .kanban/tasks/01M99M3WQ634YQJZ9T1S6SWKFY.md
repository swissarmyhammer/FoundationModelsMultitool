---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99rwt37ee95tpt6r2p3n01z
  text: |-
    ### Also at the Extras pin move of this card: the closed-wrapper corrective (Extras main 121cea6)
    When the `arguments` wrapper holds an op and stays closed, "No operation is named" adds, after "Name the operation in `op`.": "The `arguments` wrapper stays closed because `id` beside it has a value; send `id` inside it or remove it." (two keys: "because `id`, `title` beside it have values; send them inside it or remove them."; keys sorted, in backticks). A null or blank op beside it is never named. Only the text changes, not which calls run. `OperationError.unnamedOperation` has a third value `closedWrapperKeys: [String] = []`. Our sessions tests that compare that answer exactly take the new text; add a test of the one-key and two-key forms through the sessions tool.
  timestamp: 2026-12-08T02:49:31.495062+00:00
- actor: claude-code
  id: 01m99tz76f0s0z7gs2npharsqx
  text: |-
    ### Extras 040d345 is on its main (2026-12-07)
    The shared `show <noun>` with no id → the first page of `list <nouns>` is in Extras' OperationTool (only an absent id; a blank id is a given id and show refuses it; the list must need no required argument). `operation(for:)` is unchanged. Lane F's pin move (sandbox-shared-aliases) takes Extras 040d345, so this card needs no pin move of its own: it starts after lane F is on Multitool main. Scope: remove the copy in SessionsPayloadReader.payload(of:) and the own form of `show mcp server` with no id (873e2658); tests: no id gives the first page; `id: ""` and `id: "  "` give the refusal of show; also the closed-wrapper corrective text (121cea6, above).
  timestamp: 2026-12-08T03:25:47.599206+00:00
- actor: wballard
  id: 01m9fz8ywymn0maahd389205am
  text: 'Extras null-is-absent e6c54c6 (on its main 5a36391, not on Extras main yet): a required parameter with a JSON null is MISSING; show session with id: null gives the first page of list sessions. When Extras sends its main id: pin it, and change showWithANullIDPinsTheCurrentNullRuleOfExtras to expect the first page.'
  timestamp: 2026-12-10T12:36:27.678725+00:00
- actor: wballard
  id: 01m9g3vpg6fysskynwv8fwwz99
  text: 'Done on main 70227957 (full run 5340 tests; three reviews). show session uses the Extras fallback (Extras 9af311b: absent or null id gives the first page of list sessions); a blank id gives NOT_FOUND; show sessions ignores filters with Extras'' note. Main pins now Extras 9af311b. Code mode: card ^hctvwwh.'
  timestamp: 2026-12-10T13:56:35.974284+00:00
position_column: done
position_ordinal: ffffffffffb980
title: show session with no id uses the shared fallback of Extras; a blank id is refused
---
From FoundationModelsExtras (2026-12-07): the shared `show <noun>` with no id → the first page of `list <nouns>` is built (Extras branch `show-no-id` 58f7726; it lands on Extras main after its lane D; Extras sends the id).

Its rules: ONLY an absent id falls back; a blank id (`""` or white space) is a given id, and the show runs and refuses it; the list must need no required argument.

Multitool has its own copy: `SessionsPayloadReader.payload(of:)` (about :96-105) rewrites `show session` to `list sessions` for no id AND for a blank id. The MCP side has `show mcp server` with no id (873e2658), covered by card 01M99B9T8F5XGDYH1M6YNPJE44.

- [ ] When the Extras id is on its main: remove the copy in SessionsPayloadReader, so the shared tool does it.
- [ ] Test: `show session` with no id gives the first page of the list; with `id: ""` and `id: "  "` it gives the refusal of show.
- [ ] `OperationTool.operation(for:)` keeps its contract (the op name alone), so `opString(named:)` is not affected; check it stays green.
- [ ] Do this after lane C (01M96KVE, the reader) is on main, because both change SessionsPayloadReader. #sessions #tool-consistency