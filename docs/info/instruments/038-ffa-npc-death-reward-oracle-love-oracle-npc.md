---
id: I038
kind: instrument
status: trusted
created: 2026-09-04
reconfirmed: 2026-09-30
---

## Instrument

`src/app/npc_death_reward_oracle_main.cpp` (`ffa-npc-death-reward-oracle`),
`love/oracle/npc_death_reward.lua`, and `tools/check_npc_death_reward_oracle.py`.

## Validated by

Live positive (re-run 2026-09-30): after `scripts/build-rom.sh` reports the disassembly byte-identical,
four Chibidevil `processNpcDeath` cases match the LÖVE production owners 4/4 across reward RNG and
arithmetic, XP and money saturation, miss, matching-slot and unmatched-slot-zero chest selection,
source object/runtime-slot replacement, the two spawn RNG draws, chest collision/HP initialization,
the open-script slot, the nearest tile, and the final RNG state. The comparator selftest accepts the
exact matrix and rejects a changed chest selection and an incomplete 3/4 matrix; the live run mutates
the matched chest actor and rejects it.

## Known failure modes

The oracle bounds `processNpcDeath` through the immediate dynamic-chest spawn. It does not compare
hit entry or the preceding recovery duration. The LÖVE native leg locates the guest fixture actor by
scanning authored terrain (2,369 candidate positions in 256 rooms) for the source tile the guest
reports in `spawn_x`/`spawn_y`, because the fixture's raw source pixel position lives only in the C++
producer; those two compared fields are therefore a search result, not an independent projection. The
other 33 compared fields are independently derived. It also does not compare the later player
collision, chest-program messages/effects, or empty-chest conversion against a live guest; those
paths retain focused production regressions.
