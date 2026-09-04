---
id: I037
kind: instrument
status: trusted
created: 2026-09-04
---

## Instrument

ffa-level-up-lifecycle-oracle + godot/game/level_up_lifecycle_oracle_runner.gd + tools/check_level_up_lifecycle_oracle.py

## Validated by

Live positive: after the byte-identical ROM gate, the SameBoy producer completes 1/1 bounded five-input Power-growth route and the production Godot game scene completes the corresponding XP-16 transaction. The comparator matches all 160 ordered frame-setup, row, content, close, level, growth, and completion events; checks that `$21/$17/$18/$19` content shares the final frame-row tick and that the AP/DP setup follows the fourth preview item; validates the guest fanfare request/restore and both final states; its selftest rejects missing and late events, and every live run removes one preview-refresh event and rejects the mutation.

## Known failure modes

The comparison is one bounded level-1-to-2 Power/Yes route and compares ordered semantic events,
not guest instruction counts or idle-tick spacing. Focused native tests retain the No path and all
four growth rows. The guest trace validates the `$1c` fanfare request and restoration of track 7,
while the native runner requires queued nonzero `$1c` PCM and restoration of request `$07` before
accepting the route.
