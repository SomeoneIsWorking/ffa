---
id: I031
kind: instrument
status: trusted
created: 2026-08-28
---

## Instrument

`build-clang/ffa-native-world` — deterministic and interactive guest-independent native session/world renderer

## Validated by

Positive real-data runs with the supported base FFA ROM and `FFA_DX_IPS=/definitely/missing` loaded map `$00`, read the checked-in terrain, room scenes, models, and `native-start.txt`, streamed 9 authored room chunks, and wrote a valid Vulkan PNG. The same run proves the optional DX patch is not required and disables inferred cliff geometry. `authored_world_geometry_tests` supplies the other answer through base/support floor selection, climb projection, map bounds, and native movement at the shared `NativeWorldGeometry` interface. The `ffa-native-world` link has no `ffa_gb`, SameBoy, or StateView symbols. Structural blind spot: the current authored slice has no solid-prop collision and automated verification does not inject live keyboard state.

## Known failure modes

The native slice currently supports authored floors and climb corridors; solid prop collision,
combat, actors, progression, and saves are not yet implemented. AoM archive/cache data is an
offline diagnostic input only and must not be added to this runtime instrument.
