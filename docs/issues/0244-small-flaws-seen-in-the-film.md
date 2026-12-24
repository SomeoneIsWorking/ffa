---
id: 244
title: Ragged equipment columns, bare ground beside the drains, a plain box in the castle's wood
status: fixed
symptom: In the film of chapters 27 and 30 the equipment list's columns do not line up, a brown band stands west of the castle's drains, and a flat block stands among the firs under the castle.
tags: love,render,ui,diorama,S006,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S006, S007
---

- `love/game/native_menu.lua`: numbers are right-aligned and "in use" is the line's value, which stands at the window's right edge.
- `love/render/diorama.lua`: beyond a place under the ground (`gloom=1`) lies the dark, not the sand of the open land's table.
- `data/diorama/stages/0f-castle.stage`: the outcrops in the wood grow peaks (`growth=crags`).
