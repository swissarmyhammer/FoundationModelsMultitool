---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9avyy62j2r3pkkf14snbea1
  text: 'USER DECISION Q-F1 (2026-12-08): `trash` of a file or folder moves it to the macOS Trash (`FileManager.trashItem`). It covers delete and remove directory. The files group has no `restore` and no `emptyTrash`, because Finder puts the file back.'
  timestamp: 2026-12-08T13:02:21.378344+00:00
- actor: claude-code
  id: 01m9b2jh4w1cc2ypc59993qb3e
  text: 'Note (coordinator answer 5, 2026-12-08): `trash file` of the files noun tool moves the item to the macOS Trash through the Delete and RemoveDirectory verbs (`removal: FileRemoval.Trash`). The FileChangeJournal still records each trashed file as a `FileChangeKind.delete` change with its old text. Whether a trash needs its own journal kind (for example `trash`, with the path in the Trash) is open; the journal was not changed in this card.'
  timestamp: 2026-12-08T14:57:54.844109+00:00
position_column: done
position_ordinal: ffffffffe180
title: 'The files noun tool: search, read, write, edit, list, trash in the @Operation form'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Coordinator: START NOW (2026-12-08), the decided shapes. Q8: the plain capability tools become noun tools in the @Operation form.
- [ ] A `files` operation tool (OperationDescribing, the form of SessionsTool) with the operations:
  - `search`: covers glob and grep (a name pattern, a text or regex, or both);
  - `read`;
  - `write`: a folder is made when a file is written into it;
  - `edit`: covers patch;
  - `list`;
  - `trash`: covers delete and remove directory.
- [ ] Each operation reuses today's engines (Read, Write, EditEngine, GrepEngine, glob, FileWalker), not copies. Lists use Extras ListPaging (`limit`/`cursor`, default 10, no maximum).
- [ ] The argument names come from the lane F tables (FileNames).
- [ ] Built BESIDE: the files capability verbs stay until step 5. It is not mounted as a direct tool until M6. `exposure:` is added when Extras piece (3) lands.
- [ ] Tests for each operation. Send each shape to ACPAgent and TestudoApp before the push. #unified-namespace #files