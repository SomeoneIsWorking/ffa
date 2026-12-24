---
id: 242
title: The menus and the level-up page were bare dark panels
status: fixed
symptom: The game's menu, the shop, the options and a new level show as dark boxes with small modern letters, while messages and the status bar are FFA's paper windows.
tags: love,render,ui,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S007
---

They were stand-ins from the port's first days; the film of the whole game (plan 0196) next to the original showed them.
`love/render/ffa_window.lua` `Window.frame` now draws FFA's frame at any size, `love/render/native_menu.lua` writes every menu in it, and
`love/render/level_up.lua` shows FFA's own windows: "Level up! HP/MP recovered!", then the four choices over the status page.
`love/render/ffa_hud_selftest.lua` checks where the texts stand; the scenes `menu`, `options`, `fanfare` and `level-up` show them.
