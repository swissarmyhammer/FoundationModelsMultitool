---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9gx6pk6xw8d70j31wsqmdt0
  text: |-
    ### decision
    - coordinator: (1) the tool door answers SECRET_VALUE_REFUSED; (2) redact hides only the secret value's place, and when a whole argument is redacted the judge gets a marker and a rule that needs the text fails closed (coded refusal). Red tests first.
    - at app pin 0d7d35bd (read): no SecretArgumentPaths (so (2) is main only), and no SECRET_VALUE_REFUSED at all: addMCPServer/updateMCPServer write headerSecrets/envSecrets from a model (MCPServersGraph.swift:327,347). Asked the coordinator whether the refusal goes on unknownfacts-app.
  timestamp: 2026-12-10T21:19:30.918863+00:00
- actor: claude-code
  id: 01m9gx6y4kd1rc10ra0vmjqj23
  text: |-
    ### decision
    - coordinator: yes, the refusal goes on unknownfacts-app as the fourth item, after the three lanes: f5e23659 + the trust rule of 9f32b81f (only userDevice; fails closed) + the tool-door refusal.
    - condition (test on the branch): a userDevice viewer's addMCPServer with headerSecrets still works (the app's Settings path); a model, an .external viewer and a no-viewer call get SECRET_VALUE_REFUSED and write nothing to the Keychain.
  timestamp: 2026-12-10T21:19:38.643815+00:00
- actor: claude-code
  id: 01m9h2aqmxn99mhmyzjvx46z2x
  text: |-
    ### review — clean
    - evidence: main af781f95 (sd-full: 5480 passed, 1 known issue); unknownfacts-app a0a61dba (only the known-state failures); independent security review, three passes, final verdict pass for both
    - new public API (main): SecretRedaction, SecretArgumentPaths.redaction(of:), InnerCall.hidesText; the host denies with its own code
    - limits: GraphQLArguments in Extras drops an extra headerSecrets key of a direct graphql call before Multitool sees it (Extras card needed)
  timestamp: 2026-12-10T22:49:05.949143+00:00
position_column: done
position_ordinal: ffffffffffd180
title: 'SECURITY: the mcpServers tool door drops headerSecrets silently; redact hides a whole text with no sign'
---
From ACPAgent's redaction lane, read at 93c440b4.

- [ ] The `mcpServers` TOOL door has no input for headerSecrets: it drops the key and asks the person to approve the add. D100 (d) says each door refuses with SECRET_VALUE_REFUSED. Refuse it there (also envSecrets), with a test.
- [ ] `SecretArgumentPaths.redact` replaces a WHOLE text with the mark when it cannot read it (a snippet that only contains the word headerSecrets), so a caller that checks the redacted text sees nothing: `git push origin main # headerSecrets` passes a deny rule. Make the case visible in the API (redact says whether it replaced the whole text).
- [ ] On main, and on unknownfacts-app where that line has the same code (say by reading). #security #mcp