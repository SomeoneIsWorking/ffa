---
id: 90
title: Native combat collision is not wired into the session
status: investigating
symptom: Native attack resolver exists but no attack input or damage state changes in the native session
tags: native-game,combat,damage,session
created: 2026-08-28
updated: 2026-08-28
---

Root cause: the native session currently owns movement only, and the ROM damage path still needs evidenced inputs for attack frames, target runtime data, defense, shields, elemental modifiers, and randomness. The bounded collision seam in src/game/native_combat.{h,cpp} reproduces first-hit eligibility and ordering, but it is intentionally not called by NativeGameSession. Next step: isolate the attack-frame and damage-state contract against the FFA oracle, then add a session-level regression before wiring it.
