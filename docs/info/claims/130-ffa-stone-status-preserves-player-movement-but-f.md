---
id: C130
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,player,stone,status,presentation,S016
depends: third_party/FFA-Disassembly/src/bank01_player.asm#getModifiedPlayerState, godot/app/player_billboard.gd#present, godot/app/native_game_session.gd#_update_presentation, godot/game/player_status_presentation_self_test.gd#_run
reconfirmed: 2026-08-30
verified_at: 2026-08-30 11:32:05
---

## Claim

FFA Stone status preserves player movement but forces the standing directional pose.

## Evidence

Byte-identical bank01 `getModifiedPlayerState` at `$4979-$4984` returns early only for player-freeze
flag bit 3; otherwise Stone bit 2 clears sprite-selection bit 4. `gameStateNormal` still evaluates
and applies d-pad movement. The real-scene presentation test moves the native player east while
Stone is active, observes the standing-east animation, then clears Stone and observes the
walking-east animation from the same cached pose set.

## What would falsify it

A corrected byte-identical listing or live trace shows Stone blocks/slows movement or selects a
non-standing pose, or the production scene moves under Stone while presenting a walking pose.

## Re-confirmed 2026-08-30

`./scripts/verify.py` passed the complete Godot suite including the 5-check real-scene Stone/Moogle
presentation test, exact-ROM build, 480-case and 36,992-tick NPC oracle, 8-case shield oracle,
52 CTest targets, 16 native self-checks, and the 57-file clang-tidy sweep. `./run.sh` launched the
Godot product and the exact PTY session was stopped without a residual process.
