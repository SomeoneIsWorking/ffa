# Godot FFA asset seam

This directory is the Godot-side boundary for user-supplied Final Fantasy Adventure presentation
data. It contains no ROM, patch, extracted image, or generated game content.

## Provisioning

`ffa_rom_source.gd` resolves the base ROM in this order:

1. The process environment variable `GODOT_FFA_ROM`.
2. `GODOT_FFA_ROM` in the repository `.env`; the existing `FFA_ROM` key is accepted as a compatibility
   spelling.
3. Exactly one of the repository-root drop-ins `ffa.gb`, `rom.gb`, or `Final Fantasy Adventure
   (USA).gb`.

Relative configured paths are relative to the repository root. A configured path is never silently
replaced by a fallback. Missing files, ambiguous drop-ins, malformed `.env` lines, wrong-size images,
and unknown SHA-1 values fail with an error. The accepted image is exactly 256 KiB with SHA-1
`8b93c55ee2660c60cf86dd70058f96ace98782c8`.

`ffa_private_file_store.gd` owns transactional replacement for accepted ZIP bytes, selection
metadata, and derived cache bytes. `ffa_asset_cache.gd` provisions the production player pose set,
sword streams, authored NPC definitions/stat rows, behavior rows, projectile, inventory,
progression, and RNG inputs into `user://ffa-install/assets-v1.bin`. Its envelope binds schema
version 2, the exact ROM SHA-1, the sorted authored actor-ID set, and SHA-256 checksums for both the
outer serialized envelope and its payload.
The session loads or rebuilds this bundle and never stores source ROM bytes. Run
`./run.sh --provision` to force the same provisioning path without launching the game.

## Presentation decoder

`ffa_player_decoder.gd` decodes the real FFA player artwork format:

- player graphics begin at file offset `$21A40`, the bank-08 `$5A40` `gfxPlayer` location;
- each Game Boy 2bpp tile is 16 bytes and produces 64 palette indices;
- the 16 normal/Moogle direction/step poses use the bank-01 player tile-order table at `$475E`
  and metasprite table at `$4752`; Moogle adds `$C0` to the base animation and selects only
  `gfxMoogle` tiles `$9C-$B3` from the shared graphics range (claim C129).

The decoder bounds-checks reads, but its production caller should pass bytes returned by
`FfaRomSource.load_base_rom()` rather than arbitrary bytes.

`ffa_npc_decoder.gd` currently decodes the FFA Rabite definition (`NPC_DATA` type `$11`), including
its packed graphics pointer, tile-order entries, metasprite table, immutable behavior bytes, and
three-direction-frame presentation data. `ffa_npc_self_test.gd` validates that contract on synthetic
bytes and, when `GODOT_FFA_ROM` is supplied, against the rebuilt base ROM. The Rabite's object
collision byte and asset data are separate from the native target runtime state; the latter lives in
`godot/game/target_state.gd`.

`ffa_attack_frame_decoder.gd` decodes the sword header at bank-01 `$60ff`, its sixteen directional
stream pointers, and the signed source-offset records consumed by the native attack timeline. The
Godot scene prepares all sixteen streams during initialization; gameplay does not execute the FFA
ROM and does not load AoM or DX data.

## Headless self-test

From the repository root:

```sh
godot --headless --path . --script res://godot/assets/ffa_asset_self_test.gd
godot --headless --path . --script res://godot/assets/ffa_asset_cache_self_test.gd
```

The self-test constructs synthetic bytes for positive 2bpp/pose cases and negative range,
direction, suppression, and ROM-identity cases. It deliberately does not attempt a real-ROM decode
when no validated ROM is supplied, so a passing self-test is not evidence that a user's ROM was
found or decoded.
