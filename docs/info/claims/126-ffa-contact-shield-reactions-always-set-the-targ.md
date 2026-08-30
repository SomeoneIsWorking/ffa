---
id: C126
kind: claim
status: holds
created: 2026-08-30
tags: ffa,shield,contact,reaction,npc,push,godot,s016
depends: src/app/player_shield_contact_oracle_main.cpp#observe_case, godot/game/player_shield_contact_reaction.gd#resolve
---

## Claim

FFA contact shield reactions always set the target behavior delay and damage timer to 1 and preserve its collision low nibble under class $b0; pushObject receives $80 OR player direction. A boundary block preserves both object directions and target position, while success moves the target by its speed in that direction, writes target direction $90 OR direction, and sets player direction bit $40.

## Evidence

scripts/build-rom.sh rebuilt the supplied base ROM byte-identically; ffa-player-shield-contact-oracle directly invoked bank03:$4641 for east/west/north/south with real Bronze Shield and Rabite data, running real pushObject while forcing its boundary outcome; tools/check_player_shield_contact_oracle.py matched the shipping Godot rule for 8/8 cases and rejected a collision-class mutation.

## What would falsify it

Any real enemyCollisionHandling call with the same shield gate and push boundary outcome produces a different timer, collision, direction, or speed-scaled position transition, or the live comparator diverges after source changes.
