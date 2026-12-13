---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffa980
title: 'withDirectOnlyTool: mount an OperationDescribing tool as a direct tool only, replaceable per session grant (ACPAgent 3q2q8t8)'
---
ACPAgent needs `start agent` as a direct tool with NO runCode verb (Agents is not a Multitool capability). Add a registration (withDirectOnlyTool(_:)) that mounts an OperationDescribing tool direct-only (no verb, absent from tools.* in a snippet) and a staged registry swap that takes a replacement for that name per session surface. Red test first: callable directly; absent from tools.* in a snippet; a second registration for a session replaces the first. #feature #tools