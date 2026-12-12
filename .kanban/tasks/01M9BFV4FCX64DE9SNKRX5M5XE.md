---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bk2304330xfzjp7pgqq1d7
  text: 'Router pin, at the same time: move to Router main 32a832ea or later, which includes c44efdcc''s deliveryNumber. One BREAK: add `case .toolsChanged: break` to the exhaustive `SessionEvent` switch at IntegrationTests/Tests/FoundationModelsMultitoolIntegrationTests/Support/ScenarioRunner.swift:441.'
  timestamp: 2026-12-08T19:46:01.860861+00:00
- actor: claude-code
  id: 01m9c06tapftzkcmqtp1nn0vsa
  text: |-
    DONE on main:
    - 3e564d08 (op-descriptor lane): Extras 90ad26f, registry 25afcc9 and Router 32a832ea; `owner`, `deliveryNumber`, the `toolsChanged` arm, and the `encoding` API in the feeds; the `verbAliases` filter is gone.
    - d9c7725e: Extras 3c82ed2 (the SearchPage clash).
    - e48b0915: Extras 35e50ac (the elicitation arms, the generic `encoding` call).
    - 16d99eb3: Extras 4aec169.
  timestamp: 2026-12-08T23:35:48.310590+00:00
position_column: done
position_ordinal: ffffffffec80
title: 'Pin Extras 5be1a06: group owner, drop own stream mapping, deliveryNumber'
---
Extras main 376065e (full run 0 failures), and later 5be1a06:
- cca094b `AsyncThrowingStream.encoding<Source>(_:with:errorResponse:)`, generic over the source element. A CodedError that ends the source gives one last response from `errorResponse`. Drop Multitool's own `mapping` of feed streams and call it.
- 182e340 `GraphQLCatalogGroup.owner: String`: an init parameter after `name`, default "". The group check gives a diagnostic for an empty owner. Each Multitool group states `owner: "FoundationModelsMultitool"` (step 3b's branch 4774036a already did this for files, snapshots, git, environment, mcpServers).
- 80ccfc9: a standard field needs no tool operation in the group check.
- 5771770: the unified search types, for part 3 and step 3b F2's `rows`.
- 5be1a06 NAMED BREAK: `SessionMessage.deliveryNumber: UInt64` is a REQUIRED init parameter and JSON key (after `sentAt`). Fix the one builder at `SessionsToolTextLineTests.swift:145`: add `deliveryNumber: 1`. Also public: `SessionMessage.withDeliveryNumber(_:)`, `ISO8601JSON.makeDecoder()`.
This also unblocks the doctor card (it waited for `owner`). The pin may come in the step 3b break window, as that branch needs 376065e.
#graphql