---
id: I045
kind: instrument
status: trusted
created: 2026-09-05
---

## Instrument

tools/check_player_attack_oracle.py + ffa-player-attack-oracle + godot/game/player_attack_oracle_runner.gd

## Validated by

Byte-identical normal entry and attackObjectFunction03/08 execute 355 cases / 4367 ticks,
compared with the shipping Godot executor and source-identified decoded programs:

- Ice: 335 cases / 2343 ticks. All 16 held direction nibbles across eight retained headings,
  both collision verdicts, four source-entry directions, timer hold/zero wrap, released/changing
  input, and screen-edge/wrap removal. Entry includes five player byte positions in all four
  streams: 315 accepted entries, 20 retired entries, and 335 entry tile queries.
- Standing full-Will sword: 20 cases / 2024 ticks. All four streams 12–15, accepted/refused
  entry, continuing collision refusal, repeated eight-record/32-tick loops, and zero-byte timer
  wrap. Comparison includes the next-record index, not just position and direction.
- Real initSpecialAttackTimer/timerStart/timer tick and query execute the allocated 480 ticks.
  Native lifetime matches the initial, 479-tick, and 480-tick remaining/expiry observations.
- Ordinary lifecycle: 20 additional metadata cases across four directions execute the real
  `gameStateNormal.a_or_b_button` launch branch and `gameStateAttack` with its real seven-slot
  dispatcher. Refused launch returns state0 immediately; accepted launch and timer-waiting retain
  state2; empty dispatch and final-record retirement return state0 in that invocation. Native
  `FfaNativeAttackStep` launch/continuation publication matches state, all seven function slots,
  active timer/record index, dispatcher count, and tile-query count. Inactive timer storage is
  deliberately excluded. Six state/slot/timer/step/call mutations and missing coverage/state are
  rejected by the comparator selftest.

The comparator accepts identical fixtures and rejects seven mutated gameplay samples, a malformed
case, and three duration/expiry/coverage mutations. Real equipped Ice also reaches state 8 through
FfaNativePlayerAttackRuntime. Native inactive slots normalize offscreen hardware records to
inactive/function0. Collision verdict and NPC-overlap absence are injected; active fields and
tile-query counts are compared. Sprite direction is observed, not GPU upload contents.

## Known failure modes

Entry comparison executes bank01:$5538-$5597 through the guest's real moveGridlessObject;
the injected tile verdict does not exercise attackTile effects or NPC-hit mutation. It establishes
normal-record collision retirement and byte-wrapped placement for Ice and standing sword, not all
attack programs. The timer comparison proves allocation and decrement/expiry, not the complete
gameStateSpecialAttack scheduler, directional movement, NPC interruption, or status interaction.
Rendered attack art, natural world collision, state-7 target-relative collision, tile effects,
spell-hit transformations, and whole-session fidelity remain outside this instrument.
Ordinary lifecycle launch starts after the original's input-eligibility gate; continuing NPC
update, sprite/HUD upload, and sound sinks are stubbed. NPC-driven interruption and visible pose
restoration are not proven by the lifecycle rows. No launch or dispatcher result is stubbed.
