---
assignees:
- claude-code
attachments:
- 01M977G807FJGDMAM6WFPX4AAZ-external-feed-sequences.zip
- 01M977G87W3Q53AKM03B82T8FM-differences.txt
position_column: todo
position_ordinal: '9180'
title: An external client can guess a hidden continue of an external session in rare sequences
---
## What stays open
The change feed for the external sessions hides a continue that the client must not see. In rare sequences the client still gets a different event, and can guess that a hidden continue is probable. It never gets an id, and no row is lost for ever.

- The fourth security review of the card 01M96XR0Q8ZDR33ZGNFAPHFF0E tried 1850 sequences with a hidden continue on 53b71864. 67 of them give a difference. The old filter gave 169, and lost a row in 28.
- Examples: a row goes back to its first value before the filter read the old row, or a removed file comes back before that read.
- Main sent an event for each hidden continue, so the new state is better.

## State of the decision
Accepted by the coordinator for the push, NOT by the user. The user must confirm the acceptance of a known leak.

## Evidence that this card needs
- [ ] The program of the review that makes the 1850 sequences, or the list of the 67 sequences, is an attachment of this card.
- [ ] A test in the suite shows the rest as a known issue that names this card. Outside the mark, the test requires what must hold: no id, and no lost row.
- [ ] `docs/SECURITY.md` says in exact words what an external client can learn, and in which sequences.

## Place for a new design
The keyed change log of Extras (its card 01M97721AY18Q93AQS5BZWBCV2). First find out if that log can carry the external feed. Write no more single corrections in the filter.

## Acceptance
- [ ] The same program gives 0 differences, the known issue is gone, and no row is lost.