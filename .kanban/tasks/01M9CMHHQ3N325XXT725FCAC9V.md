---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffff8280
title: 'SecondConnectTests: the same-server cases use the retry(over:on:clock:) helper'
---
From the review of the Router's ^ztp2d25. The new `ConnectedTransportRecordTests` uses a helper `retry(over:on:clock:)`, while the same-server cases in `SecondConnectTests` still build their retry by hand. Move them onto the helper, so that one place makes the retry. The tests must keep the same claims. Small; tests only.
#mcp #tests