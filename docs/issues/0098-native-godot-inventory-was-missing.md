---
id: 98
title: Native Godot session had no FFA inventory state
status: resolved
symptom: The native Godot session could decode a Broad Sword attack input but had no owned item, spell, or equipment slots to support FFA progression or later menu/item-use ports
tags: native-game,inventory,porting,ffa
created: 2026-08-29
updated: 2026-08-29
state-items: S007,S010,S016
---

Root cause: equipment-table AP decoding was a standalone caller seam, while the native session had
no owner for FFA's inventory arrays or the one-based/high-bit slot representation. That left the
current weapon configured outside the state that future pickups, equipment changes, and item use
must mutate.

Resolution: `ffa_item_decoder.gd` copies the three bounded bank-02 metadata tables during setup,
and `inventory.gd` owns FFA's sixteen item slots, eight known-spell slots, twelve equipment slots,
multi-use amounts, first-empty insertion, masked non-compacting removal, equipment powers, and
equipped-weapon selection. The native session seeds and equips the configured Broad Sword through
that owner, then releases the ROM bytes. Item effects, menu input, progression, and persistence
remain explicit gaps rather than being implied by this state boundary.
