---
id: I042
kind: instrument
status: trusted
created: 2026-09-04
---

## Instrument

ffa-player-status-consequence-oracle + godot/game/player_status_consequence_oracle_runner.gd + tools/check_player_status_consequence_oracle.py

## Validated by

Supplied-ROM live run executes Moogle save/zero/re-zero/restore, four controlled normal-input routes, and all 24 normal/Moogle/Stone direction-phase sprite selections; all 29 cases match the shipping Godot owners, while a forced standing Stone mutation and an incomplete 28/29 matrix are rejected.

## Known failure modes

The input-route cases stub unrelated NPC, collision, attack-object, and sprite bodies after observing
their entry and controlling their return flags; they prove the exact branch choice, not organic room
collision or a whole rendered frame. The pose cases execute the complete source selection routine but
stub tile copying, terrain attribute lookup, and physics after counting them. Defense re-zero uses a
controlled newly derived DP input rather than invoking the equipment menu. Those downstream owners
remain covered by their focused and production-session tests.
