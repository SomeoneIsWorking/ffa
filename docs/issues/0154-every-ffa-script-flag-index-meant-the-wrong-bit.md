---
id: 154
title: Every FFA script flag index meant the wrong bit
status: resolved
symptom: Progression mapped script flag N to bit N%8, but FFA's getScriptFlag maps flag N to bit 7-(N%8), so all 128 flags were transposed and no test could see it.
tags: love,script,flags,progression,room-story
created: 2026-10-04
updated: 2026-10-04
state-items: S007,S010,S016
---

## Root cause

`Progression:set_script_flag` and `get_script_flag` derived the bit as `2 ^ (index % 8)` — flag 0 to bit 0,
flag 7 to bit 7, flag 127 to bit 7 of byte 16. That is the natural forward numbering, and it is wrong.

FFA numbers its 128 script flags from **bit 7 downwards** inside each byte. `getScriptFlag` at bank00
`00:3602`:

```
and  A, $7f          ; A = flag
ld   A, $7f / sub A,B   ; A = $7f - flag
ld   B, A  / srl ×3    ; B = ($7f - flag) >> 3      -> byte offset
and  A, $07            ; A = ($7f - flag) & 7       -> bit index   (A is never shifted)
ld   HL, wScriptFlags  ; $d7c6
ld   A, $0f / sub A,B / add HL, BC   ; HL = $d7c6 + (15 - B)
pop  AF               ; A = bit index
ld   A, $80 / rlca × (bit+1)         ; carry = the flag
```

Both the byte offset and the bit index come from the **complement** of the flag number. So:

| flag | guest | product (before) |
| --- | --- | --- |
| 0 | `$d7c6` bit 7 | `$d7c6` bit 0 |
| 7 | `$d7c6` bit 0 | `$d7c6` bit 7 |
| 126 | `$d7d5` bit 1 | `$d7d5` bit 6 |
| 127 | `$d7d5` bit 0 | `$d7d5` bit 7 |

**All 128 flags were bit-inverted.** Byte order was never wrong — flag 8 is the next byte up in both.

## Why nothing caught it

A save round-trip stores and restores the 16 **bytes**, and the bytes round-trip identically whether the
bit order inside them is transposed or not. The startup oracle's 16/16 script-flag bytes compare bytes, so
they agreed while every flag meant the wrong bit. It took a new opcode (`$C7 rng`) that maps a *bit
position* onto a *flag index* to expose it: `scriptOpCodeRNG` does
`wScriptFlags0F = (wScriptFlags0F & $fc) | (random & 3)`, and `wScriptFlags0F` is `$d7d5`.

The existing `ScriptEvents:_set_rng_bits` had the two flag indices `{126, 127}` right but assigned the
**low** value bit to 126 and the high bit to 127 — the reverse of the guest, since bit 0 is flag 127. So
`rng` read back with its two bits swapped. A fixture in
`love/game/npc_chest_script_runner_selftest.lua` reimplemented the same inverted convention in its fake
flag store, so it pinned the bug rather than catching it. That is a test double reproducing the
implementation's assumption, which is the pattern that let this survive.

## Resolution

1. `Progression` derives the bit as `2 ^ (7 - index % 8)`, with the `getScriptFlag` derivation in a
   comment at the helper so the reversed order cannot be "simplified" back.
2. `ScriptEvents:_set_rng_bits` assigns flag 127 the low bit and flag 126 the high bit, matching
   `wScriptFlags0F = (wScriptFlags0F & $fc) | (random & 3)`.
3. `love/game/progression_selftest.lua` asserts the **physical bit** in `script_flags[16]` as well as the
   flag index, for value 1 and value 2. The index-only assertion is what passed while the bits were
   transposed; asserting `math.floor(progression.script_flags[16] / 2) % 2` cannot.

## Evidence

- `luajit love/selftest.lua` exits 0, including the corrected `set_rng_bits` assertions.
- `tools/check_new_game_state_oracle.py` still exits 0 at **84/84** bounded bytes, 16/16 script-flag bytes
  and 16/16 scalars, and `--selftest` still rejects its three mutations. The byte comparison is
  insensitive to bit order, which is precisely why it could not have caught this.
- `tools/check_save_contract_oracle.py` still exits 0 at 123/123 with `--selftest` passing.
- The previous assertion `not flag(126) and flag(127)` for `set_rng_bits value=2` was pinning the
  inverted behaviour and was corrected, not deleted.

## Carried forward

`$DC`/`$DD` (text speed lock) set `wWindowFlags` bit 1, which `drawText` consults to stop waiting for
input. There is no LÖVE message owner reading that flag, so the opcode still refuses rather than
recording a flag nothing reads. Recorded rather than implemented as a stub.