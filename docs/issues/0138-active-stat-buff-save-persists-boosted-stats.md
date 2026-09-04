---
id: 138
title: Active stat-buff save persists boosted stats
status: resolved
symptom: Saving the native session while a Nectar/Stamina/Wisdom/Will timer is active would persist the boosted values, then load them with the transient timer inactive.
tags: godot,save,item,buff,stats,S010,S016
created: 2026-09-04
updated: 2026-09-04
---

## Root cause

`native_snapshot` copied the live player-stat dictionary without asking the stat-buff owner for its
durable projection. FFA temporarily swaps the four unsaved backup bytes into the saved WRAM range,
writes the payload, and restores the live boosted values. The native save controller also reused the
durable snapshot provider for refused-load rollback, even though rollback must retain the current
boosted transaction rather than its base projection.

## Resolution

`FfaPlayerStatBuff.stats_for_save` now exposes the base-stat projection without mutating the active
timer. The session uses it only for durable saves and supplies a separate live-state snapshot to the
controller's non-reconstructing rollback seam. Instrument I040 observes FFA's base bytes at the real
123-byte save writer and matches all four native projections while confirming that the live boosted
state remains active; focused session/controller tests distinguish durable save state from rollback
state.

## Affected state

- S010
- S016
