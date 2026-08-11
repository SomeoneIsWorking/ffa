---
id: I006
kind: instrument
status: trusted
created: 2026-08-11
---

## Instrument

scripts/check-collision.sh + ffa --check-collision — the tile-collision rule against real play

## Validated by

Run against BOTH classes, which is the whole reason to trust it. NEGATIVE CLASS (must fail): replaying tests/fixtures/enemies.log with the OLD one-stage rule (land passable iff attr & $30) produces 26 disagreements and exit 1, each one the player walking north through a doorway cell (attr $0008, x=80) that the old rule called blocked. POSITIVE CLASS (must pass): the transcribed rule produces 0 disagreements and exit 0 over the same 14611 frames. So the check can distinguish a right rule from a wrong one on real data, and it was the wrong one that the project shipped. It also refuses the vacuous pass: 0 moves tested is exit 1, not a clean run, and the bind fails loudly when the ROM's metatile attributes are absent rather than agreeing with everything. BLIND SPOTS IT STATES ITSELF: (1) one-directional — a move the game made and the rule forbids is a falsification, but 'the player did not move' is not tested because no-input, the playfield boundary and object collision are confounders it cannot see; (2) 0 of the 361 tested moves crossed a half-tile cell, so it currently verifies the coordinate chain and the FIRST stage only, and it prints that rather than reporting clean; (3) frames that are not 8px-aligned are excluded because the game does not run the check on them either, and the count is reported (2131 of 14611 in the enemies fixture).

## Known failure modes

(none recorded yet)
