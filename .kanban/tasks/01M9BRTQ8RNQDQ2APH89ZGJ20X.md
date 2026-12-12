---
assignees:
- claude-code
position_column: done
position_ordinal: fffffffff480
title: FolderTreeWatch moves onto FolderWatch (one watcher, a real proof of the stream)
---
Coordinator decision (2026-12-08), from AgentViewKit's review of ^bf78wn5. HELP LANE: AgentViewKit, the owner of FolderWatch, does it AFTER step 3b (the files group) is on Multitool main.
Why: Multitool's own `FolderTreeWatch` is a second watcher beside FolderWatch. After the first compare it cannot see a change that FSEvents loses. FolderWatch has a real proof of the stream: the chmod marker of the root, `.eventsLost`, and "not watched" with its reason.
Work:
- [ ] Add the dependency on the FolderWatch package (github swissarmyhammer/FolderWatch). Its product `FolderWatch` needs macOS 15 and depends only on swift-log, which Multitool already uses. `FolderWatchTestSupport` is for the tests.
- [ ] The synchronous `Starter` seam wraps the async `FolderWatcher.watch(_:)`.
- [ ] `FilesGraphTreeState` in FilesGraphChanges.swift reads FolderWatch's states. `.eventsLost` makes a full compare, and "not watched" ends the feed with a coded error and its reason.
- [ ] Remove FolderTreeWatch.
- [ ] Tests through `FolderWatchTestSupport.GivenFolderEvents` (gated, no clock): a lost event gives one full compare and the change comes; "not watched" gives the coded end.
#files