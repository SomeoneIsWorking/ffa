---
id: 202
title: The hero stood half inside the side walls of rooms
status: resolved
symptom: Pressed against the left or right wall of a dungeon room, a pillar or a statue, the hero lost half its body in it.
tags: love,render,stages,S006
created: 2026-12-23
updated: 2026-12-23
state-items: S006
---

## Cause

FFA stops its 16 px objects 8 px inside a wall's tile and draws them over it. The hand-designed rooms' walls have a body, so they hid that half.

## Fix

`love/render/indoor_place.lua` draws a sprite that overlaps a wall, a pillar or a like tall piece beside it. Only the picture moves: where
the hero stands, and what it touches, stays FFA's. In an open doorway nothing is moved. `love/render/diorama_selftest.lua` covers it, and the
scenes `secret-wall-shut` and `secret-wall-broken` show it.
