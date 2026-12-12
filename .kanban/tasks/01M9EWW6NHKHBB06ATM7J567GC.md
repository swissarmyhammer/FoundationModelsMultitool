---
position_column: todo
position_ordinal: f180
title: MultiToolConfiguration.defaultInlineSettleGrace (6 s) goes when ACPAgent's measurement gives a sourced number
---
Coordinator, 2026-12-09: keep MultiToolConfiguration.defaultInlineSettleGrace = 6 s as it is now (a named constant, source Extras c18a9aa, pinned by a test; a4664b85); no host break for it today. It changes ONE time: when ACPAgent's measurement card gives a number with a source, the host states it, and this default goes (the parameter becomes required). #numbers