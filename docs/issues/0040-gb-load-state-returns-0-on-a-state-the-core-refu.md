---
id: 40
title: GB_load_state returns 0 on a state the core REFUSED
status: resolved
symptom: a run reports 'loaded save state', then behaves as if no state was loaded: wMapNumber $da, a flat one-colour picture, thousands of frames of garbage — with one unprefixed line on stdout, 'The save state is for a different Game Boy model.'
tags: sameboy,save-state,diagnostics
created: 2026-08-12
updated: 2026-08-12
---

## What happened

Replaying an input log from `scratch/saves/ffa.state` (a DMG state) under `--dx` (CGB) ran 13000
frames on a machine whose `wMapNumber` was `$da` and whose picture had one distinct colour. The
port said `[gb] loaded save state ffa.state`.

## Root cause — upstream, and it is a RETURN VALUE, not a log

`third_party/SameBoy/Core/save_state.c`:

```
1317    if (!verify_and_update_state_compatibility(gb, &save, &attempt_bess)) {
1318        if (attempt_bess) { return load_bess_save(gb, file, true); }
1320        return errno;                 // <-- errno is 0: nothing made a syscall fail
1321    }
```

`verify_and_update_state_compatibility` (:308) rejects a mismatched Game Boy model, SameBoy
version, VRAM size or MBC RAM size. It reports each through `GB_log` and returns false. The caller
then returns `errno`, which is 0 because no syscall was involved. So `GB_load_state` returns
SUCCESS on a refused load, having already half-written the machine.

The only report is the log line, and with no log callback installed SameBoy writes it to stdout
with no prefix — outside lucent, and easily lost in a run's output.

## Fix

`src/gb/machine.cpp` installs a `GB_set_log_callback` that routes the core's diagnostics through
`lucent::debug("gb", "core: ...")`, and `Machine::load_state` CAPTURES that log for the duration of
the `GB_load_state` call. Anything the core said during the load is treated as a refusal, whatever
the return value was.

Verified against both classes: the DMG state into the CGB build now exits 1 with
`... was REFUSED by the core, which returned success anyway: The save state is for a different Game
Boy model.`, and `dx.state` still loads and runs (`wMapNumber $00`).

## What this does NOT cover

Only failures the core LOGS. A refusal that is silent in the core would still return 0 and still
look like a success — this raises the floor, it does not prove the load correct. The stronger check
would be to compare a known byte of guest state before and after.
