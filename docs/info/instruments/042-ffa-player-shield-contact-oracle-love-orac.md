---
id: I042
kind: instrument
status: trusted
created: 2026-09-30
reconfirmed: 2026-09-30
---

## Instrument

`src/app/player_shield_contact_oracle_main.cpp` (`ffa-player-shield-contact-oracle`),
`love/oracle/player_shield_contact.lua`, and `tools/check_player_shield_contact_oracle.py`.

## Validated by

Live positive (re-run 2026-09-30): after `scripts/build-rom.sh` reports the disassembly
byte-identical, the eight `enemyCollisionHandling` player-branch cases (four cardinals x
boundary-blocked/successful push, with a real Bronze Shield and real Rabite stat row) match the LÖVE
reaction 8/8 across push direction, pushed target, push verdict, player direction byte, target
direction byte, collision class, both reaction timers, the object speed and the push displacement.
The comparator validates the guest's own evidence first — the `$80` push direction, the call
denominators that name which gate produced the verdict, both timers, the class, the untouched player
collision byte, both direction bytes and the speed-scaled displacement — and the comparator selftest
rejects a changed reaction field, a wrong gate denominator and a 7/8 matrix. The live run mutates the
target direction byte to `$11` and rejects it.

## Known failure modes

The guest fixture is a pair of in-RAM objects with the three `pushObject` gates stubbed, so its
blocked cases force a playfield-boundary verdict at an arbitrary position that has no authored world.
The LÖVE leg therefore builds its own contact in `data/diorama/terrain` with the same player
direction byte and the same target object speed (the guest reports it as `npc_object_speed`), and
reports which real gate blocked the push; the reaction itself is gate-independent. Fixture
coordinates, the guest's return value and the guest's call counts are validated on the guest side
only and are not compared. The oracle bounds the contact reaction: it does not compare the
pre-block shield decision (claim C125's owner), the knockback timer, the `secondaryCollisionHandling`
path `checkNpcsForCollisions` reports into (bank00 `$0988`), or how a session schedules the reaction
across frames. The class `$b0` playfield's south edge falls one source pixel past every room's local
window, so no authored position projects onto it; the south blocked case is produced by the authored
floor gate instead.
