---
id: 243
title: The Yes / No window hid the question it answers
status: fixed
symptom: At a locked door, with the hero in the lower half of the room, "Locked. Use a Key?" shows only its line ends beside the Yes / No window.
tags: love,render,ui,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S007
---

Both windows stood at the top of the screen. `love/render/message.lua` now puts the answer beside the dialog, over or under it.
The scene `locked-door` shows it, `love/render/ffa_hud_selftest.lua` checks it.
