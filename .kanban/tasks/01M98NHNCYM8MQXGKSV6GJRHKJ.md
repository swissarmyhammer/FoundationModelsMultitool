---
assignees:
- claude-code
position_column: todo
position_ordinal: a280
title: A share answer says why a share stayed private
---
## Why
TestudoApp main 77e3a438 (privacy fix): `anyoneWithLink: false` gives a private share, and a request with true never opens a share of the session that exists; it keeps its access, and the result gives the actual access. A model that asked for true and reads only the link thinks that anyone can open it.

## Work
- [ ] `add share` and `edit share`: when the asked `anyoneWithLink` is true and the result says false, the answer (`SessionsToolText+Share.swift`, the share answer) says, by a compare of the request with the result and with no new field: "A share of this session exists and is private (only the invited people). The access did not change. To open it to anyone with the link, remove the share and add it again, or change it in the system share UI. Do not retry."
- [ ] The endpoint: `addShare` and `updateShare` give `SessionShare` with `anyoneWithLink`; it has no text field. State in the field texts what a GraphQL caller sees: the actual access in `anyoneWithLink`, which can differ from the input.
- [ ] The description of `add share`: a private share is usable only after the owner invites people in the system share UI, because the tool cannot invite a person.
- [ ] Tests: a fake sharer that keeps a private share private; the answer has the sentence; a request that agrees with the result has no such sentence.

Source: coordinator 2026-12-07, from TestudoApp 77e3a438.