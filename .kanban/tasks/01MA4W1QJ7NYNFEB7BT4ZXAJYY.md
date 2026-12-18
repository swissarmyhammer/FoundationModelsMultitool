---
assignees:
- claude-code
depends_on:
- 01MA4W1HHZT706YQNNPXBY99RH
position_column: todo
position_ordinal: '8180'
title: 'Audit: merge each job Multitool does through two or more implementations'
---
User: "i didn't ask for two different ways to create sub agents". Find each place where Multitool does one job through two or more implementations; for each pair give files/lines, what differs, and the fix (one shared path, the other route calls it). Send the list to the ACP session (foundationmodelsacpagent-f4) BEFORE fixing; then fix with TDD. No special cases: merge the paths.

Candidates first:
- sessions start (Capabilities/Sessions/SessionsToolChangeOperations.swift ~78/117, SessionStartRequest startedBy: caller) vs sessions.sendMessage to an agent address: does Multitool build the start request two ways? (Router routes both to launchSubagent, card ^zq9dm8z.)
- A tool reached directly and through runCode: one instance, one decoder (see ^xby99rh).
- GraphQL groups vs op-style tools of the same noun (kanban, sessions, skills, files, shell): one implementation of a mutation and an op?
- Argument aliases / forgiving decoding: one shared normalizer or per-tool copies?
- Result shaping: output cuts (the Router attaching layer is now the one size rule; remove any other cut), pending envelope, error correctives.
- shell.run / execute / getLines / fullText: one command runner?