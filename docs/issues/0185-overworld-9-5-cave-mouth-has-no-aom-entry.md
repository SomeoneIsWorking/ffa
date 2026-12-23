---
id: 185
title: 00(9,5)'s cave mouth cannot be entered on foot
status: resolved
symptom: The player cannot walk onto 00(9,5)'s touch (6,4) (script_039b), so 0D(0,5) is reached only through the cave from 0D(0,7) or by script_039b's own load.
tags: love,world,terrain,maps,S005,S015
created: 2026-10-09
updated: 2026-12-23
state-items: S005, S015
---

## Reproduction

`RoomTouch.path_to` from the New Game spawn to 00(9,5) source (104,80), (104,88) or (104,96) finds no
path.

## Evidence

AoM's M0000_09_05 `in_01`, the box over FFA's script_039b at touch (6,4), is commented out in AoM. The
authored 00(9,5) has no ground in rows 0-4, and its level-5 ground below the mouth is not joined to the
spawn's region.

## Gap

Find how AoM reaches this ground, if it does, before authoring anything here (G001).

## Resolution

The room is hand-designed (data/diorama/stages/00-east.stage): the ledge before the mouth is walked to from the
hillside's far ledge down FFA's vine, and touching the mouth loads 0D(0,5).
