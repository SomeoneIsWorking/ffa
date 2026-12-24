---
id: 240
title: The title screen never showed FFA's logo
status: fixed
symptom: The game opens with a grey panel and three lines of text; the logo that is decoded for it does not appear.
tags: love,render,title,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S007
---

`TitleArtRender.rectangle` was declared without a self and called with one, so it refused every size, and `FrameView` dropped the reason.
The tests asked the decoder and never the place on the screen. The film of the whole game (plan 0196) showed it.

`love/render/title_art.lua` now draws the whole page: the logo on paper as FFA has it, the choices below in FFA's letters, in the
interface's colours of the chosen mode. `love/game/title_art_selftest.lua` asks where it stands; the scene `title` of
`tools/capture_scene.py` shows it.
