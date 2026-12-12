---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9dx5nk59yqm8sw6yy3ykbdn
  text: 'Branch `watcher-window` is at a42cc4fc. The full run passed 4996 tests, the IntegrationTests build passed, and the review gave PASS. It uses `FilesFolderWatch` (`.watcher` / `.none`) and `TestFolderWatcher.shared`. The window pins (Router d61f23b0, FolderWatch 0c0f2a0) are saved at scratchpad/watcher-window.Package.resolved. At the window: re-pin to the Router''s main merge, merge main, make one full run, and push. The ACPAgent lines were sent.'
  timestamp: 2026-12-09T17:21:13.829766+00:00
- actor: wballard
  id: 01m9e6pa82q62zk68se8nztms2
  text: Done on main 444bd638 (Router cb502f9, FolderWatch 056040f; full run 5007 tests; IntegrationTests built).
  timestamp: 2026-12-09T20:07:36.450189+00:00
position_column: done
position_ordinal: ffffffffff9180
title: 'The watcher window: one host FolderWatcher for files and the Router (named break)'
---
A NAMED BREAK for ACPAgent. It merges only at the coordinator's watcher window, when a census confirms FolderWatch a85c85a. The user's decision: ONE shared FolderWatcher in an app process. Today there are four streams: ours (`FilesGraph.processWatcher`), ACPAgent's `HostFolderWatcher.shared`, AgentViewKit's status line default, and Kanban's `KanbanHost.shared`.
(A) The files capability takes the host's watcher as a REQUIRED value.
- `FilesGraph.processWatcher` goes, and with it the path that makes a watcher when none is given.
- `withFiles` / `FilesCapability.init` take a required `folderWatch:` that says either the host's watcher or "no watch" in words (for example `.watcher(FolderWatcher)` or `.none`), not a default and not `nil`.
(B) The Router's required `folderWatcher:` (Router card ^kb6kf4d, branch `inbox-folderwatch`): our call sites are IntegrationTests LiveRouterFixture.swift:787 and Tests StubRouterFixtures.swift:473. Each test process uses ONE watcher, or a FolderWatchTestSupport fake where a test drives the events.
- [ ] Pin FolderWatch a85c85a or newer, and the Router branch head.
- [ ] The IntegrationTests package builds here.
- [ ] List the exact lines that break in ACPAgent (its `withFiles` call, its Router construction).
#break #files #router