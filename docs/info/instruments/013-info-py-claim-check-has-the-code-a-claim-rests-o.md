---
id: I013
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

info.py claim check — has the code a claim rests on moved?

## Validated by

RE-VALIDATED 2026-08-12 after finding it useless in practice. IT WAS AN ALARM THAT ALWAYS FIRED: 22 of 37 claims reported STALE, and a scope census showed 36 of 36 staleness hits were FILE-scope and ZERO were symbol-scope. A file-scope dep says 'some commit touched a file this claim names' — src/main.cpp alone had moved 39 times — so it cannot distinguish an unrelated edit from a real invalidation. I ignored the 22 warnings myself earlier in the same session, which is the tell. FIXED by splitting the verdict: symbol-scope staleness is the actionable list and sets the exit status; file-scope is a named, counted advisory that states it is NOT evidence of rot and how to narrow it. Applied to both surfaces —  and the  run at session start. VALIDATED AGAINST BOTH CLASSES: the --selftest gained a fourth fixture claim (C004, bare file dep, file edited) which must be detected but demoted, alongside C001 (cited function edited -> actionable) which must NOT be demoted; mutating staleness_strength() to return a constant is CAUGHT in both directions (exit 1 for always-symbol and always-file). That mutation test first came back BLIND because the selftest carried its own copy of the strength lambda and was asserting against a duplicate rather than the shipping code — hoisted to one module-scope definition, staleness_strength(), used by both. PROVEN ON REAL DATA: narrowing C044 from two bare files to room_harvest.cpp#observe_room and check_extraction.py#main moved it out of the advisory list into the actionable one as a TRUE positive (main really had been edited by 18711c3 after the claim was written); re-verifying against the stricter gate and confirming it returned the list to 0. So the actionable list is now 0 of 37 and every entry that appears in it will mean something.

## Known failure modes

(none recorded yet)
