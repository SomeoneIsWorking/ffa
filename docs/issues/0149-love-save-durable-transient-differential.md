---
id: 149
title: LÖVE durable/transient save split has no live guest differential
status: open
symptom: The LÖVE save envelope round-trips its own fields, but nothing proves its durable range matches FFA's 123 payload bytes and terminator.
tags: love,save,persistence,oracle,ffa
created: 2026-09-30
updated: 2026-09-30
state-items: S010,S016,S017
---

## Root cause

Claim C116 maps every bank02 `$7266-$7288` write (49 + 50 + 16 bytes plus the eight-byte
map/room/player/form/music/metatile resume record and the `$c6` terminator) and the excluded
transients (`wRndState0/1`, NPC and projectile runtime, `wWillCharge`, `wWillChargeSubPoint`).
`love/game/save_codec.lua`, `save_store.lua` and `session_snapshot.lua` own the LÖVE envelope and
`love/save_selftest.lua` covers its round trip, but no instrument observes a guest save writer while
the native side saves — so "durable" in LÖVE is currently an assertion, not a comparison.

## Required resolution

Port the guest save-writer observation as a `love/oracle/` runner over `love/game/save_codec.lua` and
`session_snapshot.lua` and restore a comparator that rejects a save that writes an excluded
transient address. Denominator must be the full 123-byte payload, not a sampled subset.
