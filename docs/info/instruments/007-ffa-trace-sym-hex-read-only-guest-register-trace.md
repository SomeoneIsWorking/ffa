---
id: I007
kind: instrument
status: trusted
created: 2026-08-11
---

## Instrument

ffa --trace <sym|$hex> — read-only guest register trace (src/probe/trace_points.cpp)

## Validated by

Run against both classes before use. POSITIVE: --trace MultiplyHL_by_A over enemies.log prints register lines at $2b7b with plausible, varying values and reports the hit count. NEGATIVE, two kinds: an unresolvable name exits 1 with a message naming it and the table size, rather than binding nothing and later reporting 'never hit' — which would read as a fact about the game instead of a typo; and an address that resolves but is never executed ($7fff) prints an explicit NEVER REACHED warning saying that this is not evidence about the address being wrong. NON-PERTURBING BY CONSTRUCTION: it only reads registers in SameBoy's execution callback, which fires after the opcode's cycle_read, so it changes no guest state and no cycle count — claim C023 does not apply and it can be trusted on a run whose behaviour is the thing under investigation. It refuses to coexist with --override, since both need the single execution callback and one would silently win. OUTPUT IS CAPPED BY NOVELTY, not by a flat counter: the first --trace-limit hits plus every hit whose registers differ from the last shown, so a point hit 14,000 times with one state prints once and a point hit twice with two states prints both. PROVEN USEFUL: it falsified claim C027's headline and exposed the coordinate defect in instrument I006, neither of which two rounds of listing-reading had found.

## Known failure modes

(none recorded yet)
