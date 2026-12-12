---
comments:
- actor: wballard
  id: 01m9g986gmwbdrntarfraqbz7j
  text: 'Done on main 4ec7182a (full run 5312; review PASS). MCPTestServer exports WrappingTransport, SendReportingTransport (waitUntilSent ends on send, disconnect, stream end, reader stop or cancel; hasSent tells which) and ReceiveRecordingTransport. The old to: TestGate parameter is gone.'
  timestamp: 2026-12-10T15:30:48.468136+00:00
position_column: done
position_ordinal: ffffffffffbf80
title: MCPTestServer product exports SendReportingTransport, ReceiveRecordingTransport and WrappingTransport (for ACPAgent)
---
From ACPAgent: so its MCP HTTP tests FAIL rather than hang if swift-sdk regresses (a hung test stalled a full run), move SendReportingTransport, ReceiveRecordingTransport and WrappingTransport from our test target into the MCPTestServer product (public, documented), and use them from there in our own tests. ACPAgent's two HTTP tests: the first call's elicitation before the event stream opens, and a list_changed during a call. Send ACPAgent the id. #mcp #tests