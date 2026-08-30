---
id: 95
title: Native Godot actor roster was Rabite-only
status: resolved
symptom: The native session could present and tick only the hand-authored Rabite kind even though FFA NPC_DATA contains the complete actor record and per-actor behavior selectors
tags: native-game,actors,behavior,session
created: 2026-08-29
updated: 2026-08-29
state-items: S016
---

Root cause: `ffa_npc_decoder.gd` rejected every NPC_DATA row except type `$11`, `native_npc_roster.gd` accepted only the literal `rabite` kind, and `native_npc_actor.gd` hard-wired the Rabite behavior rows. That made the native session's actor state diverge from the source table before the first gameplay tick.

Resolution: the decoder now bounds and copies any evidenced 24-byte NPC_DATA row, decodes the shared bank-03 `$563e` 30×32 behavior table during initialization, and the roster maps named authored kinds to source IDs. `npc_behavior.gd` owns the shared proximity/HP selector and behavior-row choice; `rabite_behavior.gd` is only a compatibility facade for its focused tests. The authored source now contains three Rabites, one Goblin, one Jellyfish, and one Swampman. The real-ROM session test verifies all six native actors, source stat speeds and selectors, both representative high-family entries, ROM-byte release after setup, and the existing projectile/combat paths. A later live oracle proved every forced high action exact; broader actor content and organic spawn/selector/session parity remain separate S016 gaps.
