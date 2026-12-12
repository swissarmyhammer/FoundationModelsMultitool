---
comments:
- actor: wballard
  id: 01m9gmxq2sgcj3fv8z6nc9fe5r
  text: Done on main 3b525c80 (full run 5404; review PASS). listingToolsOfConnect is nonisolated(nonsending) and uses withValue(_:operation:); zero warnings from our Sources and Tests.
  timestamp: 2026-12-10T18:54:47.897276+00:00
position_column: done
position_ordinal: ffffffffffc780
title: DropObservingTransport.swift:227 uses a deprecated withValue(_:operation:isolation:file:line:)
---
Every build log shows this deprecation warning in our own code. Move to the replacement API named in the deprecation text, and keep the drop observation test green. Zero warnings in our sources. #mcp #warning