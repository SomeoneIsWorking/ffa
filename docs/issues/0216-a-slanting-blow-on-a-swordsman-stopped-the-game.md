---
id: 216
title: A slanting blow on a creature with its blade out stopped the game
status: fixed
symptom: Fighting the knights of 0B(4,6) ended in "projectile_runtime.lua:151 attempt to index local 'result' (a nil value)".
tags: love,combat,projectile,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

A creature struck at a slant faces two ways while it reels (direction `$05`). Its blade in the air asks which way its owner faces
and refused such a byte; the caller then read the refusal as a result.

## Fix

FFA reads the byte by its lowest bit (`rotateVector` 09:41AD, `getBitNumber` 00:2982): `CollisionDirection.leading`, which the end of
the reeling now uses as well. The projectile runtime reports a refusal by its reason.

## Test

`love/selftest.lua`, beside the blade's own test. Found by the scripted player (plan 0192).
