---
id: I034
kind: instrument
status: trusted
created: 2026-08-30
---

## Instrument

tools/check_new_game_state_oracle.py

## Validated by

Live positive: after the byte-identical ROM gate, bank00:`$2f88` clears all sixteen script-flag
bytes and bank02:`$6e25` returns through SameBoy in its zero-status boot context. The comparator
accepts 84/84 bounded inventory/equipped bytes, all sixteen flags, and every scalar against Godot.
Other answer: `--selftest` rejects a 15/16 item range and a set script flag; every live run mutates
the first flag and rejects it.

## Known failure modes

Calling the routine from raw SameBoy reset RAM without first reproducing boot's zero status is
nondeterministic: `calulateAPDP` runs before the routine clears status and returns early if the
uninitialized Moog bit is set. The instrument now establishes that precondition explicitly while
poisoning the two ranges whose clearing it tests.
