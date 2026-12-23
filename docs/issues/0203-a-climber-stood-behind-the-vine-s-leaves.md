---
id: 203
title: A climber was hidden behind the vine it climbs
status: resolved
symptom: On a vine the hero showed only in the gaps between the leaves.
tags: love,render,stages,S006
created: 2026-12-24
updated: 2026-12-24
state-items: S006
---

## Cause

A climber hangs 3 pixels off the rock (`CLIMB_GAP`), but the vines have bodies whose leaves stand out up to 9.

## Fix

`love/render/diorama.lua` brings a sprite on a vine or on ivy nearer along the camera's own line of sight, so it is in front of the leaves and
in the same place on the screen. `love/render/diorama_selftest.lua` covers it; `tools/capture_scene.py hill-vine` shows it, with
`--vines ffa` for FFA's own vine.
