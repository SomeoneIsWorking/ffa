---
id: 283
title: Fire never killed an enemy that recovers quickly
status: fixed
created: 2026-12-25
state_items: S017
---

# 0283: Fire never killed an enemy that recovers quickly

A spell's damage is spent when its impact ends. Fire's flames burn longer than a quick enemy's recoil, so they struck it again on their
last frames, and the new hit threw the impact and its unspent damage away: a mushroom with one HP left lived through every Fire. An
impact no longer strikes the enemy it burns on (`love/game/attack_runtime.lua`); Fire, Ice, Lightning and Nuke each kill that mushroom.
