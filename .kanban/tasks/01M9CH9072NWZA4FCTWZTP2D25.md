---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffff8180
title: A transport instance that connected over another MCPServer is not detected as closed
---
From the Router's ^t939ret (open point 1). Each `MCPServer` records (weakly) the transport instances that connected over it, so a `connectionClosed` from a recorded instance becomes `transportClosed` with no retry. An instance that connected over ANOTHER `MCPServer`, and is then given to this one, is not in this record: its `connectionClosed` is retried with backoff and ends in `backoffExhausted(.connectionEnded)`, which is the wrong cause.
- [ ] Decide: one record shared by every MCPServer of the process (for example a weak global set), or a mark on the transport.
- [ ] Test: an instance used by server A, then given to server B, gives `transportClosed` on B with no retry.
#mcp