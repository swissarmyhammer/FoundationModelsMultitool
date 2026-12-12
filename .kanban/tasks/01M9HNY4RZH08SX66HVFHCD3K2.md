---
comments:
- actor: wballard
  id: 01m9hnyf8b88hfxgw23zb3zqbt
  text: 'Coordinator''s order: first the duplicate-key refusal and the zero-byte rule; THEN the first item here: an edit''s error gives file content only when the caller may read that file, else the coded reason and the line numbers with no content (red test first; main and the app line); then the other items. Starts at the next free lane slot.'
  timestamp: 2026-12-11T04:31:55.659958+00:00
- actor: wballard
  id: 01m9hy5j19xm2c2vk8vz3x5svz
  text: 'Items 1 and 2 done, plus add share needs read message: main 21d3c96c (5764 passed; reviewed), unknownfacts-app 42e7c38e (known state only; reviewed). New public FilesTool.checkingContentReads(with:). Open: a caller that may edit but not read can rebuild a file from failing edits (docs/SECURITY.md); a read file rule does not stop grep, git show, snapshot diffs or cat; edit share and show share give the link without read session/read message; the other items of this card.'
  timestamp: 2026-12-11T06:55:36.489114+00:00
- actor: claude-code
  id: 01m9n3gjd3gdjkhvhejsenng57
  text: 'Closed (2026-12-12), OBSOLETE by the user''s decision (rule grain "One event per call"): the per-field read questions go with the per-field gate, and the user wants no extra rule/security mechanisms. The WIP of the lane (ebc2c76b) is archived as a tag and not merged. The edit/patch parts that landed earlier (3510d024, 74f0522d, b9d37bc1, e58057da, kytx9nr) are removed by cards 0kth8ya and the per-field gate removal.'
  timestamp: 2026-12-12T12:26:43.491883+00:00
position_column: done
position_ordinal: ffffffffffff8280
title: 'SECURITY: file lines and details come back through edit errors, edit results and tool verbs without their read'
---
From the review of ^xybq31d (the reviewer's reading, not run). In order of weight:
- [ ] A failed updateFile / patchFiles (and tools.files.edit) puts lines of the file in the error with read file denied.
- [ ] A successful tools.files.edit returns the whole file without asking read file.
- [ ] edit share, show share and share { url } give the share link without read session; add share does not ask read message, though fork does.
- [ ] sessions tool verbs (trash, restore, tag, untag, edit, fork, continue) print facts that show session protects.
- [ ] mcpServers tool verbs (enable, disable, edit, restore, tag, untag) print server details without show mcp server.
- [ ] A host with its own gate, or only an inner-call check, gets no per-field reads (Extras / ACPAgent). #security #rules #files